import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../data/scan_repository.dart';
import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import '../services/card_extractor.dart';
import '../services/export_service.dart';
import '../services/native.dart';
import '../services/ocr_service.dart';
import '../services/page_tidier.dart';
import '../widgets/common.dart';
import '../widgets/export_sheet.dart';
import '../widgets/rename_dialog.dart';
import '../widgets/tag_editor.dart';
import 'new_scan.dart';
import 'page_viewer_screen.dart';
import 'text_editor_screen.dart';

/// One scan: its pages, tags and text, all editable in place and saved as you
/// go. New scans land here too, with recognition already running.
class ScanDetailScreen extends StatefulWidget {
  final String scanSetId;
  final bool recognizeOnOpen;
  const ScanDetailScreen({super.key, required this.scanSetId, this.recognizeOnOpen = false});

  @override
  State<ScanDetailScreen> createState() => _ScanDetailScreenState();
}

class _ScanDetailScreenState extends State<ScanDetailScreen> {
  final _repo = ScanRepository();
  final _name = TextEditingController();
  final _company = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();

  ScanSet? _scan;
  bool _loading = true;

  /// 0..1 while text is being recognized, otherwise null.
  double? _progress;

  /// Pages are being turned and cleaned, so they can't be edited just now.
  bool _tidying = false;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.recognizeOnOpen && _scan != null) _recognize(OcrEngine.printed, fresh: true);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _company, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final scan = await _repo.getScanSet(widget.scanSetId);
    if (!mounted) return;
    setState(() {
      _scan = scan;
      _loading = false;
      final card = scan?.cardFields;
      if (card != null) {
        for (final (controller, value) in [
          (_name, card.name),
          (_company, card.company),
          (_phone, card.phone),
          (_email, card.email),
        ]) {
          if (controller.text != value) controller.text = value;
        }
      }
    });
  }

  /// Reads [pages] (all of them by default). The result is saved even if the
  /// user has left this screen, unless the text was edited in the meantime.
  Future<void> _recognize(OcrEngine engine, {List<String>? pages, bool fresh = false}) async {
    final before = _scan!;
    setState(() => _progress = 0);
    try {
      if (fresh && before.mode != ScanMode.photo) {
        await _tidy(before.mode, pages ?? [for (final p in before.pages) p.imagePath]);
      }
      final text = await OcrService().recognize(
        pages ?? [for (final p in before.pages) p.imagePath],
        engine,
        onProgress: (f) {
          if (mounted) setState(() => _progress = f);
        },
      );
      final now = await _repo.getScanSet(before.id);
      if (now == null || exportText(now) != exportText(before)) return;
      if (before.mode == ScanMode.card) {
        await _repo.updateCardFields(before.id, extractCardFields(text));
      } else {
        final joined = pages == null ? text : [before.recognizedText, text].where((t) => t.isNotEmpty).join('\n\n');
        await _repo.updateRecognizedText(before.id, joined);
      }
      if (mounted && text.isEmpty) showMessage(context, 'No text was found.');
    } catch (e) {
      if (mounted) showMessage(context, 'Text recognition failed. ${describeError(e)}');
    } finally {
      if (mounted) {
        setState(() => _progress = null);
        await _load();
      }
    }
  }

  Future<void> _tidy(ScanMode mode, List<String> pages) async {
    // Cards are often coloured on purpose; only paper is whitened.
    final tidier = PageTidier(clean: mode == ScanMode.document && context.read<AppState>().cleanPages);
    setState(() => _tidying = true);
    try {
      for (final page in pages) {
        await tidier.tidy(page);
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
        if (mounted) setState(() {});
      }
    } finally {
      _tidying = false;
    }
  }

  Future<void> _readAgain(OcrEngine engine) async {
    if (exportText(_scan!).trim().isNotEmpty) {
      final ok = await confirm(
        context,
        title: 'Read the pages again?',
        message: 'This replaces the current text, including anything you typed.',
        action: 'Replace',
      );
      if (!ok || !mounted) return;
    }
    await _recognize(engine);
  }

  Future<void> _addPages() async {
    final scan = _scan!;
    final sources = await capturePages(context, scan.mode);
    if (sources.isEmpty || !mounted) return;
    final added = await withProgress(context, 'Saving…', () => _repo.addPages(scan.id, sources));
    if (added == null || !mounted) return;
    await _load();
    if (mounted && scan.mode != ScanMode.card) await _recognize(OcrEngine.printed, pages: added, fresh: true);
  }

  Future<void> _openPage(int index) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => PageViewerScreen(scanSetId: _scan!.id, initialPage: index)),
    );
    await _load();
  }

  Future<void> _rename() async {
    final name = await askForName(context, _scan!.name);
    if (name == null) return;
    await _repo.rename(_scan!.id, name);
    await _load();
  }

  Future<void> _delete() async {
    if (!await confirmDeleteScan(context, _scan!)) return;
    await _repo.deleteScanSet(_scan!.id);
    if (mounted) Navigator.pop(context);
  }

  CardFields get _typedCard =>
      CardFields(name: _name.text, company: _company.text, phone: _phone.text, email: _email.text);

  @override
  Widget build(BuildContext context) {
    final scan = _scan;
    if (scan == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: _loading ? const CircularProgressIndicator() : const Text('This scan no longer exists.')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: _rename,
          child: Text(scan.name, overflow: TextOverflow.ellipsis),
        ),
        actions: [
          PopupMenuButton<VoidCallback>(
            tooltip: 'More',
            onSelected: (run) => run(),
            itemBuilder: (_) => [
              PopupMenuItem(value: _rename, child: const Text('Rename')),
              PopupMenuItem(value: _delete, child: const Text('Delete scan')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: pagePadding(context),
        children: [
          _pages(scan),
          const SectionTitle('Tags'),
          TagEditor(
            tags: scan.tags,
            onChanged: (tags) async {
              await _repo.updateTags(scan.id, tags);
              await _load();
            },
          ),
          if (_progress != null)
            _reading()
          else if (scan.mode == ScanMode.card)
            ..._contact()
          else
            ..._text(scan),
          if (_progress == null) _readAgainRow(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _progress != null
                ? null
                : () async {
                    // Card fields save as you type; read back what was stored.
                    await _load();
                    if (context.mounted) await showExportSheet(context, _scan!);
                  },
            icon: const Icon(Icons.ios_share),
            label: const Text('Export'),
          ),
        ),
      ),
    );
  }

  Widget _pages(ScanSet scan) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 212,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: scan.pages.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          if (i == scan.pages.length) {
            return SizedBox(
              width: 120,
              child: OutlinedButton(
                onPressed: _progress == null ? _addPages : null,
                child: const Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add_a_photo_outlined),
                  SizedBox(height: 8),
                  Text('Add page', textAlign: TextAlign.center),
                ]),
              ),
            );
          }
          return Semantics(
            button: true,
            label: 'Page ${i + 1}',
            child: Material(
              color: colors.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.outlineVariant),
              ),
              child: InkWell(
                onTap: _tidying ? null : () => _openPage(i),
                child: SizedBox(
                  width: 150,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: PageImage(scan.pages[i].imagePath)),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('Page ${i + 1}',
                          textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _reading() => Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_tidying ? 'Tidying the pages…' : 'Reading the text on this phone…'),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _progress == 0 ? null : _progress, borderRadius: BorderRadius.circular(4)),
        ]),
      );

  List<Widget> _text(ScanSet scan) {
    final empty = scan.recognizedText.trim().isEmpty;
    Future<void> edit() async {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TextEditorScreen(scan: scan)));
      await _load();
    }

    return [
      SectionTitle(
        'Text',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!empty)
            IconButton(
              tooltip: 'Copy text',
              icon: const Icon(Icons.copy_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: scan.recognizedText));
                if (mounted) showMessage(context, 'Copied');
              },
            ),
          IconButton(tooltip: 'Edit text', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: edit),
        ]),
      ),
      Card(
        child: InkWell(
          onTap: edit,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              empty ? 'No text. Tap to type some.' : scan.recognizedText,
              maxLines: 12,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium!
                  .copyWith(height: 1.5, color: empty ? Theme.of(context).colorScheme.onSurfaceVariant : null),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _contact() => [
        const SectionTitle('Contact'),
        for (final (label, controller, type) in [
          ('Name', _name, TextInputType.name),
          ('Company', _company, TextInputType.text),
          ('Phone', _phone, TextInputType.phone),
          ('Email', _email, TextInputType.emailAddress),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: controller,
              keyboardType: type,
              decoration: InputDecoration(labelText: label),
              onChanged: (_) => _repo.updateCardFields(_scan!.id, _typedCard),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            try {
              await Contacts().add(_typedCard);
            } on PlatformException catch (e) {
              if (mounted) showMessage(context, describeError(e));
            }
          },
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Add to phone contacts'),
        ),
      ];

  Widget _readAgainRow() => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Read again as', style: Theme.of(context).textTheme.bodySmall),
          for (final engine in OcrEngine.values)
            ActionChip(
              avatar: Icon(engine == OcrEngine.printed ? Icons.text_fields : Icons.draw_outlined, size: 18),
              label: Text(engine.label),
              onPressed: () => _readAgain(engine),
            ),
        ]),
      );
}
