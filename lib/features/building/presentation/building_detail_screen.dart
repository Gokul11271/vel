import 'package:flutter/material.dart';
import '../../../app/app.dart';
import '../../../app/widgets.dart';
import '../../../models/building.dart';
import '../../../models/floor.dart';
import '../../../models/navigation_node.dart';
import '../../../models/qr_payload.dart';
import '../../../services/repositories/building_repository.dart';
import '../../localization/presentation/qr_scanner_screen.dart';
import '../../navigation/presentation/destination_selection_screen.dart';
import '../../qr/presentation/floor_qr_screen.dart';
import '../../registration/presentation/floor_registration_screen.dart';
import 'add_floor_screen.dart';

class BuildingDetailScreen extends StatefulWidget {
  final String buildingId;
  final BuildingRepository repository;

  const BuildingDetailScreen({
    super.key,
    required this.buildingId,
    required this.repository,
  });

  @override
  State<BuildingDetailScreen> createState() => _BuildingDetailScreenState();
}

class _BuildingDetailScreenState extends State<BuildingDetailScreen> with RouteAware {
  Building? _building;
  List<Floor> _floors = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPopNext() => _loadData();

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
    });

    final b = await widget.repository.getBuildingById(widget.buildingId);
    final floors = await widget.repository.getFloorsForBuilding(widget.buildingId);

    if (mounted) {
      setState(() {
        _building = b;
        _floors = floors;
        _isLoading = false;
      });
    }
  }

  Future<void> _addFloor() => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AddFloorScreen(buildingId: widget.buildingId, repository: widget.repository),
        ),
      );

  Future<void> _mapFloor(Floor floor) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloorRegistrationScreen(
            buildingId: widget.buildingId,
            floorId: floor.floorId,
            floorName: floor.name,
            repository: widget.repository,
          ),
        ),
      );

  Future<void> _showQrCode(Floor floor) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloorQrScreen(buildingName: _building?.name ?? 'Building', floor: floor),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final address = _building?.address;
    return Scaffold(
      appBar: AppBar(title: Text(_building?.name ?? 'Building')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addFloor,
        icon: const Icon(Icons.add),
        label: const Text('Add floor'),
      ),
      body: _isLoading && _building == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  if (address != null) ...[Text(address), const SizedBox(height: 16)],
                  if (_floors.isEmpty)
                    const EmptyState(
                      icon: Icons.layers_outlined,
                      title: 'No floors yet',
                      text: 'Add a floor, then walk through it with your phone to map it.',
                    )
                  else
                    for (final floor in _floors) _buildFloorCard(floor),
                ],
              ),
            ),
    );
  }

  Widget _buildFloorCard(Floor floor) {
    final theme = Theme.of(context);
    final isMapped = floor.nodes.isNotEmpty;
    final rooms = floor.destinations.length;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: CircleAvatar(child: Text('${floor.floorNumber}')),
              title: Text(floor.name),
              subtitle: Text(
                floor.isReady
                    ? 'Ready · ${rooms == 1 ? '1 destination' : '$rooms destinations'}'
                    : isMapped
                        ? 'Not finished: map this floor again'
                        : 'Not mapped yet',
                style: floor.isReady ? null : TextStyle(color: theme.colorScheme.error),
              ),
              trailing: PopupMenuButton<VoidCallback>(
                tooltip: 'More for this floor',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (isMapped)
                    PopupMenuItem(value: () => _showRouteDataDialog(floor), child: const Text('Map details')),
                  PopupMenuItem(value: () => _confirmDeleteFloor(floor), child: const Text('Delete floor')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (floor.isReady) ...[
                    FilledButton.icon(
                      onPressed: () => _startNavigation(floor),
                      icon: const Icon(Icons.near_me_outlined),
                      label: const Text('Start navigation'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showQrCode(floor),
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('QR code'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _mapFloor(floor),
                      icon: const Icon(Icons.directions_walk),
                      label: const Text('Map again'),
                    ),
                  ] else
                    FilledButton.icon(
                      onPressed: () => _mapFloor(floor),
                      icon: const Icon(Icons.directions_walk),
                      label: const Text('Map floor'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startNavigation(Floor floor) async {
    final payload = await Navigator.of(context).push<QRPayload>(
      MaterialPageRoute(
        builder: (_) => QrScannerScreen(
          buildingId: widget.buildingId,
          floorId: floor.floorId,
          floorName: floor.name,
          repository: widget.repository,
        ),
      ),
    );
    if (payload == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DestinationSelectionScreen(
          buildingId: widget.buildingId,
          floorId: floor.floorId,
          buildingName: _building?.name ?? widget.buildingId,
          floorName: floor.name,
          repository: widget.repository,
          qrPayload: payload,
        ),
      ),
    );
  }

  Future<void> _confirmDeleteFloor(Floor floor) async {
    final confirmed = await askUser(
      context,
      title: 'Delete "${floor.name}"?',
      text: 'This deletes its map and all its destinations. Its QR code stops working. You cannot undo this.',
      confirm: 'Delete',
      isDestructive: true,
    );
    if (!confirmed) return;
    await widget.repository.deleteFloor(widget.buildingId, floor.floorId);
    if (mounted) await _loadData();
  }

  void _showRouteDataDialog(Floor floor) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${floor.name}: map details'),
        content: SingleChildScrollView(
          child: Text([
            'Points: ${floor.nodes.length}',
            'Connections: ${floor.edges.length}',
            'Destinations: ${floor.destinations.map((d) => d.name).join(', ')}',
            '',
            for (final n in floor.nodes)
              '${n.name} (${n.type.nameString}): '
                  '${n.position.x.toStringAsFixed(1)}, ${n.position.y.toStringAsFixed(1)}, ${n.position.z.toStringAsFixed(1)}',
          ].join('\n')),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      ),
    );
  }
}
