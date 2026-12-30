import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/oki_images.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';

Uint8List? _decodeDataUri(String uri) {
  final comma = uri.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(uri.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// Сетевой image с мягким placeholder и запасной иконкой (как `.ok-empty-image`).
///
/// Картинка декодируется под фактическую ширину виджета (× DPR), а не в
/// исходном размере: это главный источник лагов и прогрессирующей загрузки
/// картинок на главной. Пока imagem грузится, показывается статичная
/// подложка без анимированного спиннера (20 одновременных спиннеров
/// заставляли перерисовываться весь экран каждый кадр).
class OkiImage extends StatelessWidget {
  const OkiImage({super.key, this.url, this.fit = BoxFit.cover, this.icon, this.iconSize = 30, this.fallbackColor});

  final String? url;
  final BoxFit fit;
  final IconData? icon;
  final double iconSize;
  final Color? fallbackColor;

  static String resolveUrl(String raw) => okiResolveImageUrl(raw);

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final fallback = Container(
      color: fallbackColor ?? c.container,
      alignment: Alignment.center,
      child: Icon(icon ?? Icons.image_not_supported_outlined, size: iconSize, color: c.muted),
    );
    final u = url;
    if (u == null || u.isEmpty) return fallback;
    if (u.startsWith('data:')) {
      final bytes = _decodeDataUri(u);
      if (bytes == null) return fallback;
      return Image.memory(
        bytes,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (context, error, stack) => fallback,
      );
    }
    // Приватные вложения чатов требуют Bearer-токен: Image.network сам по
    // себе его не отправит.
    final token = context.read<AppState>().api.token;
    return LayoutBuilder(
      builder: (context, constraints) {
        final logicalWidth = constraints.hasBoundedWidth && constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final widthPx = okiDecodeWidthPx(logicalWidth, MediaQuery.devicePixelRatioOf(context));
        final resolved = okiResolveImageUrl(u);
        final headers = okiImageHeadersFor(resolved, token);
        final provider = okiNetworkImageProvider(u, widthPx: widthPx, headers: headers);
        if (provider == null) return fallback;
        return Image(
          image: provider,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            // Статичная подложка вместо крутящегося спиннера.
            return Container(color: fallbackColor ?? c.container);
          },
          errorBuilder: (context, error, stack) => fallback,
        );
      },
    );
  }
}

/// Пульсирующий скелетон (класс `.skeleton`).
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(c.container, c.high, t),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}

/// Круглая иконка-кнопка в шапке (`.ok-icon-btn`, на мобильных 34×34).
class OkiCircleIconButton extends StatelessWidget {
  const OkiCircleIconButton({
    super.key,
    this.icon,
    this.child,
    required this.onTap,
    this.size = 34,
    this.badge,
    this.filled = true,
    this.iconSize = 18,
    this.color,
    this.background,
    this.borderColor,
    this.tooltip,
  });

  final IconData? icon;
  final VoidCallback? onTap;
  final double size;
  final int? badge;
  final bool filled;
  final double iconSize;
  final Color? color;
  final Color? background;
  final Color? borderColor;
  final String? tooltip;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    Widget child = Material(
      color: background ?? (filled ? c.primaryContainer : Colors.transparent),
      shape: CircleBorder(side: BorderSide(color: borderColor ?? (filled ? Colors.transparent : c.outline))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: this.child ?? (icon == null ? const SizedBox.shrink() : Icon(icon, size: iconSize, color: color ?? (filled ? c.onContainer : c.text))),
          ),
        ),
      ),
    );
    if (badge != null && badge! > 0) {
      child = Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: -3,
            right: -3,
            child: Container(
              constraints: const BoxConstraints(minWidth: 17),
              height: 17,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(10)),
              child: Text(
                badge! > 99 ? '99+' : '$badge',
                style: TextStyle(color: c.onPrimary, fontSize: 10, height: 1, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      );
    }
    if (tooltip == null) return child;
    return Tooltip(message: tooltip!, child: child);
  }
}

/// Логотип-слово OkiOk: `Oki` цветом primary, `Ok` цветом текста + галочка в круге.
class OkiWordmark extends StatelessWidget {
  const OkiWordmark({super.key, this.fontSize = 24, this.showCheck = true});

