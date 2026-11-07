import 'package:flutter/material.dart';

import '../models/scan_mode.dart';
import '../models/scan_session.dart';
import 'capture_screen.dart';
import 'contact_details_screen.dart';
import 'recognized_text_screen.dart';
import '../services/ocr_service.dart';
import '../services/scanner_channel.dart';
import '../services/card_extractor.dart';

class ModePickerScreen extends StatefulWidget {
  const ModePickerScreen({super.key});

  @override
  State<ModePickerScreen> createState() => _ModePickerScreenState();
}

class _ModePickerScreenState extends State<ModePickerScreen> {
  bool _scanning = false;

  Future<void> _startMode(ScanMode mode) async {
    if (mode == ScanMode.photo) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => CaptureScreen(session: ScanSession(mode: mode))),
      );
      return;
    }

    // Document / Business card: launch Google's Document Scanner UI directly.
    setState(() => _scanning = true);
    try {
      final result = await DocumentScannerChannel().scan();
      if (!mounted) return;
      setState(() => _scanning = false);
      if (result.cancelled || result.pageImagePaths.isEmpty) return;

      final session = ScanSession(mode: mode, pageImagePaths: result.pageImagePaths, pdfPath: result.pdfPath);

      final ocr = OcrService();
      final text = await ocr.recognizeTextForPages(result.pageImagePaths);
      ocr.dispose();
      session.recognizedText = text;

      if (!mounted) return;
      if (mode == ScanMode.card) {
        final fields = extractCardFields(text);
        session.cardFields
          ..['name'] = fields.name
          ..['company'] = fields.company
          ..['phone'] = fields.phone
          ..['email'] = fields.email;
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ContactDetailsScreen(session: session)),
        );
      } else {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => RecognizedTextScreen(session: session)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Scanner error: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New scan')),
      body: _scanning
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _modeCard(
                  icon: Icons.description_outlined,
                  title: 'Document scan',
                  subtitle:
                      'Auto-detects the page edges and straightens it — for letters, forms, notes, printed pages.',
                  onTap: () => _startMode(ScanMode.document),
                ),
                _modeCard(
                  icon: Icons.badge_outlined,
                  title: 'Business card',
                  subtitle:
                      'Captures a card and lets you pull the name, phone, email and company into editable fields.',
                  onTap: () => _startMode(ScanMode.card),
                ),
                _modeCard(
                  icon: Icons.image_outlined,
                  title: 'Plain photo',
                  subtitle: 'A simple capture with light cleanup — no auto-cropping. For receipts, whiteboards, anything else.',
                  onTap: () => _startMode(ScanMode.photo),
                ),
              ],
            ),
    );
  }

  Widget _modeCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: Icon(icon, size: 32),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(subtitle, style: const TextStyle(color: Colors.grey)),
        ),
        onTap: onTap,
      ),
    );
  }
}
