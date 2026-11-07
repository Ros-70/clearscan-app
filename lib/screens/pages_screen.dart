import 'dart:io';

import 'package:flutter/material.dart';

import '../models/scan_session.dart';
import '../services/ocr_service.dart';
import 'adjust_screen.dart';
import 'capture_screen.dart';
import 'recognized_text_screen.dart';

class PagesScreen extends StatefulWidget {
  final ScanSession session;
  const PagesScreen({super.key, required this.session});

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  bool _working = false;

  Future<void> _continue() async {
    setState(() => _working = true);
    final ocr = OcrService();
    final text = await ocr.recognizeTextForPages(widget.session.pageImagePaths);
    ocr.dispose();
    widget.session.recognizedText = text;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => RecognizedTextScreen(session: widget.session)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.session.pageImagePaths;
    return Scaffold(
      appBar: AppBar(title: const Text('Pages')),
      body: _working
          ? const Center(child: CircularProgressIndicator())
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: pages.length + 1,
              itemBuilder: (context, index) {
                if (index == pages.length) {
                  return InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => CaptureScreen(session: widget.session)),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Center(child: Icon(Icons.add)),
                    ),
                  );
                }
                return Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () async {
                          final path = pages[index];
                          final changed = await Navigator.of(context).push<bool>(
                            MaterialPageRoute(builder: (_) => AdjustScreen(imagePath: path)),
                          );
                          if (changed == true) {
                            PaintingBinding.instance.imageCache.evict(FileImage(File(path)));
                            if (mounted) setState(() {});
                          }
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(File(pages[index]), fit: BoxFit.cover),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 2,
                      right: 2,
                      child: InkWell(
                        onTap: () => setState(() => pages.removeAt(index)),
                        child: const CircleAvatar(
                          radius: 12,
                          backgroundColor: Colors.black54,
                          child: Icon(Icons.close, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: pages.isEmpty || _working ? null : _continue,
            child: const Text('Done — continue'),
          ),
        ),
      ),
    );
  }
}
