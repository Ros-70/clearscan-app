import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import '../services/export_service.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final scan = await _repo.getScanSet(widget.scanSetId);
    if (!mounted) return;
    setState(() {
      _scan = scan;
      _loading = false;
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

  @override
  Widget build(BuildContext context) {
    final scan = _scan;
    return Scaffold(
      appBar: AppBar(
        title: Text(scan?.name ?? 'Scan'),
        actions: [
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
                            final file = File(scan.pages[i].imagePath);
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: file.existsSync()
                                  ? Image.file(file, width: 120, fit: BoxFit.cover)
                                  : Container(width: 120, color: Colors.grey.shade300),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (scan.mode == ScanMode.card && scan.cardFields != null) ..._cardDetails(scan.cardFields!),
                    if (scan.mode != ScanMode.card) ...[
                      const Text('Recognized text', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      SelectableText(
                        scan.recognizedText.isEmpty ? '(No text recognized)' : scan.recognizedText,
                      ),
                    ],
                  ],
                ),
      bottomNavigationBar: scan == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _exporting ? null : _exportAgain,
                  child: _exporting ? const CircularProgressIndicator() : const Text('Export again'),
                ),
              ),
            ),
    );
  }

  List<Widget> _cardDetails(CardFields fields) {
    return [
      _detailRow('Name', fields.name),
      _detailRow('Company', fields.company),
      _detailRow('Phone', fields.phone),
      _detailRow('Email', fields.email),
    ];
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(width: 90, child: Text(label, style: const TextStyle(color: Colors.grey))),
          Expanded(child: Text(value.isEmpty ? '—' : value)),
        ],
      ),
    );
  }
}
