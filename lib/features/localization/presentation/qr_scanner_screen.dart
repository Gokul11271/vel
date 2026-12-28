import 'package:flutter/material.dart';
import '../../../app/widgets.dart';
import '../../../core/platform/ar_platform.dart';
import '../../../models/navigation_graph.dart';
import '../../../models/qr_payload.dart';
import '../../../navigation_core/graph_validator.dart';
import '../../../services/repositories/building_repository.dart';
import '../../../services/repositories/firebase_building_repository.dart';

class QrScannerScreen extends StatefulWidget {
  final String? buildingId;
  final String? floorId;
  final String? floorName;
  final BuildingRepository repository;

  const QrScannerScreen({
    super.key,
    this.buildingId,
    this.floorId,
    this.floorName,
    required this.repository,
  });

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  bool _isProcessing = false;
  String? _statusMessage;
  String? _errorMessage;
  final GraphValidator _graphValidator = GraphValidator();

  void _handleCode(String code) {
    if (!_isProcessing) _validateAndReturn(code);
  }

  Future<void> _validateAndReturn(String rawContent) async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _statusMessage = 'QR code found';
    });

    final payload = QRPayload.deserialize(rawContent);

    if (payload == null) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusMessage = null;
          _errorMessage = 'This is not a PathLume QR code.';
        });
      }
      return;
    }

    if (widget.buildingId != null && payload.buildingId != widget.buildingId) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusMessage = null;
          _errorMessage = 'This QR code belongs to a different building.';
        });
      }
      return;
    }

    if (widget.floorId != null && payload.floorId != widget.floorId) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusMessage = null;
          _errorMessage = 'This QR code belongs to a different floor.';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _statusMessage = 'Loading the map';
      });
    }

    try {
      final floor = await widget.repository.getFloorByQrPayload(rawContent);

      if (floor == null) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = null;
            _errorMessage = 'The map of this floor was not found. Check the internet connection and scan again.';
          });
        }
        return;
      }

      // Verify retrieved floor against QR
      if (floor.buildingId != payload.buildingId ||
          floor.floorId != payload.floorId) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = null;
            _errorMessage = 'The map does not match this QR code.';
          });
        }
        return;
      }

      // The map starts at the newest poster, which may hang somewhere else.
      if (!FirebaseBuildingRepository.matchesQr(floor, payload)) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = null;
            _errorMessage = 'This QR code is out of date. The floor was mapped again: scan the newest QR code.';
          });
        }
        return;
      }

      // Reconstruct and validate graph
      final graph = NavigationGraph(
        floorId: floor.floorId,
        nodes: floor.nodes,
        edges: floor.edges,
      );

      final valResult = _graphValidator.validateGraph(
        graph,
        destinations: floor.destinations,
      );

      if (!valResult.isValid) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = null;
            _errorMessage = 'The map of this floor is damaged. It must be mapped again.';
          });
        }
        return;
      }

      if (floor.destinations.isEmpty) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = null;
            _errorMessage = 'This floor has no destinations yet.';
          });
        }
        return;
      }

      if (mounted) {
        setState(() {
          _statusMessage = '${floor.name} loaded';
        });
      }

      await Future.delayed(const Duration(milliseconds: 50));

      if (mounted) {
        Navigator.of(context).pop(payload);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusMessage = null;
          _errorMessage = 'The map could not be loaded. Check the internet connection and scan again.';
        });
      }
    }
  }

  Future<void> _showManualInputDialog() async {
    final code = await showDialog<String>(context: context, builder: (_) => const _CodeDialog());
    if (code != null && code.isNotEmpty && mounted) await _validateAndReturn(QRPayload.cleanTyped(code));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan the start poster')),
      body: Stack(
        children: [
          ARPlatform.instance.buildQrCamera(active: !_isProcessing, onCode: _handleCode),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MessageCard(
                    icon: Icons.qr_code_scanner,
                    title: 'Point the camera at the QR code',
                    text: widget.floorName == null
                        ? 'It hangs where your route starts.'
                        : 'Use the poster of ${widget.floorName}.',
                  ),
                  const Spacer(),
                  if (_statusMessage != null) ...[
                    MessageCard(
                      tone: Tone.primary,
                      title: _statusMessage!,
                      children: const [LinearProgressIndicator()],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_errorMessage != null) ...[
                    MessageCard(tone: Tone.error, icon: Icons.error_outline, title: _errorMessage!),
                    const SizedBox(height: 16),
                  ],
                  FilledButton.tonalIcon(
                    onPressed: _showManualInputDialog,
                    icon: const Icon(Icons.keyboard_outlined),
                    label: const Text('Enter the code instead'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog();

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_code.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Enter the route code'),
        content: TextField(
          controller: _code,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Route code',
            helperText: 'Shown under the QR code, for example bmjk2x9qa/fmjk2x9qb. Capitals do not matter.',
            helperMaxLines: 2,
          ),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Continue')),
        ],
      );
}
