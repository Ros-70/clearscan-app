import 'package:flutter/material.dart';

import '../data/scan_repository.dart';
import '../services/tags.dart';

/// Chip-based tag editor: shows the current tags as removable chips, a text
/// field to add new ones (comma or enter to commit), and tappable
/// suggestions drawn from every tag already used elsewhere in the Library.
class TagEditor extends StatefulWidget {
  final List<String> initialTags;
  final ValueChanged<List<String>> onChanged;

  const TagEditor({super.key, required this.initialTags, required this.onChanged});

  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  late List<String> _tags;
  final _controller = TextEditingController();
  List<String> _suggestions = [];

  @override
  void initState() {
    super.initState();
    _tags = List.of(widget.initialTags);
    ScanRepository().allTags().then((tags) {
      if (mounted) setState(() => _suggestions = tags);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _commitInput() {
    final newTags = parseTagInput(_controller.text);
    if (newTags.isEmpty) return;
    setState(() {
      _tags = {..._tags, ...newTags}.toList()..sort();
      _controller.clear();
    });
    widget.onChanged(_tags);
  }

  void _removeTag(String tag) {
    setState(() => _tags.remove(tag));
    widget.onChanged(_tags);
  }

  void _addSuggestion(String tag) {
    if (_tags.contains(tag)) return;
    setState(() => _tags = {..._tags, tag}.toList()..sort());
    widget.onChanged(_tags);
  }

  @override
  Widget build(BuildContext context) {
    final remainingSuggestions = _suggestions.where((t) => !_tags.contains(t)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_tags.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _tags
                .map((t) => Chip(
                      label: Text(t),
                      onDeleted: () => _removeTag(t),
                    ))
                .toList(),
          ),
        if (_tags.isNotEmpty) const SizedBox(height: 8),
        TextField(
          controller: _controller,
          decoration: const InputDecoration(
            labelText: 'Add tags',
            hintText: 'e.g. receipts, taxes, 2024',
            border: OutlineInputBorder(),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _commitInput(),
          onChanged: (value) {
            if (value.endsWith(',')) _commitInput();
          },
        ),
        if (remainingSuggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: remainingSuggestions
                .map((t) => ActionChip(
                      label: Text(t),
                      avatar: const Icon(Icons.add, size: 16),
                      onPressed: () => _addSuggestion(t),
                    ))
                .toList(),
          ),
        ],
      ],
    );
  }
}
