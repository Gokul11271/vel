import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/core/platform/ar_channel.dart';
import 'package:pathlume/features/navigation/presentation/navigation_screen.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/models/destination.dart';
import 'package:pathlume/models/floor.dart';
import 'package:pathlume/models/floor_origin.dart';
import 'package:pathlume/models/navigation_edge.dart';
import 'package:pathlume/models/navigation_graph.dart';
import 'package:pathlume/models/navigation_node.dart';
import 'package:pathlume/models/qr_payload.dart';
import 'package:pathlume/services/repositories/local_building_repository.dart';

const _destination = Destination(destinationId: 'd', nodeId: 'n2', name: 'Lab', category: 'Lab');

/// In memory, because real file access does not complete in a widget test.
class _Repository extends LocalBuildingRepository {
  static const nodes = [
    NavigationNode(nodeId: 'n0', floorId: 'f', type: NodeType.start, position: Vector3D(), name: 'Start'),
    NavigationNode(nodeId: 'n1', floorId: 'f', type: NodeType.waypoint, position: Vector3D(z: -6), name: 'Corner'),
    NavigationNode(nodeId: 'n2', floorId: 'f', type: NodeType.destination, position: Vector3D(x: 4, z: -6), name: 'Lab'),
  ];
  static const edges = [
    NavigationEdge(edgeId: 'e0', fromNodeId: 'n0', toNodeId: 'n1', distance: 6),
    NavigationEdge(edgeId: 'e1', fromNodeId: 'n1', toNodeId: 'n2', distance: 4),
  ];

  @override
  Future<Floor?> getFloorById(String buildingId, String floorId) async => Floor(
        floorId: 'f',
        buildingId: 'b',
        floorNumber: 0,
        name: 'Ground',
        origin: FloorOrigin(
          originId: 'o',
          floorId: 'f',
          position: const Vector3D(),
          rotation: const Quaternion4D(),
          qrCodePayload: '',
          createdAt: DateTime(2026),
        ),
        nodes: nodes,
        edges: edges,
        destinations: const [_destination],
      );

  @override
  Future<NavigationGraph?> getGraphByFloorId(String buildingId, String floorId) async =>
      const NavigationGraph(floorId: 'f', nodes: nodes, edges: edges);

  @override
  Future<Destination?> getDestinationById(String b, String f, String d) async => _destination;
}

void main() {
  late List<MethodCall> calls;
  late bool sessionStarts;

  setUp(() {
    calls = [];
    sessionStarts = true;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ARChannel.methodChannel, (call) async {
      calls.add(call);
      return call.method == 'startARSession' ? sessionStarts : true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'resize') return {'width': 400.0, 'height': 900.0};
      return call.method == 'create' ? 0 : null;
    });
    messenger.setMockMethodCallHandler(
      MethodChannel(ARChannel.trackingEventChannel.name),
      (call) async => null, // listen and cancel
    );
  });

  /// The same shape the Android side sends.
  void sendPose(double x, double z, {String state = 'TRACKING'}) {
    final message = const StandardMethodCodec().encodeSuccessEnvelope({
      'trackingState': state,
      'pose': {
        'position': {'x': x, 'y': 0.0, 'z': z},
        'rotation': {'x': 0.0, 'y': 0.0, 'z': 0.0, 'w': 1.0},
        'trackingState': state,
        'timestamp': 1,
        'isMarkerPlaced': false,
      },
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(ARChannel.trackingEventChannel.name, message, (_) {});
  }

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: NavigationScreen(
        buildingId: 'b',
        floorId: 'f',
        buildingName: 'Building',
        floorName: 'Ground',
        destination: _destination,
        repository: _Repository(),
        qrPayload: const QRPayload(buildingId: 'b', floorId: 'f', originId: 'o', timestamp: 1),
      ),
    ));
    await settle(tester);
  }

  testWidgets('guides a visitor from the poster and releases the camera on exit', (tester) async {
    await open(tester);
    expect(find.text('Stand at the start poster'), findsOneWidget);
    expect(find.text('I am facing the poster'), findsNothing);

    sendPose(0, 0, state: 'STOPPED');
    sendPose(0, 0);
    await settle(tester);
    await tester.tap(find.text('I am facing the poster'));
    await settle(tester);
    sendPose(0, 0);
    await settle(tester);

    expect(find.text('Go straight'), findsOneWidget);
    expect(find.textContaining('Turn right in 6 m'), findsOneWidget);
    expect(calls.where((c) => c.method == 'updateNavigationRoute'), isNotEmpty);

    for (int i = 0; i < 20; i++) {
      sendPose(0, -4);
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('Turn right'), findsOneWidget);

    calls.clear();
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(calls.map((c) => c.method), contains('stopARSession'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a problem and starts again on request', (tester) async {
    sessionStarts = false;
    await open(tester);
    expect(find.text('The AR camera could not be started.'), findsOneWidget);

    sessionStarts = true;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Stand at the start poster'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
