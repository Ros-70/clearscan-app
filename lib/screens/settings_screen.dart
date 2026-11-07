import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../data/scan_repository.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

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
