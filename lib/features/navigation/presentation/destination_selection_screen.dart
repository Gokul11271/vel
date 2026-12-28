import 'package:flutter/material.dart';
import '../../../app/destination_category.dart';
import '../../../app/widgets.dart';
import '../../../models/destination.dart';
import '../../../models/qr_payload.dart';
import '../../../services/repositories/building_repository.dart';
import 'destination_list.dart';
import 'navigation_screen.dart';

class DestinationSelectionScreen extends StatefulWidget {
  final String buildingId;
  final String floorId;
  final String buildingName;
  final String floorName;
  final BuildingRepository repository;
  final QRPayload? qrPayload;

  const DestinationSelectionScreen({
    super.key,
    required this.buildingId,
    required this.floorId,
    required this.buildingName,
    required this.floorName,
    required this.repository,
    this.qrPayload,
  });

  @override
  State<DestinationSelectionScreen> createState() => _DestinationSelectionScreenState();
}

class _DestinationSelectionScreenState extends State<DestinationSelectionScreen> {
  List<Destination>? _destinations;

  @override
  void initState() {
    super.initState();
    _loadDestinations();
  }

  Future<void> _loadDestinations() async {
    final destinations = await widget.repository.getDestinations(widget.buildingId, widget.floorId);
    if (mounted) setState(() => _destinations = destinations);
  }

  Future<void> _confirmAndStartNavigation(Destination destination) async {
    final start = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Icon(categoryIcon(destination.category))),
                title: Text('Go to ${destination.name}'),
                subtitle: Text('${widget.buildingName} · ${widget.floorName}'),
              ),
              const SizedBox(height: 8),
              const Text('Stay at the start poster. You line up the phone with it in the next step.'),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.near_me_outlined),
                label: const Text('Start navigation'),
              ),
            ],
          ),
        ),
      ),
    );
    if (start != true || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NavigationScreen(
          buildingId: widget.buildingId,
          floorId: widget.floorId,
          buildingName: widget.buildingName,
          floorName: widget.floorName,
          destination: destination,
          repository: widget.repository,
          qrPayload: widget.qrPayload,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final destinations = _destinations;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Where to?'),
            Text('${widget.buildingName} · ${widget.floorName}', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      body: destinations == null
          ? const Center(child: CircularProgressIndicator())
          : destinations.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    child: EmptyState(
                      icon: Icons.location_off_outlined,
                      title: 'No destinations yet',
                      text: 'Nobody has added a destination to ${widget.floorName}.',
                      action: FilledButton.tonal(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Go back'),
                      ),
                    ),
                  ),
                )
              : SafeArea(
                  child: DestinationList(destinations: destinations, onSelected: _confirmAndStartNavigation),
                ),
    );
  }
}
