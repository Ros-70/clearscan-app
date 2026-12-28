import 'dart:async';

import 'package:flutter/material.dart';

import '../data/scan_repository.dart';
import '../models/scan_set.dart';
import '../widgets/common.dart';

/// Corrects recognized text with the page picture in view. Saves as you type.
class TextEditorScreen extends StatefulWidget {
  final ScanSet scan;
  const TextEditorScreen({super.key, required this.scan});

  @override
  State<TextEditorScreen> createState() => _TextEditorScreenState();
}

class _TextEditorScreenState extends State<TextEditorScreen> {
  late final _text = TextEditingController(text: widget.scan.recognizedText);
  late String _saved = widget.scan.recognizedText;
  Timer? _timer;
  bool _showPage = true;

  @override
  void dispose() {
    _timer?.cancel();
    _save();
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_text.text == _saved) return;
    _saved = _text.text;
    await ScanRepository().updateRecognizedText(widget.scan.id, _saved);
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.scan.pages;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        await _save();
        if (context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit text'),
          actions: [
            if (pages.isNotEmpty)
              IconButton(
                tooltip: _showPage ? 'Hide page' : 'Show page',
                icon: Icon(_showPage ? Icons.image_outlined : Icons.image_not_supported_outlined),
                onPressed: () => setState(() => _showPage = !_showPage),
              ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(children: [
              if (_showPage && pages.isNotEmpty) ...[
                Expanded(
                  flex: 2,
                  child: Card(
                    child: PageView(children: [
                      for (final page in pages)
                        InteractiveViewer(
                          maxScale: 6,
                          child: Center(child: PageImage(page.imagePath, fit: BoxFit.contain, cacheWidth: 1600)),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _text,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(height: 1.5),
                  decoration: const InputDecoration(hintText: 'Type or correct the text here'),
                  onChanged: (_) {
                    _timer?.cancel();
                    _timer = Timer(const Duration(milliseconds: 600), _save);
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
