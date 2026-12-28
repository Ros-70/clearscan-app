import 'package:flutter/material.dart';

import '../models/scan_set.dart';
import 'common.dart';

Future<String?> askForName(BuildContext context, String current) =>
    showDialog<String>(context: context, builder: (_) => _RenameDialog(current));

Future<bool> confirmDeleteScan(BuildContext context, ScanSet scan) => confirm(
      context,
      title: 'Delete this scan?',
      message: '"${scan.name}" and its pages will be removed from this phone. This can\'t be undone.',
      action: 'Delete',
    );

class _RenameDialog extends StatefulWidget {
  final String current;
  const _RenameDialog(this.current);

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _input = TextEditingController(text: widget.current)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.current.length);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _input.text.trim();
    Navigator.pop(context, name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: _input,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: _submit, child: const Text('Rename')),
        ],
      );
}
