import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:chinese_font_library/chinese_font_library.dart';

const List<String> _webChineseFontFallback = <String>[
  'PingFang SC',
  'Hiragino Sans GB',
  'Microsoft YaHei',
  'Noto Sans SC',
  'Noto Sans CJK SC',
  'Source Han Sans SC',
  'WenQuanYi Micro Hei',
  'sans-serif',
];

/// DeepSeek-Harness inspired charcoal / cyan / white.
const Color kTomoeBg = Color(0xFF070809);
const Color kTomoeCharcoal = Color(0xFF0C0D10);
const Color kTomoeCyan = Color(0xFF5EC8E8);
const Color kTomoeCyanSoft = Color(0xFF8ED7EE);
const Color kTomoeGlass = Color(0xB314161C);
const Color kTomoeGlassStrong = Color(0xD912141A);
const Color kTomoeLine = Color(0x28FFFFFF);
const Color kTomoeText = Color(0xFFF2F4F7);
const Color kTomoeMuted = Color(0x99FFFFFF);

ThemeData _workspaceTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: kTomoeCyan, brightness: brightness);
  final colors = base.copyWith(
    surface: dark ? const Color(0xFF0C0D10) : base.surface,
    surfaceContainerHigh: dark ? kTomoeGlassStrong : base.surfaceContainerHigh,
    primaryContainer: dark ? const Color(0xFF15303A) : base.primaryContainer,
    onSurface: dark ? kTomoeText : base.onSurface,
  );
  final background = dark ? kTomoeBg : const Color(0xfff2f5f6);
  var text = _buildTextTheme(brightness);
  if (!kIsWeb) {
    text = text.useSystemChineseFont(brightness);
  } else {
    text = _applyFontFallback(text, _webChineseFontFallback);
  }
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colors,
    textTheme: text,
    scaffoldBackgroundColor: background,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      foregroundColor: kTomoeText,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: Colors.white.withValues(alpha: .08),
      selectedIconTheme: const IconThemeData(color: kTomoeText, size: 22),
      selectedLabelTextStyle: const TextStyle(
        color: kTomoeText,
        fontWeight: FontWeight.w500,
        fontSize: 13,
      ),
      unselectedIconTheme: IconThemeData(color: Colors.white.withValues(alpha: .55), size: 22),
      unselectedLabelTextStyle: TextStyle(
        color: Colors.white.withValues(alpha: .55),
        fontWeight: FontWeight.w400,
        fontSize: 13,
      ),
    ),
    cardTheme: CardThemeData(
      color: kTomoeGlass,
      elevation: 0,
      margin: const EdgeInsets.all(4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: kTomoeLine),
      ),
    ),
    dividerTheme: const DividerThemeData(color: kTomoeLine, thickness: 1),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white.withValues(alpha: .06),
      side: const BorderSide(color: kTomoeLine),
      labelStyle: const TextStyle(fontSize: 12, color: kTomoeMuted),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      hintStyle: TextStyle(color: Colors.white.withValues(alpha: .38), fontSize: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(40, 40),
        backgroundColor: kTomoeCyan.withValues(alpha: .9),
        foregroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(40, 40),
        foregroundColor: kTomoeMuted,
        side: const BorderSide(color: kTomoeLine),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

final ThemeData lightTheme = _workspaceTheme(Brightness.light);
final ThemeData darkTheme = _workspaceTheme(Brightness.dark);

TextTheme _buildTextTheme(Brightness brightness) {
  const baseTheme = TextTheme(
    bodyLarge: TextStyle(color: kTomoeText, fontSize: 15, height: 1.45),
    bodyMedium: TextStyle(color: kTomoeText, fontSize: 14, height: 1.4),
    bodySmall: TextStyle(color: kTomoeMuted, fontSize: 12),
    labelLarge: TextStyle(color: kTomoeText, fontWeight: FontWeight.w500),
    labelMedium: TextStyle(color: kTomoeMuted),
    labelSmall: TextStyle(color: kTomoeMuted, fontSize: 11, letterSpacing: 0.3),
    titleLarge: TextStyle(color: kTomoeText, fontWeight: FontWeight.w600),
    titleMedium: TextStyle(color: kTomoeText, fontWeight: FontWeight.w500),
    titleSmall: TextStyle(color: kTomoeMuted),
    headlineSmall: TextStyle(
      color: kTomoeText,
      fontWeight: FontWeight.w300,
      letterSpacing: 2.0,
      fontSize: 28,
    ),
  );
  if (kIsWeb) return _applyFontFallback(baseTheme, _webChineseFontFallback);
  return baseTheme.apply(fontFamily: 'LatoLato');
}

TextTheme _applyFontFallback(TextTheme textTheme, List<String> fallback) {
  return textTheme.copyWith(
    bodyLarge: _applyTextStyleFallback(textTheme.bodyLarge, fallback),
    bodyMedium: _applyTextStyleFallback(textTheme.bodyMedium, fallback),
    bodySmall: _applyTextStyleFallback(textTheme.bodySmall, fallback),
    labelLarge: _applyTextStyleFallback(textTheme.labelLarge, fallback),
    labelMedium: _applyTextStyleFallback(textTheme.labelMedium, fallback),
    labelSmall: _applyTextStyleFallback(textTheme.labelSmall, fallback),
    titleLarge: _applyTextStyleFallback(textTheme.titleLarge, fallback),
    titleMedium: _applyTextStyleFallback(textTheme.titleMedium, fallback),
    titleSmall: _applyTextStyleFallback(textTheme.titleSmall, fallback),
  );
}

TextStyle? _applyTextStyleFallback(TextStyle? style, List<String> fallback) {
  return style?.copyWith(fontFamilyFallback: fallback);
}
