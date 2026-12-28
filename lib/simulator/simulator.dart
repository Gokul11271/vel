import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import '../core/platform/ar_platform.dart';
import '../models/ar_pose.dart';
import '../models/floor.dart';
import '../services/ar_service.dart';
import '../services/repositories/local_building_repository.dart';
import 'virtual_ar_service.dart';
import 'virtual_camera_view.dart';
import 'virtual_world.dart';

/// The virtual building together with the app's stand-ins for camera and storage.
class Simulator extends ARPlatform {
  final VirtualWorld world = VirtualWorld();
  final TrackingConditions conditions = TrackingConditions();
  late final SimulatorRepository repository = SimulatorRepository(world);

  final List<VirtualARService> _services = [];

  /// The AR session that currently runs, if any.
  VirtualARService? get session {
    for (final s in _services.reversed) {
      if (s.isRunning) return s;
    }
    return null;
  }

  @override
  ARService createARService() {
    _services.removeWhere((s) => !s.isRunning);
    final service = VirtualARService(world, conditions);
    _services.add(service);
    return service;
  }

  @override
  Widget buildARView() => _TickingView(simulator: this);

  @override
  Widget buildQrCamera({required bool active, required ValueChanged<String> onCode}) =>
      VirtualQrCamera(world: world, active: active, onCode: onCode);
}

/// Repaints continuously, because routes and markers change without the camera moving.
class _TickingView extends StatefulWidget {
  final Simulator simulator;
  const _TickingView({required this.simulator});

  @override
  State<_TickingView> createState() => _TickingViewState();
}

class _TickingViewState extends State<_TickingView> with SingleTickerProviderStateMixin {
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      VirtualCameraView(world: widget.simulator.world, repaint: _clock, ar: () => widget.simulator.session);
}

/// Keeps maps in memory and tells the building when a new QR code exists.
class SimulatorRepository extends LocalBuildingRepository {
  SimulatorRepository(this.world);

  final VirtualWorld world;

  @override
  Future<Directory> getBuildingsDir() => throw UnsupportedError('The simulator has no files.');

  @override
  Future<void> saveFloor(Floor floor) async {
    // Through JSON, as on a phone, so that nothing the format loses is hidden.
    final stored = jsonDecode(jsonEncode(floor.toJson())) as Map<String, dynamic>;
    await super.saveFloor(Floor.fromJson(stored));
    if (floor.origin != null && floor.nodes.isNotEmpty && floor.qrPayload != world.newestPayload) {
      world.codeGenerated(floor.qrPayload);
    }
  }
}

/// Walks like a visitor who only looks at the arrows: it knows the route in AR
/// coordinates and nothing about the building.
class ArrowFollower {
  ArrowFollower(this.simulator);

  final Simulator simulator;
  int _next = 0;
  int _blockedSteps = 0;
  List<Vector3D>? _route;

  /// The arrows may be drawn again while walking: go on from where we are.
  static int _segmentNear(List<Vector3D> route, CameraPose me) {
    var best = 0;
    var bestDistance = double.infinity;
    for (int i = 1; i < route.length; i++) {
      final a = route[i - 1], b = route[i];
      final dx = b.x - a.x, dz = b.z - a.z;
      final length = dx * dx + dz * dz;
      final t = length == 0 ? 0.0 : (((me.x - a.x) * dx + (me.z - a.z) * dz) / length).clamp(0.0, 1.0);
      final d = sqrt(pow(a.x + dx * t - me.x, 2) + pow(a.z + dz * t - me.z, 2));
      if (d < bestDistance - 1e-6) {
        bestDistance = d;
        best = i == 1 && t == 0 ? 0 : i;
      }
    }
    return best;
  }

  /// One step of [seconds]. Returns null while walking, or why it stopped.
  String? step(double seconds) {
    final session = simulator.session;
    if (session == null || session.route.length < 2) return 'There are no arrows to follow yet.';
    if (!identical(_route, session.route)) {
      _route = session.route;
      _next = _segmentNear(session.route, session.arCamera);
      _blockedSteps = 0;
    }
    final route = session.route;
    final me = session.arCamera;
    double distanceTo(Vector3D p) => sqrt(pow(p.x - me.x, 2) + pow(p.z - me.z, 2));
    while (_next < route.length && distanceTo(route[_next]) < 0.35) {
      _next++;
    }
    if (_next >= route.length) return 'Reached the end of the arrows.';

    final target = route[_next];
    final wanted = atan2(me.x - target.x, me.z - target.z);
    final error = atan2(sin(wanted - me.heading), cos(wanted - me.heading));
    final turn = error.clamp(-2.5 * seconds, 2.5 * seconds);
    simulator.world.turn(left: turn, up: (-0.35 - me.pitch).clamp(-seconds, seconds));
    if (error.abs() < 0.4) {
      final moved = simulator.world.walk(forward: min(1.2 * seconds, distanceTo(target)));
      _blockedSteps = moved ? 0 : _blockedSteps + 1;
      if (_blockedSteps * seconds > 1) return 'Walked into a wall: the arrows do not match the building.';
    }
    return null;
  }
}
