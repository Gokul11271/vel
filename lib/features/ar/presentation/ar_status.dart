import 'package:flutter/material.dart';
import '../../../app/widgets.dart';
import '../../../models/ar_tracking_state.dart';

/// What keeps AR from running on this phone, if anything.
enum ArProblem { unsupported, noCameraPermission }

/// The same status line on every screen that maps or tests AR.
class ArStatusCard extends StatelessWidget {
  final ARTrackingState tracking;
  final bool isChecking;
  final ArProblem? problem;
  final List<(String, String)> more;

  const ArStatusCard({
    super.key,
    required this.tracking,
    required this.isChecking,
    required this.problem,
    this.more = const [],
  });

  @override
  Widget build(BuildContext context) {
    final trackingText = switch (tracking) {
      ARTrackingState.tracking => 'Active',
      ARTrackingState.initializing => 'Starting',
      ARTrackingState.paused => 'Paused',
      ARTrackingState.stopped => 'Stopped',
      ARTrackingState.error => 'Failed',
    };
    final isUnsupported = problem == ArProblem.unsupported;
    return FactsCard([
      ('ARCore', isChecking ? 'Checking' : (isUnsupported ? 'Not supported' : 'Ready'), isUnsupported),
      ('Tracking', trackingText, tracking == ARTrackingState.error),
      for (final (label, value) in more) (label, value, false),
    ]);
  }
}

/// Explains an [ArProblem] and offers a way out where there is one.
class ArProblemCard extends StatelessWidget {
  final ArProblem problem;
  final VoidCallback onRetry;

  const ArProblemCard({super.key, required this.problem, required this.onRetry});

  @override
  Widget build(BuildContext context) => switch (problem) {
        ArProblem.unsupported => const MessageCard(
            tone: Tone.error,
            icon: Icons.phonelink_erase_outlined,
            title: 'This phone does not support AR',
            text: 'PathLume needs Google Play Services for AR, which is not available for this phone.',
          ),
        ArProblem.noCameraPermission => MessageCard(
            tone: Tone.error,
            icon: Icons.no_photography_outlined,
            title: 'Camera access is needed',
            text: 'The camera finds the floor and your position. Pictures are not stored.',
            children: [FilledButton(onPressed: onRetry, child: const Text('Allow camera'))],
          ),
      };
}
