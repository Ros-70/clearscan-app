import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import '../services/export_service.dart';
import '../widgets/tag_editor.dart';
import 'adjust_screen.dart';

class ScanDetailScreen extends StatefulWidget {
  final String scanSetId;
  const ScanDetailScreen({super.key, required this.scanSetId});

  @override
  State<ScanDetailScreen> createState() => _ScanDetailScreenState();
}

class _ScanDetailScreenState extends State<ScanDetailScreen> {
  final _repo = ScanRepository();
  ScanSet? _scan;
  bool _loading = true;
  bool _exporting = false;

  TextEditingController? _textController;
  TextEditingController? _nameController;
  TextEditingController? _companyController;
  TextEditingController? _phoneController;
  TextEditingController? _emailController;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _textController?.dispose();
    _nameController?.dispose();
    _companyController?.dispose();
    _phoneController?.dispose();
    _emailController?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final scan = await _repo.getScanSet(widget.scanSetId);
    if (!mounted) return;
    setState(() {
      _scan = scan;
      _loading = false;
      _dirty = false;
      _textController = TextEditingController(text: scan?.recognizedText ?? '');
      _nameController = TextEditingController(text: scan?.cardFields?.name ?? '');
      _companyController = TextEditingController(text: scan?.cardFields?.company ?? '');
      _phoneController = TextEditingController(text: scan?.cardFields?.phone ?? '');
      _emailController = TextEditingController(text: scan?.cardFields?.email ?? '');
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this scan?'),
        content: const Text('This removes it and its pages from the Library. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _repo.deleteScanSet(widget.scanSetId);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _exportAgain() async {
    final scan = _scan;
    if (scan == null) return;
    setState(() => _exporting = true);
    final exporter = ExportService();
    final pdf = await exporter.exportPdf(scan);
    if (!mounted) return;
    setState(() => _exporting = false);
    await Share.shareXFiles([XFile(pdf.path)]);
  }

  Future<void> _saveEdits() async {
    final scan = _scan;
    if (scan == null) return;
    if (scan.mode == ScanMode.card) {
      await _repo.updateCardFields(
        scan.id,
        CardFields(
          name: _nameController!.text,
          company: _companyController!.text,
          phone: _phoneController!.text,
          email: _emailController!.text,
        ),
      );
    } else {
      await _repo.updateRecognizedText(scan.id, _textController!.text);
    }
    if (!mounted) return;
    setState(() => _dirty = false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Future<void> _openAdjust(String path) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => AdjustScreen(imagePath: path)),
    );
    if (changed == true) {
      PaintingBinding.instance.imageCache.evict(FileImage(File(path)));
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scan = _scan;
    return Scaffold(
      appBar: AppBar(
        title: Text(scan?.name ?? 'Scan'),
        actions: [
          if (_dirty)
            IconButton(icon: const Icon(Icons.save_outlined), tooltip: 'Save changes', onPressed: _saveEdits),
          IconButton(icon: const Icon(Icons.delete_outline), onPressed: _loading ? null : _delete),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : scan == null
              ? const Center(child: Text('This scan could not be found.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (scan.pages.isNotEmpty)
                      SizedBox(
                        height: 160,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: scan.pages.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, i) {
                            final path = scan.pages[i].imagePath;
                            final file = File(path);
                            return GestureDetector(
                              onTap: () => _openAdjust(path),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: file.existsSync()
                                    ? Image.file(file, width: 120, fit: BoxFit.cover)
                                    : Container(width: 120, color: Colors.grey.shade300),
                              ),
                            );
                          },
                        ),
                      ),
                    if (scan.pages.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text('Tap a page to adjust it', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      ),
                    const SizedBox(height: 16),
                    TagEditor(
                      initialTags: scan.tags,
                      onChanged: (tags) => _repo.updateTags(scan.id, tags),
                    ),
                    const SizedBox(height: 16),
                    if (scan.mode == ScanMode.card) ..._cardFieldsEditor(),
                    if (scan.mode != ScanMode.card) ...[
                      const Text('Recognized text', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _textController,
                        maxLines: null,
                        minLines: 4,
                        decoration: const InputDecoration(border: OutlineInputBorder()),
                        onChanged: (_) => setState(() => _dirty = true),
                      ),
                    ],
                  ],
                ),
      bottomNavigationBar: scan == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (_dirty)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: OutlinedButton(onPressed: _saveEdits, child: const Text('Save')),
                        ),
                      ),
                    Expanded(
                      child: FilledButton(
                        onPressed: _exporting ? null : _exportAgain,
                        child: _exporting ? const CircularProgressIndicator() : const Text('Export again'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _cardFieldsEditor() {
    return [
      _editableRow('Name', _nameController!),
      _editableRow('Company', _companyController!),
      _editableRow('Phone', _phoneController!),
      _editableRow('Email', _emailController!),
    ];
  }

  Widget _editableRow(String label, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        onChanged: (_) => setState(() => _dirty = true),
      ),
    );
  }
}
