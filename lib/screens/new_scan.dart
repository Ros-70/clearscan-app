import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../services/native.dart';
import '../widgets/common.dart';
import 'capture_screen.dart';
import 'scan_detail_screen.dart';
import 'scanner_screen.dart';

IconData modeIcon(ScanMode mode) => switch (mode) {
      ScanMode.document => Icons.description_outlined,
      ScanMode.card => Icons.badge_outlined,
      ScanMode.photo => Icons.photo_camera_outlined,
    };

/// Asks what to scan, captures it, saves it straight away, then opens it.
/// Nothing captured is ever waiting on a "save" button that could be missed.
Future<void> startNewScan(BuildContext context) async {
  final mode = await showModalBottomSheet<ScanMode>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _ModeSheet(),
  );
  if (mode == null || !context.mounted) return;
  final sources = await capturePages(context, mode);
  if (sources.isEmpty || !context.mounted) return;
  final name = '${mode.label} ${DateFormat('d MMM yyyy, HH.mm').format(DateTime.now())}';
  final scan = await withProgress(context, 'Saving…', () => ScanRepository().createScan(mode, sources, name: name));
  if (scan == null || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => ScanDetailScreen(scanSetId: scan.id, recognizeOnOpen: true)),
  );
}

/// Pages from the document scanner or the camera; empty if the user backed out.
Future<List<CapturedPage>> capturePages(BuildContext context, ScanMode mode) async {
  if (mode == ScanMode.photo) {
    final shots = await Navigator.push(
      context,
      MaterialPageRoute<List<String>>(fullscreenDialog: true, builder: (_) => const CaptureScreen()),
    );
    return [for (final shot in shots ?? const <String>[]) CapturedPage(shot)];
  }
  return await Navigator.push(
        context,
        MaterialPageRoute<List<CapturedPage>>(fullscreenDialog: true, builder: (_) => const ScannerScreen()),
      ) ??
      const [];
}

/// Runs [work] behind a small blocking progress dialog. Null if it failed, in
/// which case the user has been told why.
Future<T?> withProgress<T extends Object>(BuildContext context, String label, Future<T> Function() work) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 20),
          Expanded(child: Text(label)),
        ]),
      ),
    ),
  );
  try {
    final result = await work();
    navigator.pop();
    return result;
  } catch (e) {
    navigator.pop();
    if (context.mounted) showMessage(context, describeError(e));
    return null;
  }
}

class _ModeSheet extends StatelessWidget {
  const _ModeSheet();

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (mode, title, text) in const [
              (ScanMode.document, 'Document scan', 'Finds the page edges and straightens them. For letters, forms and notes.'),
              (ScanMode.card, 'Business card', 'Pulls out the name, company, phone and email.'),
              (ScanMode.photo, 'Plain photo', 'Full camera controls: flash, exposure, focus and zoom. No cropping.'),
            ])
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                leading: CircleAvatar(
                  radius: 24,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                  foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
                  child: Icon(modeIcon(mode)),
                ),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(text),
                onTap: () => Navigator.pop(context, mode),
              ),
            const SizedBox(height: 12),
          ]),
        ),
      );
}
