import 'package:flutter/material.dart';

/// Kinds of places a mapper can choose from. Maps store the name.
const Map<String, IconData> destinationCategories = {
  'Room': Icons.meeting_room_outlined,
  'Lab': Icons.science_outlined,
  'Office': Icons.work_outline,
  'Washroom': Icons.wc,
  'Lift': Icons.elevator_outlined,
  'Exit': Icons.exit_to_app,
};

IconData categoryIcon(String category) => destinationCategories[category] ?? Icons.place_outlined;
