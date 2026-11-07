import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_session.dart';
import '../models/scan_set.dart';
import '../services/export_service.dart';
import '../services/folder_storage_channel.dart';
import '../widgets/tag_editor.dart';
import 'home_screen.dart';

class ExportScreen extends StatefulWidget {
  final ScanSession session;
  const ExportScreen({super.key, required this.session});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  late final TextEditingController _nameController;
  bool _wantPdf = true;
  bool _wantImages = false;
  bool _wantWord = false;
  bool _saving = false;
  List<String> _tags = [];
  String? _folderName;
  bool _alsoSaveToFolder = true;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: _defaultName());
    FolderStorageChannel().getSavedFolderDisplayName().then((name) {
      if (mounted) setState(() => _folderName = name);
    });
  }

  String _defaultName() {
    final now = DateTime.now();
    final label = widget.session.mode.label;
    return '$label ${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _saveAndExport() async {
    if (!_wantPdf && !_wantImages && !_wantWord) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose at least one export format')),
      );
      return;
    }
    setState(() => _saving = true);

    final session = widget.session;
    final scanSet = ScanSet(
      id: const Uuid().v4(),
      name: _nameController.text.trim().isEmpty ? _defaultName() : _nameController.text.trim(),
      mode: session.mode,
      createdAt: DateTime.now(),
      recognizedText: session.mode == ScanMode.card ? '' : session.recognizedText,
      cardFields: session.mode == ScanMode.card
          ? CardFields(
              name: session.cardFields['name'] ?? '',
              company: session.cardFields['company'] ?? '',
              phone: session.cardFields['phone'] ?? '',
              email: session.cardFields['email'] ?? '',
            )
          : null,
      tags: _tags,
      pages: [
        for (var i = 0; i < session.pageImagePaths.length; i++)
          ScanPage(scanSetId: '', imagePath: session.pageImagePaths[i], pageOrder: i),
      ],
    );

    await ScanRepository().saveScanSet(scanSet);

    final exporter = ExportService();
    final filesToShare = <String>[];
    if (_wantPdf) {
      final f = await exporter.exportPdf(scanSet, reuseExistingPdfPath: session.pdfPath);
      filesToShare.add(f.path);
    }
    if (_wantImages) {
      final files = await exporter.exportImages(scanSet);
      filesToShare.addAll(files.map((f) => f.path));
    }
    if (_wantWord) {
      final f = await exporter.exportWordCompatible(scanSet);
      filesToShare.add(f.path);
    }

    if (_folderName != null && _alsoSaveToFolder) {
      final folder = FolderStorageChannel();
      for (final path in filesToShare) {
        final mime = switch (p.extension(path).toLowerCase()) {
          '.pdf' => 'application/pdf',
          '.jpg' || '.jpeg' => 'image/jpeg',
          '.png' => 'image/png',
          '.rtf' => 'application/rtf',
          _ => 'application/octet-stream',
        };
        await folder.writeToSavedFolder(sourcePath: path, fileName: p.basename(path), mimeType: mime);
      }
    }

    if (!mounted) return;
    setState(() => _saving = false);

    if (filesToShare.isNotEmpty) {
      await Share.shareXFiles(filesToShare.map((p) => XFile(p)).toList());
    }

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Export')),
      body: _saving
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(labelText: 'Scan name', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  title: const Text('PDF (all pages combined)'),
                  value: _wantPdf,
                  onChanged: (v) => setState(() => _wantPdf = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('JPEG / PNG (one file per page)'),
                  value: _wantImages,
                  onChanged: (v) => setState(() => _wantImages = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('Word-compatible document (.rtf)'),
                  value: _wantWord,
                  onChanged: (v) => setState(() => _wantWord = v ?? false),
                ),
                if (_folderName != null)
                  CheckboxListTile(
                    title: Text('Also save a copy to "$_folderName"'),
                    subtitle: const Text('Your chosen export folder — change it in Settings.'),
                    value: _alsoSaveToFolder,
                    onChanged: (v) => setState(() => _alsoSaveToFolder = v ?? false),
                  ),
                const SizedBox(height: 16),
                TagEditor(initialTags: _tags, onChanged: (tags) => _tags = tags),
                const SizedBox(height: 16),
                const Text(
                  'Scanning works fully offline after the one-time setup described in Settings → Guide.',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _saving ? null : _saveAndExport,
            child: const Text('Save to Library & export'),
          ),
        ),
      ),
    );
  }
}
