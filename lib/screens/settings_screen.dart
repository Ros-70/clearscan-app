import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../data/scan_repository.dart';
import '../services/native.dart';
import '../widgets/common.dart';

const appVersion = '1.1.0';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _folder = ExportFolder();
  final _scanner = DocumentScanner();
  String? _folderName;
  DateTime? _scannerWorked;
  String? _scannerError;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final worked = await _scanner.lastWorked();
    String? folder;
    try {
      folder = await _folder.displayName();
    } on PlatformException {
      // Shown as "not chosen", which is what needs fixing anyway.
    }
    if (!mounted) return;
    setState(() {
      _scannerWorked = worked;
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

  Future<void> _testScanner() async {
    setState(() {
      _testing = true;
      _scannerError = null;
    });
    try {
      // Opening it is the test; backing out counts as success.
      await _scanner.scan(pageLimit: 1);
    } on PlatformException catch (e) {
      _scannerError = describeError(e);
    }
    if (!mounted) return;
    setState(() => _testing = false);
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
    final (icon, color, status) = _scannerError != null
        ? (Icons.error_outline, colors.error, _scannerError!)
        : _scannerWorked != null
            ? (
                Icons.check_circle_outline,
                colors.primary,
                'Working. Last opened ${DateFormat.yMMMd().add_jm().format(_scannerWorked!)}'
              )
            : (Icons.help_outline, colors.onSurfaceVariant, 'Not used yet. Test it to check.');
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
        const SectionTitle('Google document scanner'),
        Card(
          child: ListTile(
            leading: Icon(icon, color: color),
            title: Text(status),
            subtitle: const Text('Tests by opening it. Just go back when it appears.'),
            trailing: TextButton(onPressed: _testing ? null : _testScanner, child: const Text('Test')),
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
            Icons.info_outline,
            'One exception, outside the app',
            'Document and Business card scans use a scanner that belongs to Google Play services, which can go online. '
                'Google says your pages are processed on the phone and never sent to it, but usage statistics are. '
                'It also downloads and updates the scanner. Plain photo doesn\'t use it at all.'
          ),
        ]),
        const SectionTitle('Guide'),
        const _InfoCard([
          (Icons.touch_app_outlined, 'Edit a page', 'Open a scan and tap a page to zoom, adjust, reorder or delete it.'),
          (
            Icons.draw_outlined,
            'Handwriting',
            'Text is first read as print. For handwriting, open the scan and choose Read again as Handwriting. '
                'It expects English, and works best with dark ink on plain paper.'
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
