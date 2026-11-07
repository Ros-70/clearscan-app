import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../data/scan_repository.dart';
import '../services/folder_storage_channel.dart';
import '../services/scanner_channel.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

enum _ScannerTestState { idle, testing, success, failure }

class _SettingsScreenState extends State<SettingsScreen> {
  final _folderChannel = FolderStorageChannel();
  String? _folderName;
  bool _loadingFolder = true;

  _ScannerTestState _scannerTestState = _ScannerTestState.idle;
  String? _scannerTestDetail;
  DateTime? _scannerTestedAt;

  @override
  void initState() {
    super.initState();
    _loadFolder();
  }

  Future<void> _loadFolder() async {
    final name = await _folderChannel.getSavedFolderDisplayName();
    if (!mounted) return;
    setState(() {
      _folderName = name;
      _loadingFolder = false;
    });
  }

  Future<void> _chooseFolder() async {
    final name = await _folderChannel.pickAndSaveFolder();
    if (!mounted) return;
    if (name != null) {
      setState(() => _folderName = name);
    }
  }

  Future<void> _clearFolder() async {
    await _folderChannel.clearSavedFolder();
    if (!mounted) return;
    setState(() => _folderName = null);
  }

  Future<void> _testScanner() async {
    setState(() {
      _scannerTestState = _ScannerTestState.testing;
      _scannerTestDetail = null;
    });
    try {
      // pageLimit 1 keeps the real scanner UI brief; the test only needs to
      // confirm it launches and returns, not that a page gets captured —
      // cancelling it counts as a pass.
      await DocumentScannerChannel().scan(pageLimit: 1);
      if (!mounted) return;
      setState(() {
        _scannerTestState = _ScannerTestState.success;
        _scannerTestedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scannerTestState = _ScannerTestState.failure;
        _scannerTestDetail = e.toString();
        _scannerTestedAt = DateTime.now();
      });
    }
  }

  Future<void> _eraseAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Erase all scans?'),
        content: const Text(
          'This permanently deletes every saved scan and its pages from this device. This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Erase all')),
        ],
      ),
    );
    if (confirmed == true) {
      await ScanRepository().eraseAll();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All scans erased')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Appearance', style: TextStyle(fontWeight: FontWeight.bold)),
          RadioListTile<ThemeMode>(
            title: const Text('Light'),
            value: ThemeMode.light,
            groupValue: appState.themeMode,
            onChanged: (v) => appState.setThemeMode(v!),
          ),
          RadioListTile<ThemeMode>(
            title: const Text('Dark'),
            value: ThemeMode.dark,
            groupValue: appState.themeMode,
            onChanged: (v) => appState.setThemeMode(v!),
          ),
          RadioListTile<ThemeMode>(
            title: const Text('Match system'),
            value: ThemeMode.system,
            groupValue: appState.themeMode,
            onChanged: (v) => appState.setThemeMode(v!),
          ),
          const Divider(height: 32),
          const Text('Export folder', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
            'Optionally choose a folder on your phone to also save a copy of every export to, '
            'in addition to ClearScan\'s own library.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.folder_outlined),
            title: Text(_loadingFolder ? 'Loading…' : (_folderName ?? 'Not set')),
            trailing: Wrap(
              spacing: 4,
              children: [
                if (_folderName != null)
                  IconButton(icon: const Icon(Icons.close), tooltip: 'Clear', onPressed: _clearFolder),
                TextButton(
                  onPressed: _chooseFolder,
                  child: Text(_folderName == null ? 'Choose' : 'Change'),
                ),
              ],
            ),
          ),
          const Divider(height: 32),
          const Text('Document Scanner status', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _scannerStatusCard(),
          const Divider(height: 32),
          const Text('Guide', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const _GuideCard(),
          const Divider(height: 32),
          const Text('Data', style: TextStyle(fontWeight: FontWeight.bold)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Erase all scans'),
            subtitle: const Text('Deletes every saved scan and its pages from this device.'),
            trailing: const Icon(Icons.delete_forever_outlined),
            onTap: () => _eraseAll(context),
          ),
        ],
      ),
    );
  }

  Widget _scannerStatusCard() {
    final (icon, color, label) = switch (_scannerTestState) {
      _ScannerTestState.idle => (Icons.help_outline, Colors.grey, 'Not tested yet'),
      _ScannerTestState.testing => (Icons.hourglass_top, Colors.grey, 'Testing…'),
      _ScannerTestState.success => (Icons.check_circle, Colors.green, 'Scanner is wired up and reachable'),
      _ScannerTestState.failure => (Icons.error_outline, Colors.red, 'Scanner failed to launch'),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(label)),
              ],
            ),
            if (_scannerTestedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Last checked ${DateFormat.yMMMd().add_jm().format(_scannerTestedAt!)}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            if (_scannerTestDetail != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_scannerTestDetail!, style: const TextStyle(fontSize: 11, color: Colors.red)),
              ),
            const SizedBox(height: 12),
            const Text(
              'This briefly launches the real Google scanner — cancel it once it opens, '
              'that\'s enough to confirm the integration works.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _scannerTestState == _ScannerTestState.testing ? null : _testScanner,
              child: const Text('Test Document Scanner'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text(
              'Document scan and Business card modes use Google\'s own on-device '
              'document-scanning engine for edge detection and cropping. The first '
              'time you use either mode, your device needs an internet connection '
              'so Google Play Services can download that scanning engine — this '
              'happens once. After that first successful scan, scanning and text '
              'recognition both work with no internet connection at all, including '
              'in airplane mode.',
            ),
            SizedBox(height: 12),
            Text(
              'Text recognition is built into the app itself and never needs a '
              'download — it works offline from the very first scan.',
            ),
            SizedBox(height: 12),
            Text(
              'ClearScan sends no other network traffic: no accounts, no analytics, '
              'no ads. If you want to be certain no further network use ever '
              'happens, you can restrict the app\'s data access entirely from '
              'Settings → Apps → ClearScan → Mobile data & Wi-Fi.',
            ),
            SizedBox(height: 12),
            Text(
              'All scans are stored only on this device. There is no account and '
              'nothing is uploaded anywhere.',
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
