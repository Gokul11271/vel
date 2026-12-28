import 'package:flutter/material.dart';
import 'core/platform/ar_platform.dart';
import 'simulator/demo_building.dart';
import 'simulator/simulator.dart';
import 'simulator/simulator_page.dart';

/// Runs the app in a browser on a PC, inside a virtual building:
/// `flutter run -d chrome -t lib/main_simulator.dart`
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final simulator = Simulator();
  ARPlatform.instance = simulator;
  await loadDemoBuilding(simulator.repository);
  runApp(SimulatorPage(simulator: simulator));
}
