import 'package:flutter/material.dart';

import '../data/scan_repository.dart';
import '../services/native.dart';
import '../services/page_store.dart';
import '../widgets/common.dart';
import 'adjust_screen.dart';
import 'crop_screen.dart';
import 'new_scan.dart';

/// Full-screen pages: pinch to zoom, swipe between them, adjust, reorder, delete.
class PageViewerScreen extends StatefulWidget {
  final String scanSetId;
  final int initialPage;
  const PageViewerScreen({super.key, required this.scanSetId, required this.initialPage});

  @override
  State<PageViewerScreen> createState() => _PageViewerScreenState();
}

class _PageViewerScreenState extends State<PageViewerScreen> {
  final _repo = ScanRepository();
  late final _controller = PageController(initialPage: widget.initialPage);
  late int _index = widget.initialPage;
  List<String> _paths = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final scan = await _repo.getScanSet(widget.scanSetId);
    if (mounted) setState(() => _paths = [for (final p in scan?.pages ?? const []) p.imagePath]);
  }

  Future<void> _adjust() async {
    final saved = await Navigator.push(
      context,
      MaterialPageRoute<bool>(builder: (_) => AdjustScreen(imagePath: _paths[_index], allPaths: _paths)),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _crop() async {
    final path = _paths[_index];
    final store = PageStore();
    final current = await store.cropOf(path);
    if (!mounted) return;
    if (current == null) {
      showMessage(context, 'Only pages from the document scanner can be cropped again.');
      return;
    }
    final crop = await Navigator.push(
      context,
      MaterialPageRoute<CapturedPage>(builder: (_) => CropScreen(page: current)),
    );
    if (crop == null || !mounted) return;
    await withProgress(context, 'Saving…', () async {
      await store.recrop(path, crop);
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      return true;
    });
    if (mounted) setState(() {});
  }

  Future<void> _move(int by) async {
    final paths = [..._paths];
    paths.insert(_index + by, paths.removeAt(_index));
    await _repo.setPageOrder(widget.scanSetId, paths);
    if (!mounted) return;
    setState(() {
      _paths = paths;
      _index += by;
    });
    _controller.jumpToPage(_index);
    showMessage(context, 'Now page ${_index + 1} of ${_paths.length}');
  }

  Future<void> _delete() async {
    if (_paths.length == 1) {
      showMessage(context, 'This is the only page. To remove it, delete the whole scan.');
      return;
    }
    final ok = await confirm(
      context,
      title: 'Delete page ${_index + 1}?',
      message: 'This can\'t be undone. The scan\'s text is not changed.',
      action: 'Delete',
    );
    if (!ok) return;
    await _repo.removePage(widget.scanSetId, _paths[_index]);
    await _load();
    if (mounted) setState(() => _index = _index.clamp(0, _paths.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _paths.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(loaded ? 'Page ${_index + 1} of ${_paths.length}' : '')),
      body: PageView.builder(
        controller: _controller,
        itemCount: _paths.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 6,
          child: Center(child: PageImage(_paths[i], fit: BoxFit.contain, cacheWidth: 2000)),
        ),
      ),
      bottomNavigationBar: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: SafeArea(
          child: Row(children: [
          _action(Icons.crop, 'Crop', loaded ? _crop : null),
          _action(Icons.tune, 'Adjust', loaded ? _adjust : null),
          _action(Icons.arrow_back, 'Earlier', loaded && _index > 0 ? () => _move(-1) : null),
          _action(Icons.arrow_forward, 'Later', loaded && _index < _paths.length - 1 ? () => _move(1) : null),
          _action(Icons.delete_outline, 'Delete', loaded ? _delete : null),
          ]),
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback? onPressed) => Expanded(
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), shape: const LinearBorder()),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ]),
        ),
      );
}
