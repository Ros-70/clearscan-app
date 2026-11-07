import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../services/image_filters.dart';

/// Lets the user pick a filter preset and tweak brightness/contrast for one
/// page, with a live (downscaled, for speed) preview, then writes the
/// result back over the original file at full resolution on Save.
class AdjustScreen extends StatefulWidget {
  final String imagePath;
  const AdjustScreen({super.key, required this.imagePath});

  @override
  State<AdjustScreen> createState() => _AdjustScreenState();
}

class _AdjustScreenState extends State<AdjustScreen> {
  ScanFilter _filter = ScanFilter.original;
  double _brightness = 0;
  double _contrast = 0;
  Uint8List? _previewSourceBytes;
  Uint8List? _previewBytes;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadPreviewSource();
  }

  Future<void> _loadPreviewSource() async {
    final bytes = await File(widget.imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return;
    final small = img.copyResize(decoded, width: decoded.width > 700 ? 700 : decoded.width);
    final smallBytes = Uint8List.fromList(img.encodeJpg(small, quality: 90));
    if (!mounted) return;
    setState(() {
      _previewSourceBytes = smallBytes;
      _previewBytes = smallBytes;
    });
  }

  void _updatePreview() {
    final source = _previewSourceBytes;
    if (source == null) return;
    setState(() {
      _previewBytes = ImageFilters.apply(
        source,
        _filter,
        adjustments: ScanAdjustments(brightness: _brightness, contrast: _contrast),
      );
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await ImageFilters.applyAndSave(
      File(widget.imagePath),
      _filter,
      widget.imagePath,
      adjustments: ScanAdjustments(brightness: _brightness, contrast: _contrast),
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adjust'),
        actions: [
          TextButton(
            onPressed: _saving || _previewBytes == null ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Save'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: _previewBytes == null
                  ? const CircularProgressIndicator()
                  : Image.memory(_previewBytes!, fit: BoxFit.contain),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 90,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: ScanFilter.values.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, i) {
                        final f = ScanFilter.values[i];
                        final selected = f == _filter;
                        return GestureDetector(
                          onTap: () {
                            setState(() => _filter = f);
                            _updatePreview();
                          },
                          child: Column(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: selected ? Theme.of(context).colorScheme.primary : Colors.grey.shade400,
                                    width: selected ? 2 : 1,
                                  ),
                                  color: Colors.grey.shade200,
                                ),
                                child: const Icon(Icons.image_outlined),
                              ),
                              const SizedBox(height: 4),
                              Text(f.label, style: const TextStyle(fontSize: 11)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Row(
                    children: [
                      const SizedBox(width: 90, child: Text('Brightness')),
                      Expanded(
                        child: Slider(
                          value: _brightness,
                          min: -100,
                          max: 100,
                          onChanged: (v) => setState(() => _brightness = v),
                          onChangeEnd: (_) => _updatePreview(),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const SizedBox(width: 90, child: Text('Contrast')),
                      Expanded(
                        child: Slider(
                          value: _contrast,
                          min: -100,
                          max: 100,
                          onChanged: (v) => setState(() => _contrast = v),
                          onChangeEnd: (_) => _updatePreview(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
