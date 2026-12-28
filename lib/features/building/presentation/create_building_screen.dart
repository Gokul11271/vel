import 'package:flutter/material.dart';
import '../../../app/widgets.dart';
import '../../../core/utils/short_id.dart';
import '../../../models/building.dart';
import '../../../services/repositories/building_repository.dart';
import 'add_floor_screen.dart';

class CreateBuildingScreen extends StatefulWidget {
  final BuildingRepository repository;

  const CreateBuildingScreen({super.key, required this.repository});

  @override
  State<CreateBuildingScreen> createState() => _CreateBuildingScreenState();
}

class _CreateBuildingScreenState extends State<CreateBuildingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSaving = true;
    });

    final buildingId = shortId('b');
    final newBuilding = Building(
      buildingId: buildingId,
      name: _nameController.text.trim(),
      address: _descController.text.trim().isNotEmpty
          ? _descController.text.trim()
          : null,
      floors: const [],
    );

    await widget.repository.saveBuilding(newBuilding);

    if (!mounted) return;

    showMessage(context, 'Building "${newBuilding.name}" created!');

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AddFloorScreen(
          buildingId: buildingId,
          repository: widget.repository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add building')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Visitors see this name when they scan a QR code.'),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Building name',
                    hintText: 'College Main Building',
                    prefixIcon: Icon(Icons.apartment),
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a building name.' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _descController,
                  decoration: const InputDecoration(
                    labelText: 'Address or description (optional)',
                    prefixIcon: Icon(Icons.notes),
                  ),
                ),
                const SizedBox(height: 24),
                BusyButton(
                  isBusy: _isSaving,
                  onPressed: _submit,
                  icon: Icons.check,
                  label: 'Create building',
                  busyLabel: 'Creating...',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
