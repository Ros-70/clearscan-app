import 'package:camera/camera.dart' show FlashMode;
import 'package:flutter/material.dart';

/// Pieces shared by the photo camera and the document scanner. Controls are
/// always visible; ones the camera doesn't support are disabled, never hidden.

final cameraTheme = ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5), brightness: Brightness.dark)
      .copyWith(primary: Colors.white, onPrimary: Colors.black),
);

class FlashPicker extends StatelessWidget {
  final FlashMode selected;
  final ValueChanged<FlashMode>? onChanged;
  const FlashPicker({super.key, required this.selected, required this.onChanged});

  static const _modes = [
    (FlashMode.off, Icons.flash_off, 'Off'),
    (FlashMode.auto, Icons.flash_auto, 'Auto'),
    (FlashMode.always, Icons.flash_on, 'On'),
    (FlashMode.torch, Icons.flashlight_on_outlined, 'Torch'),
  ];

  @override
  Widget build(BuildContext context) => SegmentedButton<FlashMode>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4, vertical: 6)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        segments: [
          for (final (mode, icon, label) in _modes)
            ButtonSegment(
              value: mode,
              tooltip: 'Flash: $label',
              // Stacked and shrinking to fit, so a large system font can't break a word in two.
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 20), Text(label, maxLines: 1)]),
              ),
            ),
        ],
        selected: {selected},
        onSelectionChanged: onChanged == null ? null : (s) => onChanged!(s.single),
      );
}

String exposureLabel(double ev) => ev.abs() < 0.05 ? '0' : '${ev > 0 ? '+' : ''}${ev.toStringAsFixed(1)}';

class CameraSlider extends StatelessWidget {
  final String label;
  final double value;
  final (double, double) range;
  final String shown;
  final ValueChanged<double>? onChanged;
  const CameraSlider(this.label, this.value, this.range, this.shown, this.onChanged, {super.key});

  @override
  Widget build(BuildContext context) {
    final supported = range.$2 > range.$1;
    return Row(children: [
      SizedBox(
        width: 72,
        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(label, maxLines: 1)),
      ),
      Expanded(
        child: Slider(
          value: supported ? value.clamp(range.$1, range.$2) : 0,
          min: supported ? range.$1 : 0,
          max: supported ? range.$2 : 1,
          semanticFormatterCallback: (_) => '$label $shown',
          onChanged: supported ? onChanged : null,
        ),
      ),
      SizedBox(width: 44, child: Text(supported ? shown : 'n/a', textAlign: TextAlign.end)),
    ]);
  }
}

class ShutterButton extends StatelessWidget {
  final VoidCallback? onPressed;

  /// Fills a ring around the button while the scanner is about to shoot.
  final double progress;
  const ShutterButton({super.key, required this.onPressed, this.progress = 0});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Take photo',
        child: InkResponse(
          onTap: onPressed,
          radius: 44,
          child: SizedBox.square(
            dimension: 72,
            child: Stack(fit: StackFit.expand, children: [
              CircularProgressIndicator(
                value: progress,
                strokeWidth: 5,
                backgroundColor: Colors.white54,
                color: Colors.greenAccent,
              ),
              Padding(
                padding: const EdgeInsets.all(9),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: onPressed == null ? Colors.white38 : Colors.white),
                ),
              ),
            ]),
          ),
        ),
      );
}
