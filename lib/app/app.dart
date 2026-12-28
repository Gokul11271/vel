import 'package:flutter/material.dart';
import '../services/repositories/building_repository.dart';
import 'app_theme.dart';
import '../features/home/presentation/home_screen.dart';

/// Tells a list screen when it becomes visible again, so it can reload.
final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();

class PathlumeApp extends StatelessWidget {
  final BuildingRepository? repository;

  const PathlumeApp({super.key, this.repository});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PathLume',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      navigatorObservers: [routeObserver],
      home: HomeScreen(repository: repository),
    );
  }
}
