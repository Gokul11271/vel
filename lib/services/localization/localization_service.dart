import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../models/ar_pose.dart';
import '../../models/ar_tracking_state.dart';
import '../../models/floor.dart';
import '../../models/localization_state.dart';
import '../../models/navigation_session.dart';
import '../../models/qr_detection.dart';
import '../../models/qr_payload.dart';
import '../../models/user_world_pose.dart';
import '../ar_service.dart';
import '../qr/qr_localization_provider.dart';
import '../repositories/building_repository.dart';
import 'coordinate_alignment_engine.dart';
import 'drift_monitor.dart';
import 'trail.dart';

class LocalizationService {
  final ARService _arService;
  final QRLocalizationProvider _qrProvider;
  final BuildingRepository _repository;
  final CoordinateAlignmentEngine _alignmentEngine = CoordinateAlignmentEngine();
  final DriftMonitor _driftMonitor = DriftMonitor();
  final Trail _trail = Trail();
  bool _isAnchoring = false;

  /// Changes whenever the visitor lines up again, not when AR corrects itself.
  int get alignmentId => _alignmentId;
  int _alignmentId = 0;

  /// Where a point of the map is in AR coordinates at this moment.
  Vector3D floorToAR(Vector3D point) =>
      _trail.near(point)?.transformFloorToAR(point) ?? _alignmentEngine.floorToARWorld(point);

  LocalizationState _state = LocalizationState.idle;
  LocalizationConfidence _confidence = LocalizationConfidence.unknown;

  String? _targetBuildingId;
  String? _targetFloorId;
  Floor? _activeFloor;

  NavigationSession? _currentSession;
  ARPose? _latestPose;
  String? _errorMessage;

  /// Bumped on every restart or reset so that an interrupted start cannot
  /// change the state of the one that replaced it.
  int _generation = 0;

  final ValueNotifier<bool> _canAlign = ValueNotifier<bool>(false);

  StreamSubscription<ARPose>? _poseSub;
  StreamSubscription<ARTrackingState>? _trackingSub;
  StreamSubscription<QRDetection>? _qrSub;

  final StreamController<NavigationSession> _sessionController =
      StreamController<NavigationSession>.broadcast();
  final StreamController<LocalizationState> _stateController =
      StreamController<LocalizationState>.broadcast();

  LocalizationService({
    required ARService arService,
    required QRLocalizationProvider qrProvider,
    required BuildingRepository repository,
  })  : _arService = arService,
        _qrProvider = qrProvider,
        _repository = repository;

  LocalizationState get state => _state;
  LocalizationConfidence get confidence => _confidence;
  NavigationSession? get currentSession => _currentSession;
  String? get errorMessage => _errorMessage;

  /// True while waiting for alignment with a tracked, roughly upright phone.
  ValueListenable<bool> get canAlign => _canAlign;
  CoordinateAlignmentEngine get alignmentEngine => _alignmentEngine;

  Stream<NavigationSession> get sessionStream => _sessionController.stream;
  Stream<LocalizationState> get stateStream => _stateController.stream;

  Future<void> startLocalizationSession({
    required String buildingId,
    required String floorId,
    QRPayload? payload,
  }) async {
    final generation = ++_generation;
    _targetBuildingId = buildingId;
    _targetFloorId = floorId;
    _errorMessage = null;
    _latestPose = null;
    _currentSession = null;
    _alignmentEngine.reset();
    _dropTrail();
    _alignmentId++;
    _driftMonitor.reset();

    final floor = await _repository.getFloorById(buildingId, floorId);
    if (generation != _generation) return;
    _activeFloor = floor;
    _updateState(LocalizationState.scanningQr);

    // Listen before AR starts so that no early pose is missed.
    _subscribeToAR();
    _qrSub?.cancel();
    _qrSub = _qrProvider.qrDetectionStream.listen(_processQRDetection);

    await _qrProvider.startScanning();

    if (payload != null) {
      final detection = await _qrProvider.parseRawString(payload.serialize());
      if (detection != null && generation == _generation) {
        await _processQRDetection(detection);
      }
    }
  }

