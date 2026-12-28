import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/image_filters.dart';
import '../services/page_store.dart';
import 'new_scan.dart';

/// Filters, brightness, contrast and rotation with a live preview. Always
/// starts from the untouched original, so any edit can be changed or undone.
class AdjustScreen extends StatefulWidget {
  final String imagePath;
  final List<String> allPaths;
  const AdjustScreen({super.key, required this.imagePath, this.allPaths = const []});

  @override
  State<AdjustScreen> createState() => _AdjustScreenState();
}

class _AdjustScreenState extends State<AdjustScreen> {
  final _store = PageStore();
  PageEdit _edit = const PageEdit();
  Uint8List? _source;
  Uint8List? _preview;
  bool _failed = false;
  bool _rendering = false;
  PageEdit? _rendered;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final edit = await _store.editOf(widget.imagePath);
      final source = await makePreview(await _store.originalOf(widget.imagePath).readAsBytes());
      if (!mounted) return;
      setState(() {
        _edit = edit;
        _source = source;
        _failed = source == null;
      });
      await _render();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _change(PageEdit edit) {
    setState(() => _edit = edit);
    _render();
  }

  /// One render at a time; while a slider moves, in-between values are skipped
  /// and the latest one always wins.
  Future<void> _render() async {
    if (_rendering || _source == null) return;
    _rendering = true;
    while (mounted && _rendered != _edit) {
      final edit = _edit;
      final bytes = await renderEdit(_source!, edit);
      _rendered = edit;
      if (mounted) setState(() => _preview = bytes);
    }
    _rendering = false;
  }

  Future<void> _save({bool all = false}) async {
    final done = await withProgress(context, all ? 'Applying to every page…' : 'Applying…', () async {
      for (final path in all ? widget.allPaths : [widget.imagePath]) {
        // Rotation belongs to one page; only the look is shared.
        final turns = path == widget.imagePath ? _edit.quarterTurns : (await _store.editOf(path)).quarterTurns;
        await _store.applyEdit(path, _edit.copyWith(quarterTurns: turns));
      }
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      return true;
    });
    if (done == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final ready = _source != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adjust'),
        actions: [
          IconButton(
            tooltip: 'Rotate',
            icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
            onPressed: ready ? () => _change(_edit.copyWith(quarterTurns: (_edit.quarterTurns + 1) % 4)) : null,
          ),
          TextButton(
            onPressed: ready && !_edit.isIdentity ? () => _change(const PageEdit()) : null,
            child: const Text('Reset'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: _failed
                  ? const Text('This picture could not be opened.')
                  : _preview == null
                      ? const CircularProgressIndicator()
                      : Image.memory(_preview!, gaplessPlayback: true, fit: BoxFit.contain),
            ),
          ),
        ),
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: SafeArea(
            top: false,
            child: Column(children: [
              const SizedBox(height: 8),
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final filter in ScanFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(filter.label),
                          showCheckmark: false,
                          selected: _edit.filter == filter,
                          onSelected: ready ? (_) => _change(_edit.copyWith(filter: filter)) : null,
                        ),
                      ),
                  ],
                ),
              ),
              _slider('Brightness', _edit.brightness, (v) => _change(_edit.copyWith(brightness: v)), ready),
              _slider('Contrast', _edit.contrast, (v) => _change(_edit.copyWith(contrast: v)), ready),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(children: [
                  if (widget.allPaths.length > 1) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: ready ? () => _save(all: true) : null,
                        child: const Text('Apply to all'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: FilledButton(onPressed: ready ? _save : null, child: const Text('Apply'))),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _slider(String label, double value, ValueChanged<double> onChanged, bool enabled) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          SizedBox(width: 78, child: Text(label)),
          Expanded(
            child: Slider(
              value: value,
              min: -100,
              max: 100,
              semanticFormatterCallback: (v) => '$label ${v.round()}',
              onChanged: enabled ? (v) => onChanged(v.roundToDouble()) : null,
            ),
          ),
          SizedBox(width: 36, child: Text('${value.round()}', textAlign: TextAlign.end)),
        ]),
      );
}
