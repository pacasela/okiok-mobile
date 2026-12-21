import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// Прозрачные системные бары для edge-to-edge: фон под статус-баром рисует
/// само приложение (шапка/фон страницы), поэтому серой полосы ОС нет.
/// [dark] — тёмная тема или тёмный экран (иконки светлые).
SystemUiOverlayStyle okiSystemUiOverlayStyle({required bool dark}) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    );

/// Сборка ThemeData из токенов OkiOk (light / graphite / slate).
ThemeData buildOkiTheme(ThemeVariant variant) {
  final c = OkiColors.ofVariant(variant);

  final colorScheme = ColorScheme(
    brightness: c.isDark ? Brightness.dark : Brightness.light,
    primary: c.primary,
    onPrimary: c.onPrimary,
    primaryContainer: c.primaryContainer,
    onPrimaryContainer: c.onContainer,
    secondary: c.primary,
    onSecondary: c.onPrimary,
    secondaryContainer: c.primaryContainer,
    onSecondaryContainer: c.onContainer,
    tertiary: c.primary,
    onTertiary: c.onPrimary,
    error: c.error,
    onError: Colors.white,
    errorContainer: c.errorBg,
    onErrorContainer: c.error,
    surface: c.surface,
    onSurface: c.text,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.low,
    surfaceContainer: c.low,
    surfaceContainerHigh: c.container,
    surfaceContainerHighest: c.high,
    onSurfaceVariant: c.muted,
    outline: c.outline,
    outlineVariant: c.outline,
    shadow: Colors.black,
    scrim: c.scrim,
    inverseSurface: c.text,
    onInverseSurface: c.surface,
    inversePrimary: c.primaryContainer,
  );

  final textTheme = TextTheme(
    displayLarge: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1.4, height: 1.12, color: c.text),
    headlineLarge: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -1.3, height: 1.12, color: c.text),
    headlineMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.2, color: c.text),
    headlineSmall: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4, height: 1.25, color: c.text),
    titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3, height: 1.25, color: c.text),
    titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.2, height: 1.3, color: c.text),
    titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -0.1, height: 1.3, color: c.text),
    bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, height: 1.45, color: c.text),
    bodyMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.45, color: c.text),
    bodySmall: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, height: 1.4, color: c.muted),
    labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0, height: 1.2, color: c.text),
    labelMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0, height: 1.2, color: c.text),
    labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0, height: 1.2, color: c.muted),
  );

  final rounded24 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(24));

  return ThemeData(
    useMaterial3: true,
    brightness: c.isDark ? Brightness.dark : Brightness.light,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: c.surface,
    canvasColor: c.surface,
    extensions: [c],
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
      systemOverlayStyle: okiSystemUiOverlayStyle(dark: c.isDark),
      iconTheme: IconThemeData(color: c.text, size: 22),
    ),
    dividerTheme: DividerThemeData(color: c.outline.withValues(alpha: 0.45), thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        disabledBackgroundColor: c.container,
        disabledForegroundColor: c.muted,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0),
        shape: rounded24,
        elevation: 0,
      ).copyWith(
        overlayColor: WidgetStatePropertyAll(c.onPrimary.withValues(alpha: 0.12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        side: BorderSide(color: c.outline),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0),
        shape: rounded24,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.primary,
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, letterSpacing: 0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: c.text),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.low,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      hintStyle: TextStyle(color: c.muted, fontSize: 14, fontWeight: FontWeight.w400),
      labelStyle: TextStyle(color: c.muted, fontSize: 14),
      floatingLabelStyle: TextStyle(color: c.primary, fontSize: 13),
      prefixIconColor: c.muted,
      suffixIconColor: c.muted,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c.outline)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c.outline)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c.primary, width: 1.6)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c.error)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c.error, width: 1.6)),
      errorStyle: TextStyle(color: c.error, fontSize: 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: c.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      showDragHandle: true,
      dragHandleColor: c.outline,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: c.muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.isDark ? c.high : c.text,
      contentTextStyle: TextStyle(color: c.isDark ? c.text : c.surface, fontSize: 13.5, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 4,
    ),
    switchTheme: SwitchThemeData(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.container),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.outline),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary),
    dividerColor: c.outline.withValues(alpha: 0.45),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.primary, selectionColor: c.primaryContainer, selectionHandleColor: c.primary),
  );
}
