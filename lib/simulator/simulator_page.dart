import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app/app.dart';
import '../models/ar_pose.dart';
import '../models/ar_tracking_state.dart';
import 'simulator.dart';
import 'virtual_world.dart';

/// The real app on the left as a phone, the virtual building on the right.
class SimulatorPage extends StatefulWidget {
  final Simulator simulator;
  const SimulatorPage({super.key, required this.simulator});

  @override
  State<SimulatorPage> createState() => _SimulatorPageState();
}

class _SimulatorPageState extends State<SimulatorPage> {
  static const _tick = 1 / 30;

  Simulator get _sim => widget.simulator;
  VirtualWorld get _world => _sim.world;
  late final ArrowFollower _follower = ArrowFollower(_sim);
  late final Timer _timer;

  final Set<LogicalKeyboardKey> _held = {};
  bool _following = false;
  String? _followResult;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => _move());
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _timer.cancel();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    final focus = FocusManager.instance.primaryFocus?.context;
    final isTyping = focus?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (event is KeyUpEvent) {
      _held.remove(event.logicalKey);
    } else if (!isTyping) {
      _held.add(event.logicalKey);
    }
    return false;
  }

  void _move() {
    double axis(LogicalKeyboardKey plus, LogicalKeyboardKey minus) =>
        (_held.contains(plus) ? 1.0 : 0.0) - (_held.contains(minus) ? 1.0 : 0.0);
    final forward = axis(LogicalKeyboardKey.keyW, LogicalKeyboardKey.keyS);
    final right = axis(LogicalKeyboardKey.keyD, LogicalKeyboardKey.keyA);
    final left = axis(LogicalKeyboardKey.keyQ, LogicalKeyboardKey.keyE);
    final up = axis(LogicalKeyboardKey.keyR, LogicalKeyboardKey.keyF);
    if (forward != 0 || right != 0) {
      _world.walk(forward: forward * 1.6 * _tick, right: right * 1.2 * _tick);
    }
    if (left != 0 || up != 0) _world.turn(left: left * 1.8 * _tick, up: up * 1.0 * _tick);
    if (_following) {
      final result = _follower.step(_tick);
      if (result != null) {
        setState(() {
          _following = false;
          _followResult = result;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.cyan, useMaterial3: true),
      // No `home`: the phone keeps the only navigator, so pop-ups open inside it.
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFFEEF1F4),
        body: Row(
          children: [
            const SizedBox(width: 24),
            _buildPhone(),
            const SizedBox(width: 24),
            Expanded(
              child: Overlay.wrap(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(0, 20, 24, 20),
                  child: Align(alignment: Alignment.topLeft, child: _buildPanel()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhone() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: AspectRatio(
          aspectRatio: 424 / 872,
          child: FittedBox(
            child: Container(
              width: 424,
              height: 872,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(40)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(400, 848),
                    padding: const EdgeInsets.only(top: 24),
                    platformBrightness: MediaQuery.platformBrightnessOf(context),
                  ),
                  child: PathlumeApp(repository: _sim.repository),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPanel() {
    return ListenableBuilder(
      listenable: _world,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('PathLume PC simulator', style: Theme.of(context).textTheme.headlineSmall),
          const Text('The phone runs the real app. The building, camera and AR tracking are simulated.'),
          const SizedBox(height: 8),
          const Text(
            'Try it: 1. Scan QR code on the phone  ·  2. choose a room  ·  3. Start navigation  ·  '
            '4. I am facing the poster  ·  5. Follow the arrows (below)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Container(
            height: 300,
            width: double.infinity,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: CustomPaint(painter: _MapPainter(_sim)),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: () {
                setState(() => _following = false);
                _world.standAtPoster();
              },
              icon: const Icon(Icons.qr_code_2),
              label: const Text('Stand at the poster'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => setState(() {
                _following = !_following;
                _followResult = null;
              }),
              icon: Icon(_following ? Icons.stop : Icons.directions_walk),
              label: Text(_following ? 'Stop walking' : 'Follow the arrows'),
            ),
            OutlinedButton(onPressed: () => _world.turn(left: pi), child: const Text('Turn around')),
            OutlinedButton(onPressed: () => _world.walk(forward: 1), child: const Text('1 m forward')),
            OutlinedButton(onPressed: () => _world.turn(left: pi / 2), child: const Text('Turn left')),
            OutlinedButton(onPressed: () => _world.turn(left: -pi / 2), child: const Text('Turn right')),
          ]),
          const SizedBox(height: 8),
          const Text('Keys: W/S walk · A/D sidestep · Q/E turn · R/F look up and down'),
          if (_followResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_followResult!, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          const Divider(height: 28),
          Text('Distance to the real rooms: ${[
            for (final name in VirtualWorld.rooms.keys) '$name ${_world.distanceToRoom(name).toStringAsFixed(1)} m',
          ].join(' · ')}'),
          const SizedBox(height: 4),
          Text(_posterStatus),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Hang every new QR code on the wall automatically'),
            subtitle: const Text('Turn off to test an old poster after mapping a floor again'),
            value: _world.hangNewCodes,
            onChanged: (v) => setState(() => _world.hangNewCodes = v),
          ),
          if (_world.newestPayload != _world.posterPayload)
            TextButton(onPressed: _world.hangNewestCode, child: const Text('Hang the newest QR code now')),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Cover the camera (tracking lost)'),
            value: _sim.conditions.blocked,
            onChanged: (v) => setState(() => _sim.conditions.blocked = v),
          ),
          Row(children: [
            Text('Tracking drift: ${_sim.conditions.driftDegreesPerMeter.toStringAsFixed(1)}° per metre'),
            Expanded(
              child: Slider(
                value: _sim.conditions.driftDegreesPerMeter,
                max: 2,
                divisions: 20,
                onChanged: (v) => setState(() => _sim.conditions.driftDegreesPerMeter = v),
              ),
            ),
          ]),
          for (final problem in _world.problems)
            Text('⚠ $problem', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  String get _posterStatus {
    if (_world.posterPayload == null) return 'Poster: empty. Map a floor in the app to get a QR code.';
    return _world.newestPayload == _world.posterPayload
        ? 'Poster: shows the newest QR code.'
        : 'Poster: shows an OLD QR code.';
  }
}

/// Plan of the building. North is up and the poster is at the top.
class _MapPainter extends CustomPainter {
  _MapPainter(this.sim) : super(repaint: sim.world);
  final Simulator sim;

  @override
  void paint(Canvas canvas, Size size) {
    const minX = -7.5, maxX = 10.5, minZ = -0.7, maxZ = 13.3;
    final scale = min(size.width / (maxX - minX), size.height / (maxZ - minZ));
    final left = (size.width - (maxX - minX) * scale) / 2;
    Offset at(double x, double z) => Offset(left + (x - minX) * scale, (z - minZ) * scale);

    final floor = Paint()..color = const Color(0xFFD5DCE4);
    for (final (x, z) in VirtualWorld.cells) {
      canvas.drawRect(Rect.fromPoints(at(x * 1.0, z * 1.0), at(x + 1.02, z + 1.02)), floor);
    }
    canvas.drawRect(Rect.fromPoints(at(-0.4, -0.2), at(0.4, 0)), Paint()..color = Colors.black);
    _label(canvas, 'Poster', at(0, -0.4));
    VirtualWorld.rooms.forEach((name, p) => _label(canvas, name, at(p.x, p.z + 1.3)));

    final c = sim.world.camera;
    final session = sim.session;
    if (session != null && session.trackingState == ARTrackingState.tracking) {
      // Undo the session's own coordinates to show where its arrows really are.
      final ar = session.arCamera;
      final turn = c.heading - ar.heading;
      Offset place(Vector3D p) {
        final dx = p.x - ar.x, dz = p.z - ar.z;
        return at(c.x + dx * cos(turn) + dz * sin(turn), c.z - dx * sin(turn) + dz * cos(turn));
      }

      if (session.route.length > 1) {
        canvas.drawPath(
          Path()..addPolygon([for (final p in session.route) place(p)], false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = const Color(0xFF00A5B8),
        );
      }
      for (final p in session.anchors) {
        canvas.drawCircle(place(p), 4, Paint()..color = const Color(0xFF00677A));
      }
    }

    final me = at(c.x, c.z);
    final ahead = Offset(-sin(c.heading), -cos(c.heading));
    final side = Offset(-ahead.dy, ahead.dx);
    canvas.drawPath(
      Path()..addPolygon([me + ahead * 14, me - ahead * 7 + side * 8, me - ahead * 7 - side * 8], true),
      Paint()..color = Colors.deepOrange,
    );
  }

  void _label(Canvas canvas, String text, Offset centre) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: const TextStyle(color: Colors.black87, fontSize: 12)),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, centre - Offset(painter.width / 2, painter.height / 2));
  }

  @override
  bool shouldRepaint(_MapPainter oldDelegate) => true;
}
