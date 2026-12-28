import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import '../widgets/common.dart';
import '../widgets/export_sheet.dart';
import '../widgets/rename_dialog.dart';
import 'new_scan.dart';
import 'scan_detail_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _repo = ScanRepository();
  final _search = TextEditingController();
  List<ScanSet>? _scans;
  String? _tag;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await _repo.maintenance();
    } catch (_) {
      // Housekeeping must never stop the library from opening.
    }
    await _load();
  }

  Future<void> _load() async {
    final scans = await _repo.listScanSets();
    if (!mounted) return;
    setState(() {
      _scans = scans;
      if (!scans.any((s) => s.tags.contains(_tag))) _tag = null;
    });
  }

  List<ScanSet> _visible(LibrarySort sort) {
    final words = _search.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final result = _scans!.where((s) {
      if (_tag != null && !s.tags.contains(_tag)) return false;
      final haystack = [s.name, s.recognizedText, ...s.tags, ...?s.cardFields?.toMap().values].join(' ').toLowerCase();
      return words.every(haystack.contains);
    }).toList();
    switch (sort) {
      case LibrarySort.newest:
        result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case LibrarySort.oldest:
        result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case LibrarySort.name:
        result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return result;
  }

  Future<void> _newScan() async {
    await startNewScan(context);
    await _load();
  }

  Future<void> _open(ScanSet scan) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ScanDetailScreen(scanSetId: scan.id)));
    await _load();
  }

  Future<void> _showActions(ScanSet scan) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (id, icon, label) in const [
            ('rename', Icons.edit_outlined, 'Rename'),
            ('export', Icons.ios_share, 'Export'),
            ('delete', Icons.delete_outline, 'Delete'),
          ])
            ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(context, id)),
        ]),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'rename':
        final name = await askForName(context, scan.name);
        if (name != null) await _repo.rename(scan.id, name);
      case 'export':
        await showExportSheet(context, scan);
      case 'delete':
        if (await confirmDeleteScan(context, scan)) await _repo.deleteScanSet(scan.id);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scans = _scans;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClearScan'),
        actions: [
          if (scans != null && scans.isNotEmpty) _viewMenu(state),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
              await _load();
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: scans == null
          ? const Center(child: CircularProgressIndicator())
          : scans.isEmpty
              ? const _Empty(
                  icon: Icons.document_scanner_outlined,
                  title: 'No scans yet',
                  text: 'Scan a document, a business card or a photo. Everything stays on this phone.',
                )
              : _library(scans, state),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newScan,
        icon: const Icon(Icons.add),
        label: const Text('Scan'),
      ),
    );
  }

  Widget _viewMenu(AppState state) => PopupMenuButton<Object>(
        tooltip: 'View options',
        icon: Icon(state.view.icon),
        onSelected: (choice) => switch (choice) {
          final LibraryView view => state.setView(view),
          final LibrarySort sort => state.setSort(sort),
          _ => state.setGroupByTag(!state.groupByTag),
        },
        itemBuilder: (_) => [
          for (final view in LibraryView.values)
            CheckedPopupMenuItem(value: view, checked: state.view == view, child: Text(view.label)),
          const PopupMenuDivider(),
          for (final sort in LibrarySort.values)
            CheckedPopupMenuItem(value: sort, checked: state.sort == sort, child: Text(sort.label)),
          const PopupMenuDivider(),
          CheckedPopupMenuItem(value: 'group', checked: state.groupByTag, child: const Text('Group by tag')),
        ],
      );

  Widget _library(List<ScanSet> all, AppState state) {
    final visible = _visible(state.sort);
    final tags = {for (final s in all) ...s.tags}.toList()..sort();
    final groups = <(String?, List<ScanSet>)>[
      if (!state.groupByTag)
        (null, visible)
      else ...[
        for (final tag in tags)
          if (visible.any((s) => s.tags.contains(tag)))
            (tag, visible.where((s) => s.tags.contains(tag)).toList()),
        if (visible.any((s) => s.tags.isEmpty)) ('Untagged', visible.where((s) => s.tags.isEmpty).toList()),
      ],
    ];
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search names, tags and text',
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ),
      if (tags.isNotEmpty)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final tag in [null, ...tags])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(tag ?? 'All'),
                      showCheckmark: false,
                      selected: _tag == tag,
                      onSelected: (_) => setState(() => _tag = tag),
                    ),
                  ),
              ],
            ),
          ),
        ),
      if (visible.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: _Empty(icon: Icons.search_off, title: 'Nothing found', text: 'Try a different word or tag.'),
        ),
      for (final (title, scans) in groups) ...[
        if (title != null)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(child: SectionTitle('$title (${scans.length})')),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          sliver: _group(scans, state.view),
        ),
      ],
      SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
    ]);
  }

  Widget _group(List<ScanSet> scans, LibraryView view) {
    if (view == LibraryView.grid) {
      return SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 236,
        ),
        itemCount: scans.length,
        itemBuilder: (_, i) => _gridTile(scans[i]),
      );
    }
    return SliverList.separated(
      itemCount: scans.length,
      separatorBuilder: (_, __) => SizedBox(height: view == LibraryView.list ? 10 : 0),
      itemBuilder: (_, i) => view == LibraryView.list ? _listTile(scans[i]) : _detailsTile(scans[i]),
    );
  }

  String _pageCount(ScanSet s) => s.pages.length == 1 ? '1 page' : '${s.pages.length} pages';

  Widget _tile(ScanSet scan, Widget child) => Card(
        child: InkWell(onTap: () => _open(scan), onLongPress: () => _showActions(scan), child: child),
      );

  Widget _listTile(ScanSet scan) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return _tile(
      scan,
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(width: 56, height: 72, child: PageImage(scan.pages.firstOrNull?.imagePath, cacheWidth: 200)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(scan.name,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleSmall!.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('${_pageCount(scan)} · ${DateFormat.yMMMd().format(scan.createdAt)}',
                  style: text.bodySmall!.copyWith(color: muted)),
              if (scan.tags.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(scan.tags.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall!.copyWith(color: Theme.of(context).colorScheme.primary)),
              ],
            ]),
          ),
          Icon(modeIcon(scan.mode), size: 20, color: muted, semanticLabel: scan.mode.label),
        ]),
      ),
    );
  }

  Widget _gridTile(ScanSet scan) {
    final text = Theme.of(context).textTheme;
    return _tile(
      scan,
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: PageImage(scan.pages.firstOrNull?.imagePath)),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(scan.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall!.copyWith(fontWeight: FontWeight.w600)),
            Text('${_pageCount(scan)} · ${DateFormat.MMMd().format(scan.createdAt)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }

  Widget _detailsTile(ScanSet scan) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => _open(scan),
      onLongPress: () => _showActions(scan),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(scan.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyLarge),
          const SizedBox(height: 2),
          Text(
            [
              DateFormat.yMMMd().add_jm().format(scan.createdAt),
              scan.mode.label,
              _pageCount(scan),
              if (scan.tags.isNotEmpty) scan.tags.join(', '),
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _Empty({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 96),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 56, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(title, style: theme.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}