  final double fontSize;
  final bool showCheck;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final checkSize = fontSize * 0.8;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RichText(
          text: TextSpan(
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.05, color: c.text),
            children: [
              TextSpan(text: 'Oki', style: TextStyle(color: c.primary)),
              const TextSpan(text: 'Ok'),
            ],
          ),
        ),
        if (showCheck) ...[
          const SizedBox(width: 5),
          Container(
            width: checkSize,
            height: checkSize,
            decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(Icons.check_rounded, size: checkSize * 0.68, color: c.onPrimary),
          ),
        ],
      ],
    );
  }
}

/// Заголовок секции: h2 22px + опциональная ссылка-действие справа.
class OkiSectionHeading extends StatelessWidget {
  const OkiSectionHeading({super.key, required this.title, this.icon, this.iconColor, this.actionLabel, this.onAction});

  final String title;
  final IconData? icon;
  final Color? iconColor;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 21, color: iconColor ?? c.primary),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.15, color: c.text),
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(actionLabel!, style: TextStyle(color: c.primary, fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_forward_rounded, size: 15, color: c.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Пустое состояние (`.ok-empty-state`).
class OkiEmptyState extends StatelessWidget {
  const OkiEmptyState({super.key, required this.title, this.message, this.icon = Icons.search_rounded, this.actionLabel, this.onAction});

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: c.container, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(icon, size: 34, color: c.muted),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text)),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(message!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.muted, height: 1.45)),
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: 18),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Плашка-чип (`.ok-chip`).
class OkiChip extends StatelessWidget {
  const OkiChip({super.key, required this.label, this.selected = false, this.onTap, this.icon, this.more = false});

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool more;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Material(
      color: selected ? c.primaryContainer : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? Colors.transparent : (more ? c.outline.withValues(alpha: 0.7) : c.outline),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 14, color: selected ? c.onContainer : c.muted), const SizedBox(width: 5)],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12, fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? c.onContainer : (more ? c.muted : c.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Плашка статуса / счётчик.
class OkiPill extends StatelessWidget {
  const OkiPill({super.key, required this.label, required this.background, required this.foreground, this.icon, this.fontSize = 10});

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: fontSize + 2, color: foreground), const SizedBox(width: 3)],
          Text(label, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, color: foreground, height: 1.25)),
        ],
      ),
    );
  }
}

/// Карточка-контейнер (`.card`: фон card, рамка outline, радиус 20).
class OkiCard extends StatelessWidget {
  const OkiCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 20, this.color, this.onTap, this.borderColor});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor ?? c.outline.withValues(alpha: 0.75)),
    );
    if (onTap == null) {
      return Container(padding: padding, decoration: ShapeDecoration(color: color ?? c.card, shape: shape), child: child);
    }
    return Material(
      color: color ?? c.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Ввод с подписью над полем (`.ok-field`: label 13px w600, поле 48px radius 13).
class OkiLabeledField extends StatelessWidget {
  const OkiLabeledField({super.key, required this.label, required this.child, this.hint, this.optional = false});

  final String label;
  final Widget child;
  final String? hint;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: label,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
                  children: [
                    if (optional) TextSpan(text: '  необязательно', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w400, color: c.muted)),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        child,
        if (hint != null) ...[
          const SizedBox(height: 5),
          Text(hint!, style: TextStyle(fontSize: 11.5, color: c.muted, height: 1.45)),
        ],
      ],
    );
  }
}

void showOkiToast(BuildContext context, String message, {bool error = false}) {
  final c = context.oki;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        backgroundColor: error ? c.error : (c.isDark ? c.high : c.text),
        content: Row(
          children: [
            Icon(error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 18, color: error ? Colors.white : (c.isDark ? c.text : c.surface)),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: error ? Colors.white : (c.isDark ? c.text : c.surface)),
              ),
            ),
          ],
        ),
      ),
    );
}

String errorMessage(Object error) {
  final s = error.toString();
  if (s.startsWith('ApiException: ')) return s.substring('ApiException: '.length);
  return s.isEmpty ? 'Что-то пошло не так. Попробуйте ещё раз.' : s;
}

/// Форматирование числа с пробелами (для цен в полях ввода не используется).
String readableCount(int n) => formatNumber(n);
