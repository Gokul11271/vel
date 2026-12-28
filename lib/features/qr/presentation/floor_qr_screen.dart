import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../app/widgets.dart';
import '../../../models/floor.dart';

class FloorQrScreen extends StatelessWidget {
  final String buildingName;
  final Floor floor;

  /// Whether other phones can load this map; null if that is not known.
  final bool? isInCloud;

  const FloorQrScreen({
    super.key,
    required this.buildingName,
    required this.floor,
    this.isInCloud,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final routeCode = '${floor.buildingId}/${floor.floorId}';
    return Scaffold(
      appBar: AppBar(title: const Text('Start poster')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(buildingName, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
              Text(floor.name, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Center(
                // Always dark on white: scanners need the contrast.
                child: Card(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: QrImageView(
                      data: floor.qrPayload,
                      version: QrVersions.auto,
                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                      size: 240,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const MessageCard(
                icon: Icons.push_pin_outlined,
                title: 'Hang it where you started',
                text: 'Put it on the wall you faced when you added the start point, at the same height as your phone.',
              ),
              if (isInCloud == true) ...[
                const SizedBox(height: 16),
                const MessageCard(
                  icon: Icons.cloud_done_outlined,
                  title: 'Saved in the cloud',
                  text: 'Every phone with PathLume can use this QR code now.',
                ),
              ],
              if (isInCloud == false) ...[
                const SizedBox(height: 16),
                const MessageCard(
                  tone: Tone.attention,
                  icon: Icons.cloud_off_outlined,
                  title: 'Only on this phone',
                  text: 'Other phones cannot use this QR code yet. The map is uploaded by itself when the '
                      'internet works. The home screen shows when that is done.',
                ),
              ],
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  title: const Text('Route code'),
                  subtitle: Text(routeCode),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy),
                    tooltip: 'Copy the route code',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: routeCode));
                      showMessage(context, 'Route code copied');
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
