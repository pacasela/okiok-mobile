import 'package:material_ui/material_ui.dart';

/// Варианты темы сайта OkiOk (src/index.css: light / graphite / slate).
enum ThemeVariant { light, graphite, slate }

extension ThemeVariantX on ThemeVariant {
  String get id => name;

  String get label {
    switch (this) {
      case ThemeVariant.light:
        return 'Светлая';
      case ThemeVariant.graphite:
        return 'Графит';
      case ThemeVariant.slate:
        return 'Сланец';
    }
  }

  static ThemeVariant fromId(String? id) {
    switch (id) {
      case 'graphite':
      case 'gold':
      case 'dark':
        return ThemeVariant.graphite;
      case 'slate':
        return ThemeVariant.slate;
      default:
        return ThemeVariant.light;
    }
  }
}

/// Токены дизайна OkiOk (Material Design 3), перенесённые 1:1 из `src/index.css`.
@immutable
class OkiColors extends ThemeExtension<OkiColors> {
  const OkiColors({
    required this.surface,
    required this.low,
    required this.container,
    required this.high,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onContainer,
    required this.text,
    required this.muted,
    required this.outline,
    required this.circle,
    required this.card,
    required this.scrim,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.error,
    required this.errorBg,
    required this.borderHover,
    required this.isDark,
  });

  final Color surface;
  final Color low;
  final Color container;
  final Color high;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onContainer;
  final Color text;
  final Color muted;
  final Color outline;
  final Color circle;
  final Color card;
  final Color scrim;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color error;
  final Color errorBg;
  final Color borderHover;
  final bool isDark;

