import 'package:flutter/material.dart';

/// What a [MessageCard] is about; decides its colours.
enum Tone { normal, primary, attention, error }

extension on Tone {
  (Color, Color) colors(ColorScheme scheme) => switch (this) {
        Tone.normal => (scheme.surfaceContainerHigh, scheme.onSurface),
        Tone.primary => (scheme.primaryContainer, scheme.onPrimaryContainer),
        Tone.attention => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
        Tone.error => (scheme.errorContainer, scheme.onErrorContainer),
      };
}

/// An icon, a title, an explanation and optional actions below them.
class MessageCard extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? text;
  final Tone tone;
  final List<Widget> children;

  const MessageCard({
    super.key,
    this.icon,
    required this.title,
    this.text,
    this.tone = Tone.normal,
    this.children = const [],
  });

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = tone.colors(Theme.of(context).colorScheme);
    final textTheme = Theme.of(context).textTheme.apply(bodyColor: foreground, displayColor: foreground);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: background,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              if (icon != null) ...[Icon(icon, size: 32, color: foreground), const SizedBox(width: 16)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: textTheme.titleMedium),
                  if (text != null) ...[const SizedBox(height: 4), Text(text!, style: textTheme.bodyMedium)],
                ]),
              ),
            ]),
            if (children.isNotEmpty) const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// For a list or screen that has nothing to show yet.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  const EmptyState({super.key, required this.icon, required this.title, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// Short facts in a row that wraps: a small label above each value.
class FactsCard extends StatelessWidget {
  /// Label, value, and whether the value is a problem.
  final List<(String, String, bool)> facts;

  const FactsCard(this.facts, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 8,
            children: [
              for (final (label, value, isProblem) in facts)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  Text(
                    value,
                    style: theme.textTheme.labelLarge?.copyWith(color: isProblem ? theme.colorScheme.error : null),
                  ),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// A button that shows progress and cannot be tapped while [isBusy].
class BusyButton extends StatelessWidget {
  final bool isBusy;
  final VoidCallback onPressed;
  final IconData icon;
  final String label;
  final String busyLabel;

  const BusyButton({
    super.key,
    required this.isBusy,
    required this.onPressed,
    required this.icon,
    required this.label,
    required this.busyLabel,
  });

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        onPressed: isBusy ? null : onPressed,
        icon: isBusy
            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(icon),
        label: Text(isBusy ? busyLabel : label),
      );
}

/// Replaces the current message, so a queue of old ones never blocks the screen.
void showMessage(BuildContext context, String text, {bool isError = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text(text, style: isError ? TextStyle(color: scheme.onErrorContainer) : null),
      backgroundColor: isError ? scheme.errorContainer : null,
      duration: const Duration(seconds: 2),
    ));
}

/// Whether the user chose [confirm].
Future<bool> askUser(
  BuildContext context, {
  required String title,
  required String text,
  required String confirm,
  String cancel = 'Cancel',
  bool isDestructive = false,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(cancel)),
          FilledButton(
            style: isDestructive
                ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError)
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirm),
          ),
        ],
      );
    },
  );
  return answer ?? false;
}
