import '../models/ar_pose.dart';
import '../models/ar_tracking_state.dart';

/// A place that AR keeps fixed in the building, and where it was when created.
typedef PlacedAnchor = ({int id, ARPose pose});

abstract class ARService {
  Future<bool> isARSupported();
  Future<bool> checkCameraPermission();
  Future<bool> requestCameraPermission();
  Future<bool> startARSession();
  Future<bool> pauseARSession();
  Future<bool> stopARSession();
  Future<bool> placeTestMarker();

  /// Fixes the place where the phone is right now. Null if AR does not know it.
  Future<PlacedAnchor?> addAnchor({bool isVisible = true});
  Future<void> removeAnchor(int id);
  Future<bool> clearNodeAnchors();

  /// Where the anchors are now. AR corrects its coordinates all the time, most
  /// of all when it sees a place again, so positions noted earlier go out of
  /// date. These do not. They belong to the pose that was sent last.
  Map<int, ARPose> get anchorPoses;

  /// Why tracking is lost at the moment.
  TrackingProblem get trackingProblem;

  /// Until AR has found the floor, its height is a guess.
  bool get isFloorFound;
  Future<bool> resetARSession();

  /// Draws arrows along the route. [showAll] also shows those beyond the next corner.
  Future<bool> updateNavigationRoute(List<Vector3D> routePoints, Vector3D destinationPoint, {bool showAll = false});
  Future<bool> clearNavigationRoute();
  Future<Map<String, dynamic>> getCameraDiagnostics();

  Stream<ARTrackingState> get trackingStateStream;
  Stream<ARPose> get poseStream;

  void dispose();
}