  void _subscribeToAR() {
    _poseSub?.cancel();
    _trackingSub?.cancel();
    _poseSub = _arService.poseStream.listen(_onARPoseUpdate);
    _trackingSub = _arService.trackingStateStream.listen((trackingState) {
      if (trackingState != ARTrackingState.tracking) _onTrackingInterrupted();
    });
  }

  Future<void> _processQRDetection(QRDetection detection) async {
    if (_state != LocalizationState.scanningQr && _state != LocalizationState.waitingForQrPose) return;

    if (!detection.isValidPayload || detection.payload == null) {
      _fail('This QR code is not a PathLume start code.');
      return;
    }

    final payload = detection.payload!;
    if (payload.buildingId != _targetBuildingId || payload.floorId != _targetFloorId) {
      _fail('This QR code belongs to a different building or floor.');
      return;
    }

    if (_activeFloor?.origin == null) {
      _fail('This floor has no saved starting point. Register the floor again.');
      return;
    }

    if (_state == LocalizationState.scanningQr) {
      final generation = _generation;
      _updateState(LocalizationState.qrDetected);
      _updateState(LocalizationState.validatingQr);
      await _qrProvider.stopScanning();
      if (generation != _generation) return;

      _updateState(LocalizationState.initializingAr);
      final arSuccess = await _arService.startARSession();
      if (generation != _generation) return;

      if (!arSuccess) {
        _fail('The AR camera could not be started.');
        return;
      }
      _updateState(LocalizationState.waitingForQrPose);
    }

    // The scanner reads the code but not where it is. Never invent a position:
    // without one, wait for the user to confirm they are at the start poster.
    final qrPose = detection.pose;
    if (qrPose != null) _alignTo(qrPose);
  }

  /// Explicitly submit a QR pose update (e.g. from native ARCore tracking)
  Future<void> submitQRPoseUpdate(QRDetection detection) => _processQRDetection(detection);

  /// Align the map to the current camera pose. Call this when the user confirms
  /// they stand at the start poster, facing it, with the phone upright.
  bool confirmAlignment() {
    final pose = _latestPose;
    if (!_canAlign.value || pose == null) return false;
    return _alignTo(pose);
  }

  bool _alignTo(ARPose pose) {
    final origin = _activeFloor?.origin;
    if (origin == null) return false;

    _updateState(LocalizationState.qrPoseAcquired);
    _updateState(LocalizationState.calculatingAlignment);
    final transform = _alignmentEngine.computeAlignmentTransform(
      registeredOrigin: origin,
      currentARWorldPose: pose,
    );
    if (transform == null) {
      if (origin.rotation.headingRadians == null) {
        _fail('The saved starting direction is not usable. Register the floor again.');
      } else {
        _updateState(LocalizationState.waitingForQrPose);
      }
      return false;
    }

    _dropTrail();
    _alignmentId++;
    _updateState(LocalizationState.alignmentValidated);
    _driftMonitor.startMonitoring();
    _updateState(LocalizationState.localized);
    _updateState(LocalizationState.tracking);
    _publishPose(_latestPose ?? pose);
    return true;
  }

  bool get _isAligned =>
      _state == LocalizationState.tracking ||
      _state == LocalizationState.degraded ||
      _state == LocalizationState.lost;

  void _onARPoseUpdate(ARPose arPose) {
    if (!arPose.isValid) {
      _onTrackingInterrupted();
      return;
    }
    _latestPose = arPose;
    if (_isAligned) {
      _followTrail(arPose);
      _publishPose(arPose);
    } else {
      _refreshCanAlign();
    }
  }

  void _followTrail(ARPose pose) {
    _trail.update(_arService.anchorPoses);
    final placement = _trail.nearAR(pose.position);
    if (placement != null) _alignmentEngine.follow(placement);
    if (_trail.needsAnchorAt(pose.position)) _extendTrail();
  }

