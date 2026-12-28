import 'package:flutter/material.dart';
import '../../../app/widgets.dart';
import '../../../core/utils/short_id.dart';
import '../../../models/floor.dart';
import '../../../services/repositories/building_repository.dart';

import '../../registration/presentation/floor_registration_screen.dart';

class AddFloorScreen extends StatefulWidget {
  final String buildingId;
  final BuildingRepository repository;

  const AddFloorScreen({
    super.key,
    required this.buildingId,
    required this.repository,
  });

  @override
  State<AddFloorScreen> createState() => _AddFloorScreenState();
}

class _AddFloorScreenState extends State<AddFloorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _numController = TextEditingController(text: '0');
  final _nameController = TextEditingController(text: 'Ground Floor');
  bool _isSaving = false;

  @override
  void dispose() {
    _numController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSaving = true;
    });

    final floorNumber = int.parse(_numController.text.trim());
    final floorId = shortId('f');

    final newFloor = Floor(
      floorId: floorId,
      buildingId: widget.buildingId,
      floorNumber: floorNumber,
      name: _nameController.text.trim(),
    );

    await widget.repository.saveFloor(newFloor);

    if (!mounted) return;

    showMessage(context, 'Floor "${newFloor.name}" created!');

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => FloorRegistrationScreen(
          buildingId: widget.buildingId,
          floorId: newFloor.floorId,
          floorName: newFloor.name,
          repository: widget.repository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add floor')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Use 0 for the ground floor and -1 for a basement.'),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _numController,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  decoration: const InputDecoration(labelText: 'Floor number', prefixIcon: Icon(Icons.numbers)),
                  validator: (value) =>
                      int.tryParse((value ?? '').trim()) == null ? 'Enter a whole number, such as 0, 1 or -1.' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Floor name', prefixIcon: Icon(Icons.layers_outlined)),
                  validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a floor name.' : null,
                ),
                const SizedBox(height: 24),
                BusyButton(
                  isBusy: _isSaving,
                  onPressed: _submit,
                  icon: Icons.directions_walk,
                  label: 'Start mapping',
                  busyLabel: 'Starting...',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
