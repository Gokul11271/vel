import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/app.dart';
import '../../../app/widgets.dart';
import '../../../models/building.dart';
import '../../../models/qr_payload.dart';
import '../../../services/repositories/building_repository.dart';
import '../../../services/repositories/firebase_building_repository.dart';
import '../../ar/presentation/ar_test_screen.dart';
import '../../building/presentation/building_detail_screen.dart';
import '../../building/presentation/create_building_screen.dart';
import '../../localization/presentation/qr_scanner_screen.dart';
import '../../navigation/presentation/destination_selection_screen.dart';

class HomeScreen extends StatefulWidget {
  final BuildingRepository? repository;

  const HomeScreen({super.key, this.repository});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  late final BuildingRepository _repository;
  List<Building> _buildings = [];
  bool _isLoading = true;
  int _waitingUploads = 0;
  Timer? _uploadTimer;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? FirebaseBuildingRepository();
    _loadBuildings();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _uploadTimer?.cancel();
    super.dispose();
  }

  @override
  void didPopNext() => _loadBuildings();

  Future<void> _loadBuildings() async {
    setState(() {
      _isLoading = true;
    });

    final list = await _repository.getAllBuildings();

    if (mounted) {
      setState(() {
        _buildings = list;
        _isLoading = false;
      });
    }
    await _uploadWaiting();
  }

  /// Maps made without internet go to the cloud as soon as that works. This
  /// screen stays open below all others, so it keeps trying during the whole visit.
  Future<void> _uploadWaiting() async {
    final repository = _repository;
    if (repository is! FirebaseBuildingRepository) return;
    final before = await repository.waitingUploads();
    if (mounted) setState(() => _waitingUploads = before);
    final after = before == 0 ? 0 : await repository.uploadWaiting();
    if (!mounted) return;
    setState(() => _waitingUploads = after);
    if (before > 0 && after == 0) showMessage(context, 'All maps are in the cloud');
    _uploadTimer?.cancel();
    if (after > 0) _uploadTimer = Timer(const Duration(seconds: 30), _uploadWaiting);
  }

  Future<void> _startNavigationFlow() async {
    final payload = await Navigator.of(context).push<QRPayload>(
      MaterialPageRoute(
        builder: (_) => QrScannerScreen(repository: _repository),
      ),
    );

    if (payload != null && mounted) {
      final building = await _repository.getBuildingById(payload.buildingId);
      final floor = await _repository.getFloorById(payload.buildingId, payload.floorId);

      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => DestinationSelectionScreen(
              buildingId: payload.buildingId,
              floorId: payload.floorId,
              buildingName: building?.name ?? payload.buildingId,
              floorName: floor?.name ?? payload.floorId,
              repository: _repository,
              qrPayload: payload,
            ),
          ),
        );
      }
    }
  }

  Future<void> _startRegisterBuildingFlow() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CreateBuildingScreen(repository: _repository),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PathLume'),
        actions: [
          IconButton(
            icon: const Icon(Icons.view_in_ar_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ArTestScreen()),
            ),
            tooltip: 'Test AR on this phone',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _startRegisterBuildingFlow,
        icon: const Icon(Icons.add),
        label: const Text('Add building'),
      ),
      body: RefreshIndicator(
        onRefresh: _loadBuildings,
        child: ListView(
          // Room for the button that floats over the end of the list.
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            MessageCard(
              tone: Tone.primary,
              icon: Icons.near_me_outlined,
              title: 'Find your way',
              text: 'Scan the QR code on the start poster, choose a room and follow the arrows on the floor.',
              children: [
                FilledButton.icon(
                  onPressed: _startNavigationFlow,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan QR code'),
                ),
              ],
            ),
            if (_waitingUploads > 0) ...[
              const SizedBox(height: 8),
              MessageCard(
                tone: Tone.attention,
                icon: Icons.cloud_upload_outlined,
                title: 'Waiting for upload',
                text: 'Your latest changes are only on this phone. They go to the cloud by themselves '
                    'when the internet works.',
                children: [OutlinedButton(onPressed: _uploadWaiting, child: const Text('Upload now'))],
              ),
            ],
            const SizedBox(height: 24),
            Text('Buildings', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (_isLoading && _buildings.isEmpty)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (_buildings.isEmpty)
              const EmptyState(
                icon: Icons.domain_add_outlined,
                title: 'No buildings yet',
                text: 'Add a building to map its first floor.',
              )
            else
              for (final building in _buildings) _buildBuildingCard(building),
          ],
        ),
      ),
    );
  }

  Widget _buildBuildingCard(Building building) {
    final floors = building.floors.length;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.apartment)),
        title: Text(building.name),
        subtitle: Text([
          floors == 1 ? '1 floor' : '$floors floors',
          if (building.address != null) building.address!,
        ].join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => BuildingDetailScreen(buildingId: building.buildingId, repository: _repository),
          ),
        ),
      ),
    );
  }
}
