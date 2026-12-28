import 'package:flutter/material.dart';

/// Material 3 theme. Every colour comes from one seed colour, so screens use
/// `Theme.of(context).colorScheme` and never a colour of their own.
class AppTheme {
  static const Color _seed = Color(0xFF006874);

  static ThemeData get light => _theme(Brightness.light);
  static ThemeData get dark => _theme(Brightness.dark);

  static ThemeData _theme(Brightness brightness) {
    const buttonSize = Size(64, 48);
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: brightness),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: buttonSize)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: buttonSize)),
    );
  }
}