  Future<void> _extendTrail() async {
    if (_isAnchoring) return;
    _isAnchoring = true;
    final alignment = _alignmentId;
    final anchor = await _arService.addAnchor(isVisible: false);
    _isAnchoring = false;
    if (anchor == null) return;
    final transform = _alignmentEngine.currentTransform;
    if (alignment != _alignmentId || transform == null) {
      await _arService.removeAnchor(anchor.id);
    } else {
      _trail.add(anchor.id, anchor.pose, transform);
    }
  }

  void _dropTrail() {
    if (_trail.isEmpty) return;
    _trail.clear();
    _arService.clearNodeAnchors();
  }

  void _publishPose(ARPose arPose) {
    final drift = _driftMonitor.updatePose(arPose.position, arPose.trackingState);
    _confidence = drift.confidence;

    // ARCore keeps its world coordinates across a short interruption, so a valid
    // pose is enough to leave the lost state.
    final next = drift.isDegraded ? LocalizationState.degraded : LocalizationState.tracking;
    if (_state != next) _updateState(next);

    _publishSession(
      floorPosition: _alignmentEngine.arWorldToFloor(arPose.position),
      distanceTraveled: drift.distanceTraveledMeters,
      worldPose: UserWorldPose(
        position: arPose.position,
        rotation: arPose.rotation,
        trackingState: arPose.trackingState,
        timestamp: DateTime.now().millisecondsSinceEpoch,
        confidence: _confidence,
      ),
    );
  }

  void _onTrackingInterrupted() {
    _latestPose = null;
    _refreshCanAlign();
    if (!_isAligned || _state == LocalizationState.lost) return;

    _confidence = LocalizationConfidence.unknown;
    _updateState(LocalizationState.lost);
    _publishSession(
      floorPosition: _currentSession?.currentFloorPosition,
      distanceTraveled: _currentSession?.distanceTraveledMeters ?? 0.0,
      worldPose: _currentSession?.currentWorldPose,
    );
  }

  void _publishSession({
    Vector3D? floorPosition,
    UserWorldPose? worldPose,
    double distanceTraveled = 0.0,
  }) {
    _currentSession = NavigationSession(
      buildingId: _targetBuildingId ?? '',
      floorId: _targetFloorId ?? '',
      originId: _activeFloor?.origin?.originId ?? '',
      localizationState: _state,
      currentWorldPose: worldPose,
      currentFloorPosition: floorPosition,
      transform: _alignmentEngine.currentTransform,
      confidence: _confidence,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      distanceTraveledMeters: distanceTraveled,
    );
    _sessionController.add(_currentSession!);
  }

  /// Drop the current alignment and wait for a new one. The AR session keeps
  /// running, so the camera is never handed over to another screen.
  Future<void> requestRelocalization() async {
    if (!_isAligned) return;
    _dropTrail();
    _alignmentId++;
    _driftMonitor.reset();
    _alignmentEngine.reset();
    _confidence = LocalizationConfidence.unknown;
    _updateState(LocalizationState.waitingForQrPose);
    _publishSession();
    await _qrProvider.startScanning();
  }

  void reset() {
    _generation++;
    _alignmentId++;
    _trail.clear();
    _poseSub?.cancel();
    _trackingSub?.cancel();
    _qrSub?.cancel();
    _driftMonitor.reset();
    _alignmentEngine.reset();
    _targetBuildingId = null;
    _targetFloorId = null;
    _activeFloor = null;
    _currentSession = null;
    _latestPose = null;
    _errorMessage = null;
    _confidence = LocalizationConfidence.unknown;
    _updateState(LocalizationState.idle);
  }

  void _fail(String message) {
    _errorMessage = message;
    _updateState(LocalizationState.error);
  }

  void _refreshCanAlign() {
    _canAlign.value = _state == LocalizationState.waitingForQrPose &&
        _latestPose?.rotation.headingRadians != null;
  }

  void _updateState(LocalizationState newState) {
    _state = newState;
    _stateController.add(newState);
    _refreshCanAlign();
  }

  void dispose() {
    reset();
    _sessionController.close();
    _stateController.close();
    _canAlign.dispose();
  }
}
