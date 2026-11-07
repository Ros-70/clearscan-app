import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import 'mode_picker_screen.dart';
import 'scan_detail_screen.dart';
import 'settings_screen.dart';

enum _ViewMode { list, grid }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _repo = ScanRepository();
  List<ScanSet> _scans = [];
  bool _loading = true;
  _ViewMode _viewMode = _ViewMode.list;
  bool _groupByTag = false;
  String _query = '';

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

  List<ScanSet> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _scans;
    return _scans
        .where((s) => s.name.toLowerCase().contains(q) || s.tags.any((t) => t.contains(q)))
        .toList();
  }

  Map<String, List<ScanSet>> get _grouped {
    final groups = <String, List<ScanSet>>{};
    for (final scan in _filtered) {
      final tags = scan.tags.isEmpty ? const ['Untagged'] : scan.tags;
      for (final tag in tags) {
        groups.putIfAbsent(tag, () => []).add(scan);
      }
    }
    final sortedKeys = groups.keys.toList()
      ..sort((a, b) {
        if (a == 'Untagged') return 1;
        if (b == 'Untagged') return -1;
        return a.compareTo(b);
      });
    return {for (final k in sortedKeys) k: groups[k]!};
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClearScan'),
        actions: [
          IconButton(
            tooltip: _groupByTag ? 'Stop grouping by tag' : 'Group by tag',
            icon: Icon(_groupByTag ? Icons.layers : Icons.layers_outlined),
            onPressed: () => setState(() => _groupByTag = !_groupByTag),
          ),
          IconButton(
            tooltip: _viewMode == _ViewMode.list ? 'Switch to grid' : 'Switch to list',
            icon: Icon(_viewMode == _ViewMode.list ? Icons.grid_view_outlined : Icons.view_list_outlined),
            onPressed: () => setState(() => _viewMode = _viewMode == _ViewMode.list ? _ViewMode.grid : _ViewMode.list),
          ),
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
          : Column(
              children: [
                if (_scans.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search by name or tag',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                Expanded(
                  child: _scans.isEmpty
                      ? _emptyState()
                      : _filtered.isEmpty
                          ? _noResultsState()
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: _groupByTag ? _groupedList() : _flatList(),
                            ),
                ),
              ],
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

  Widget _flatList() {
    if (_viewMode == _ViewMode.grid) {
      return GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 0.78,
        ),
        itemCount: _filtered.length,
        itemBuilder: (context, index) => _scanGridTile(_filtered[index]),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _filtered.length,
      itemBuilder: (context, index) => _scanListTile(_filtered[index]),
    );
  }

  Widget _groupedList() {
    final groups = _grouped;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      children: [
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: Text(
              entry.key == 'Untagged' ? 'Untagged' : '#${entry.key}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          if (_viewMode == _ViewMode.grid)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.78,
              ),
              itemCount: entry.value.length,
              itemBuilder: (context, i) => _scanGridTile(entry.value[i]),
            )
          else
            ...entry.value.map(_scanListTile),
        ],
      ],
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

  Widget _noResultsState() {
    return Center(
      child: Text('No scans match "$_query"', style: const TextStyle(color: Colors.grey)),
    );
  }

  Future<void> _openScan(ScanSet scan) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ScanDetailScreen(scanSetId: scan.id)),
    );
    _load();
  }

  Widget _scanListTile(ScanSet scan) {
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
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${scan.pages.length} page${scan.pages.length == 1 ? '' : 's'} · '
              '${DateFormat.yMMMd().add_jm().format(scan.createdAt)}',
            ),
            if (scan.tags.isNotEmpty)
              Text(
                scan.tags.map((t) => '#$t').join('  '),
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
          ],
        ),
        isThreeLine: scan.tags.isNotEmpty,
        trailing: Chip(
          label: Text(scan.mode.label, style: const TextStyle(fontSize: 11)),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onTap: () => _openScan(scan),
      ),
    );
  }

  Widget _scanGridTile(ScanSet scan) {
    final thumbPath = scan.pages.isNotEmpty ? scan.pages.first.imagePath : null;
    final thumbFile = thumbPath != null ? File(thumbPath) : null;
    return InkWell(
      onTap: () => _openScan(scan),
      borderRadius: BorderRadius.circular(10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: thumbFile != null && thumbFile.existsSync()
                  ? Image.file(thumbFile, fit: BoxFit.cover)
                  : Container(color: Colors.grey.shade300, child: const Icon(Icons.image_not_supported)),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(scan.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                    '${scan.pages.length} pg · ${DateFormat.yMd().format(scan.createdAt)}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
