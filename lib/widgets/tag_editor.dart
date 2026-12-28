import 'package:flutter/material.dart';

import '../data/scan_repository.dart';
import '../services/tags.dart';

/// Tags as removable chips plus an "Add tag" chip that opens a small dialog
/// with suggestions from the rest of the library.
class TagEditor extends StatelessWidget {
  final List<String> tags;
  final ValueChanged<List<String>> onChanged;
  const TagEditor({super.key, required this.tags, required this.onChanged});

  Future<void> _add(BuildContext context) async {
    final known = await ScanRepository().allTags();
    if (!context.mounted) return;
    final added = await showDialog<List<String>>(
      context: context,
      builder: (_) => _AddTagDialog(suggestions: known.where((t) => !tags.contains(t)).toList()),
    );
    if (added != null && added.isNotEmpty) onChanged({...tags, ...added}.toList()..sort());
  }

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        children: [
          for (final tag in tags)
            InputChip(
              label: Text(tag),
              deleteButtonTooltipMessage: 'Remove tag',
              onDeleted: () => onChanged([...tags]..remove(tag)),
            ),
          ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Add tag'), onPressed: () => _add(context)),
        ],
      );
}

class _AddTagDialog extends StatefulWidget {
  final List<String> suggestions;
  const _AddTagDialog({required this.suggestions});

  @override
  State<_AddTagDialog> createState() => _AddTagDialogState();
}

class _AddTagDialogState extends State<_AddTagDialog> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, parseTags(_input.text));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add tags'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _input,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'receipts, taxes', helperText: 'Separate several with commas'),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
            ),
            if (widget.suggestions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(spacing: 8, children: [
                for (final tag in widget.suggestions)
                  ActionChip(label: Text(tag), onPressed: () => Navigator.pop(context, [tag])),
              ]),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: _submit, child: const Text('Add')),
        ],
      );
}