  /// light (тема `okiok`).
  static const OkiColors light = OkiColors(
    surface: Color(0xFFF9F9FF),
    low: Color(0xFFF3F4FA),
    container: Color(0xFFECEDF4),
    high: Color(0xFFE6E8F0),
    primary: Color(0xFF415F91),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD6E3FF),
    onContainer: Color(0xFF102E55),
    text: Color(0xFF191C20),
    muted: Color(0xFF535B6A),
    outline: Color(0xFFC4C8D3),
    circle: Color(0xFFDCE6FF),
    card: Color(0xFFFDFCFF),
    scrim: Color.fromRGBO(17, 27, 55, 0.5),
    success: Color(0xFF2E7D5B),
    successBg: Color(0xFFEAF7F1),
    warning: Color(0xFF8A5A12),
    warningBg: Color(0xFFFFF6E6),
    error: Color(0xFFB3261E),
    errorBg: Color(0xFFFDECEA),
    borderHover: Color(0xFFA9B0BD),
    isDark: false,
  );

  /// graphite (тёмная «графит», она же `gold`/`dark`).
  static const OkiColors graphite = OkiColors(
    surface: Color(0xFF14161A),
    low: Color(0xFF1C1E23),
    container: Color(0xFF23262C),
    high: Color(0xFF2D3139),
    primary: Color(0xFFB3CCF5),
    onPrimary: Color(0xFF112C50),
    primaryContainer: Color(0xFF2C3D56),
    onContainer: Color(0xFFD8E6FF),
    text: Color(0xFFECEEF4),
    muted: Color(0xFFBBC1CC),
    outline: Color(0xFF454A55),
    circle: Color(0xFF2C333F),
    card: Color(0xFF24272D),
    scrim: Color.fromRGBO(0, 0, 0, 0.6),
    success: Color(0xFF4CC38A),
    successBg: Color(0xFF163026),
    warning: Color(0xFFE0B15A),
    warningBg: Color(0xFF33260F),
    error: Color(0xFFE26A73),
    errorBg: Color(0xFF351A1D),
    borderHover: Color(0xFF5A606D),
    isDark: true,
  );

  /// slate (тёмная «сланец»).
  static const OkiColors slate = OkiColors(
    surface: Color(0xFF1A222D),
    low: Color(0xFF202A37),
    container: Color(0xFF283443),
    high: Color(0xFF324154),
    primary: Color(0xFFB8D5F5),
    onPrimary: Color(0xFF102F4D),
    primaryContainer: Color(0xFF354C66),
    onContainer: Color(0xFFE0EEFF),
    text: Color(0xFFEFF3F8),
    muted: Color(0xFFC1CDDB),
    outline: Color(0xFF4B5D73),
    circle: Color(0xFF33465C),
    card: Color(0xFF293544),
    scrim: Color.fromRGBO(7, 16, 28, 0.7),
    success: Color(0xFF4CC38A),
    successBg: Color(0xFF163026),
    warning: Color(0xFFE0B15A),
    warningBg: Color(0xFF33260F),
    error: Color(0xFFE26A73),
    errorBg: Color(0xFF351A1D),
    borderHover: Color(0xFF61748C),
    isDark: true,
  );

  static OkiColors ofVariant(ThemeVariant variant) {
    switch (variant) {
      case ThemeVariant.light:
        return light;
      case ThemeVariant.graphite:
        return graphite;
      case ThemeVariant.slate:
        return slate;
    }
  }

  /// Тень карточки из `--shadow` (в тёмных темах `--shadow: none`).
  Color get shadowColor => isDark ? Colors.transparent : const Color.fromRGBO(32, 56, 92, 0.06);

  @override
  OkiColors copyWith({
    Color? surface,
    Color? low,
    Color? container,
    Color? high,
    Color? primary,
    Color? onPrimary,
    Color? primaryContainer,
    Color? onContainer,
    Color? text,
    Color? muted,
    Color? outline,
    Color? circle,
    Color? card,
    Color? scrim,
    Color? success,
    Color? successBg,
    Color? warning,
    Color? warningBg,
    Color? error,
    Color? errorBg,
    Color? borderHover,
    bool? isDark,
  }) {
    return OkiColors(
      surface: surface ?? this.surface,
      low: low ?? this.low,
      container: container ?? this.container,
      high: high ?? this.high,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onContainer: onContainer ?? this.onContainer,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      outline: outline ?? this.outline,
      circle: circle ?? this.circle,
      card: card ?? this.card,
      scrim: scrim ?? this.scrim,
      success: success ?? this.success,
      successBg: successBg ?? this.successBg,
      warning: warning ?? this.warning,
      warningBg: warningBg ?? this.warningBg,
      error: error ?? this.error,
      errorBg: errorBg ?? this.errorBg,
      borderHover: borderHover ?? this.borderHover,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  OkiColors lerp(ThemeExtension<OkiColors>? other, double t) {
    if (other is! OkiColors) return this;
    return OkiColors(
      surface: Color.lerp(surface, other.surface, t)!,
      low: Color.lerp(low, other.low, t)!,
      container: Color.lerp(container, other.container, t)!,
      high: Color.lerp(high, other.high, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryContainer: Color.lerp(primaryContainer, other.primaryContainer, t)!,
      onContainer: Color.lerp(onContainer, other.onContainer, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      circle: Color.lerp(circle, other.circle, t)!,
      card: Color.lerp(card, other.card, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      success: Color.lerp(success, other.success, t)!,
      successBg: Color.lerp(successBg, other.successBg, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      error: Color.lerp(error, other.error, t)!,
      errorBg: Color.lerp(errorBg, other.errorBg, t)!,
      borderHover: Color.lerp(borderHover, other.borderHover, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension OkiContextX on BuildContext {
  OkiColors get oki => Theme.of(this).extension<OkiColors>() ?? OkiColors.light;
}

/// Геометрия и брейкпоинты мобильной вёрстки сайта (`@media (max-width: 760px)`).
class OkiMetrics {
  static const double headerHeight = 64;
  static const double bottomNavHeight = 76;
  static const double pagePadding = 17;
  static const double gridGap = 12;
  static const double cardRadius = 17;
}

/// Форматирование чисел как Intl.NumberFormat('ru-RU').
String formatNumber(num value) {
  final isNegative = value < 0;
  final fixed = value.abs() % 1 == 0 ? value.abs().round().toString() : value.abs().toStringAsFixed(2).replaceAll('.', ',');
  final parts = fixed.split(isNegative ? ',' : '.');
  final intPart = parts[0];
  final buffer = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buffer.write('\u00A0');
    buffer.write(intPart[i]);
  }
  final result = parts.length > 1 ? '${buffer.toString()},${parts[1]}' : buffer.toString();
  return isNegative ? '−$result' : result;
}
