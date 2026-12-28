import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../models/scan_set.dart';
import '../services/export_service.dart';
import '../services/native.dart';
import 'common.dart';

Future<void> showExportSheet(BuildContext context, ScanSet scan) async {
  final message = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ExportSheet(scan),
  );
  if (message != null && message.isNotEmpty && context.mounted) showMessage(context, message);
}

String mimeTypeOf(String path) => switch (p.extension(path)) {
      '.pdf' => 'application/pdf',
      '.jpg' => 'image/jpeg',
      _ => 'application/rtf',
    };

class _ExportSheet extends StatefulWidget {
  final ScanSet scan;
  const _ExportSheet(this.scan);

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  final _formats = {ExportFormat.pdf};
  final _folder = ExportFolder();
  String? _folderName;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _folder.displayName().then((name) {
      if (mounted) setState(() => _folderName = name);
    }, onError: (_) {});
  }

  Future<void> _run(Future<String?> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await work();
      if (message != null && mounted) Navigator.pop(context, message);
    } catch (e) {
      _error = describeError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _share() async {
    final files = await ExportService().export(widget.scan, _formats);
    final result = await Share.shareXFiles([for (final f in files) XFile(f.path, mimeType: mimeTypeOf(f.path))]);
    return result.status == ShareResultStatus.dismissed ? null : '';
  }

  Future<String?> _saveToFolder() async {
    final folder = _folderName ?? await _folder.choose();
    if (folder == null) return null;
    final files = await ExportService().export(widget.scan, _formats);
    for (final file in files) {
      await _folder.write(sourcePath: file.path, fileName: p.basename(file.path), mimeType: mimeTypeOf(file.path));
    }
    return files.length == 1 ? 'Saved to "$folder"' : '${files.length} files saved to "$folder"';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasText = exportText(widget.scan).trim().isNotEmpty;
    final ready = !_busy && _formats.isNotEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Export', style: theme.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final format in ExportFormat.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(format.label),
              subtitle: Text(format == ExportFormat.word && !hasText ? 'This scan has no text yet' : format.description),
              value: _formats.contains(format),
              onChanged: _busy || (format == ExportFormat.word && !hasText)
                  ? null
                  : (on) => setState(() => on! ? _formats.add(format) : _formats.remove(format)),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 16),
          if (_busy) const LinearProgressIndicator() else const SizedBox(height: 4),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: ready ? () => _run(_share) : null,
            icon: const Icon(Icons.ios_share),
            label: const Text('Share'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: ready ? () => _run(_saveToFolder) : null,
            icon: const Icon(Icons.folder_outlined),
            label: Text(
              _folderName == null ? 'Save to a folder…' : 'Save to "$_folderName"',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
      ),
    );
  }
}
