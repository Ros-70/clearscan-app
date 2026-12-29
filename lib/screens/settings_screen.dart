import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../data/scan_repository.dart';
import '../services/native.dart';
import '../widgets/common.dart';

const appVersion = '1.2.0';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _folder = ExportFolder();
  String? _folderName;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? folder;
    try {
      folder = await _folder.displayName();
    } on PlatformException {
      // Shown as "not chosen", which is what needs fixing anyway.
    }
    if (!mounted) return;
    setState(() {
      _folderName = folder;
    });
  }

  Future<void> _chooseFolder() async {
    try {
      await _folder.choose();
    } on PlatformException catch (e) {
      if (mounted) showMessage(context, describeError(e));
    }
    await _load();
  }

  Future<void> _eraseAll() async {
    final ok = await confirm(
      context,
      title: 'Erase all scans?',
      message: 'Every scan in ClearScan will be permanently deleted. Files you exported to other folders are kept.',
      action: 'Erase all',
    );
    if (!ok) return;
    await ScanRepository().eraseAll();
    if (mounted) showMessage(context, 'All scans erased');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: pagePadding(context), children: [
        const SectionTitle('Appearance'),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('Automatic')),
            ButtonSegment(value: ThemeMode.light, label: Text('Light')),
            ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
          ],
          selected: {state.themeMode},
          onSelectionChanged: (s) => state.setThemeMode(s.single),
        ),
        const SectionTitle('Export folder'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: Text(_folderName ?? 'Not chosen'),
            subtitle: const Text('Where "Save to folder" puts your files'),
            trailing: _folderName == null
                ? null
                : IconButton(
                    tooltip: 'Forget this folder',
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      await _folder.clear();
                      await _load();
                    },
                  ),
            onTap: _chooseFolder,
          ),
        ),
        const SectionTitle('Scanning'),
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.auto_fix_high_outlined),
            title: const Text('Clean up scanned pages'),
            subtitle: const Text('Whitens the paper and removes shadows. You can undo it on any page.'),
            value: state.cleanPages,
            onChanged: state.setCleanPages,
          ),
        ),
        const SectionTitle('Privacy'),
        const _InfoCard([
          (
            Icons.wifi_off,
            'ClearScan can\'t go online',
            'It has no internet permission, so Android blocks any connection it tries to make. '
                'Scans are also kept out of Google\'s cloud backup.'
          ),
          (
            Icons.phonelink_lock_outlined,
            'Everything happens inside the app',
            'Finding page edges, reading text and reading handwriting all run on this phone, in ClearScan itself. '
                'Nothing needs downloading, and it all works in airplane mode.'
          ),
          (
            Icons.ios_share,
            'You decide what leaves',
            'A scan only leaves when you share it or save it to a folder. If that folder syncs to a cloud service, the copy there will too.'
          ),
        ]),
        const SectionTitle('Guide'),
        const _InfoCard([
          (
            Icons.document_scanner_outlined,
            'Scanning pages',
            'Hold the phone over a page. It is outlined and photographed by itself once still. Turn to the next page and carry on. '
                'Prefer to tap? Switch Auto off.'
          ),
          (Icons.touch_app_outlined, 'Edit a page', 'Open a scan and tap a page to zoom, crop, adjust, reorder or delete it.'),
          (
            Icons.draw_outlined,
            'Handwriting',
            'Text is first read as print. For handwriting, open the scan and choose Read again as Handwriting. '
                'It expects English. Expect to correct some words: tap the pencil beside the text.'
          ),
          (Icons.label_outline, 'Tags', 'Add tags to a scan, then filter or group by them in the library.'),
          (Icons.more_horiz, 'Quick actions', 'Press and hold a scan in the library to rename, export or delete it.'),
        ]),
        const SectionTitle('Data'),
        Card(
          child: ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: colors.error),
            title: Text('Erase all scans', style: TextStyle(color: colors.error)),
            onTap: _eraseAll,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'ClearScan', applicationVersion: appVersion),
            child: const Text('ClearScan $appVersion · Licences'),
          ),
        ),
      ]),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final List<(IconData, String, String)> items;
  const _InfoCard(this.items);

  @override
  Widget build(BuildContext context) => Card(
        child: Column(children: [
          for (final (icon, title, text) in items)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(text),
            ),
        ]),
      );
}
