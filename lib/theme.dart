import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Colours come from the approved HTML prototype and the app icon.
class AppTheme {
  static final light = _build(const ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF4F46E5),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFE4E1FD),
    onPrimaryContainer: Color(0xFF2D2699),
    secondary: Color(0xFF4F46E5),
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFE4E1FD),
    onSecondaryContainer: Color(0xFF2D2699),
    surface: Color(0xFFF3F4FB),
    onSurface: Color(0xFF1C1B2E),
    onSurfaceVariant: Color(0xFF5F5D74),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: Colors.white,
    surfaceContainerHighest: Color(0xFFE9E8F6),
    outline: Color(0xFF8B89A0),
    outlineVariant: Color(0xFFDEDCEE),
    error: Color(0xFFC81E1E),
    onError: Colors.white,
    inverseSurface: Color(0xFF2B2940),
    onInverseSurface: Colors.white,
    inversePrimary: Color(0xFFB4ACFF),
  ));

  static final dark = _build(const ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFA79DFF),
    onPrimary: Color(0xFF17132E),
    primaryContainer: Color(0xFF37316B),
    onPrimaryContainer: Color(0xFFE4E1FD),
    secondary: Color(0xFFA79DFF),
    onSecondary: Color(0xFF17132E),
    secondaryContainer: Color(0xFF37316B),
    onSecondaryContainer: Color(0xFFE4E1FD),
    surface: Color(0xFF15131F),
    onSurface: Color(0xFFF1F0FB),
    onSurfaceVariant: Color(0xFFB0ADC8),
    surfaceContainerLowest: Color(0xFF201E2F),
    surfaceContainerLow: Color(0xFF201E2F),
    surfaceContainer: Color(0xFF201E2F),
    surfaceContainerHigh: Color(0xFF262338),
    surfaceContainerHighest: Color(0xFF322F47),
    outline: Color(0xFF7F7C99),
    outlineVariant: Color(0xFF38354F),
    error: Color(0xFFFF8A8A),
    onError: Color(0xFF3A0A0A),
    inverseSurface: Color(0xFFF1F0FB),
    onInverseSurface: Color(0xFF1C1B2E),
    inversePrimary: Color(0xFF4F46E5),
  ));

  static ThemeData _build(ColorScheme c) {
    final base = ThemeData(useMaterial3: true, colorScheme: c, scaffoldBackgroundColor: c.surface);
    final dark = c.brightness == Brightness.dark;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: width));
    const buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14)));
    const buttonSize = Size(48, 50);
    final buttonText = base.textTheme.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600);
    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700, fontSize: 20),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        ),
      ),
      cardTheme: CardTheme(
        color: c.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceContainerLow,
        border: border(c.outlineVariant),
        enabledBorder: border(c.outlineVariant),
        focusedBorder: border(c.primary, 2),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: buttonSize, shape: buttonShape, textStyle: buttonText),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          shape: buttonShape,
          textStyle: buttonText,
          side: BorderSide(color: c.outline),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceContainerLow,
        selectedColor: c.primaryContainer,
        side: BorderSide(color: c.outlineVariant),
        shape: const StadiumBorder(),
        labelStyle: base.textTheme.labelLarge!.copyWith(color: c.onSurface, fontSize: 13),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        extendedTextStyle: buttonText,
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.surfaceContainerLow, showDragHandle: true),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
    );
  }
}
