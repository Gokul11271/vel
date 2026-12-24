import 'package:flutter/material.dart';
import 'core/platform/ar_platform.dart';
import 'simulator/simulator.dart';
import 'simulator/simulator_page.dart';

/// Runs the app in a browser on a PC, inside a virtual building:
/// `flutter run -d chrome -t lib/main_simulator.dart`
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final simulator = Simulator();
  ARPlatform.instance = simulator;
  runApp(SimulatorPage(simulator: simulator));
}
