import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/photo_storage.dart';
import '../models/visit.dart';
import '../visits_controller.dart';

/// Screen 2: log one visit. Saving is local and instant; no network needed.
class LogVisitScreen extends StatefulWidget {
  const LogVisitScreen({super.key, required this.controller});
  final VisitsController controller;

  @override
  State<LogVisitScreen> createState() => _LogVisitScreenState();
}

class _LogVisitScreenState extends State<LogVisitScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shop = TextEditingController();
  final _note = TextEditingController();
  VisitOutcome? _outcome;
  bool _outcomeMissing = false;
  String? _pickedPath; // temp path from the picker
  bool _saving = false;

  // Generated up front so the photo file can be named after the visit.
  late final String _visitId = widget.controller.newId();

  @override
  void dispose() {
    _shop.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 75,
      );
      if (file != null) setState(() => _pickedPath = file.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not get a photo: $e')));
    }
  }

  Future<void> _choosePhotoSource() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source != null) await _pickPhoto(source);
  }

  Future<void> _save() async {
    final validForm = _formKey.currentState!.validate();
    setState(() => _outcomeMissing = _outcome == null);
    if (!validForm || _outcome == null) return;

    setState(() => _saving = true);
    try {
      String? photo;
      if (_pickedPath != null) {
        photo = await PhotoStorage.keep(_pickedPath!, _visitId);
      }
      await widget.controller.logVisit(
        id: _visitId,
        shopName: _shop.text,
        outcome: _outcome!,
        note: _note.text,
        photoPath: photo,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save the visit: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Log a visit')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _shop,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Shop name',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Enter the shop name'
                  : null,
            ),
            const SizedBox(height: 20),
            Text('Outcome', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in VisitOutcome.values)
                  ChoiceChip(
                    label: Text(o.label),
                    selected: _outcome == o,
                    onSelected: (_) => setState(() {
                      _outcome = o;
                      _outcomeMissing = false;
                    }),
                  ),
              ],
            ),
            if (_outcomeMissing)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 12),
                child: Text(
                  'Choose an outcome',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _note,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'What was discussed, next steps…',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Shop front photo (optional)',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            if (_pickedPath == null)
              OutlinedButton.icon(
                onPressed: _choosePhotoSource,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Add photo'),
              )
            else
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(_pickedPath!),
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton.filledTonal(
                      tooltip: 'Remove photo',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _pickedPath = null),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: const Text('Save visit'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Saved on your phone right away. Syncs when there is signal.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
