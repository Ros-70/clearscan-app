import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import 'mode_picker_screen.dart';
import 'scan_detail_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _repo = ScanRepository();
  List<ScanSet> _scans = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final scans = await _repo.listScanSets();
    if (!mounted) return;
    setState(() {
      _scans = scans;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClearScan'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
              _load();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _scans.isEmpty
              ? _emptyState()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _scans.length,
                    itemBuilder: (context, index) => _scanTile(_scans[index]),
                  ),
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ModePickerScreen()),
          );
          _load();
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.document_scanner_outlined, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            const Text(
              'No scans yet',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Tap the + button to scan a document, a business card, or a photo.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scanTile(ScanSet scan) {
    final thumbPath = scan.pages.isNotEmpty ? scan.pages.first.imagePath : null;
    final thumbFile = thumbPath != null ? File(thumbPath) : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.all(8),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: 56,
            height: 56,
            child: thumbFile != null && thumbFile.existsSync()
                ? Image.file(thumbFile, fit: BoxFit.cover)
                : Container(color: Colors.grey.shade300, child: const Icon(Icons.image_not_supported)),
          ),
        ),
        title: Text(scan.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${scan.pages.length} page${scan.pages.length == 1 ? '' : 's'} · '
          '${DateFormat.yMMMd().add_jm().format(scan.createdAt)}',
        ),
        trailing: Chip(
          label: Text(scan.mode.label, style: const TextStyle(fontSize: 11)),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ScanDetailScreen(scanSetId: scan.id)),
          );
          _load();
        },
      ),
    );
  }
}
