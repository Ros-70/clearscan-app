import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Padding for a scrolling page: clears the system navigation bar at the end
/// while still letting content scroll behind it.
EdgeInsets pagePadding(BuildContext context, {double extraBottom = 0}) =>
    EdgeInsets.fromLTRB(16, 8, 16, 24 + extraBottom + MediaQuery.paddingOf(context).bottom);

void showMessage(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

/// What to tell the user about [error], without technical noise.
String describeError(Object error) => switch (error) {
      PlatformException(:final message?) => message,
      FileSystemException(:final message) => message,
      _ => 'Something went wrong. Please try again.',
    };

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
        child: Row(children: [
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// A page picture, decoded only as large as it is shown.
class PageImage extends StatelessWidget {
  final String? path;
  final BoxFit fit;
  final int cacheWidth;
  const PageImage(this.path, {super.key, this.fit = BoxFit.cover, this.cacheWidth = 400});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final missing = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(child: Icon(Icons.image_not_supported_outlined, color: colors.outline)),
    );
    if (path == null) return missing;
    // Edits rewrite the file in place; the timestamp makes Flutter notice.
    final modified = File(path!).statSync().modified.millisecondsSinceEpoch;
    return Image.file(
      File(path!),
      key: ValueKey('$path@$modified'),
      fit: fit,
      // Thumbnails show the start of the page, where the heading is.
      alignment: fit == BoxFit.cover ? Alignment.topLeft : Alignment.center,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => missing,
    );
  }
}
