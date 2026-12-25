import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/motion.dart';
import '../theme/tokens.dart';

/// Одна вкладка для [OkiSegmentedTabs].
class OkiMotionTab {
  const OkiMotionTab(this.id, this.label, {this.icon});

  final String id;
  final String label;
  final IconData? icon;
}

/// Переиспользуемый сегментированный переключатель с подключаемыми
/// вариантами анимации ([OkiTabMotionVariant]).
///
/// Вариант задаётся одним параметром `variant` и может переключаться в
/// меню «Анимации» без изменения экранов-потребителей.
class OkiSegmentedTabs extends StatelessWidget {
  const OkiSegmentedTabs({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
    required this.variant,
    this.height = 40,
    this.trackColor,
    this.indicatorColor,
    this.activeColor,
    this.inactiveColor,
    this.fontSize = 13.5,
    this.compact = false,
    this.padding = const EdgeInsets.all(3),
  });

  final List<OkiMotionTab> tabs;
  final String value;
  final ValueChanged<String> onChanged;
  final OkiTabMotionVariant variant;
  final double height;
  final Color? trackColor;
  final Color? indicatorColor;
  final Color? activeColor;
  final Color? inactiveColor;
  final double fontSize;
  final bool compact;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (tabs.isEmpty) return const SizedBox.shrink();
    final c = context.oki;
    final activeIndex = tabs.indexWhere((t) => t.id == value);
    final index = activeIndex < 0 ? 0 : activeIndex;
    final bg = trackColor ?? c.low;
    final fgActive = activeColor ?? c.onPrimary;
    final fgInactive = inactiveColor ?? c.muted;
    final ind = indicatorColor ?? c.primary;

    if (variant == OkiTabMotionVariant.morph && (compact || tabs.every((t) => t.icon != null))) {
      return _MorphTabs(
        tabs: tabs,
        index: index,
        onChanged: onChanged,
        height: height,
        trackColor: bg,
        indicatorColor: ind,
        activeColor: fgActive,
        inactiveColor: fgInactive,
        fontSize: fontSize,
      );
    }

    return _SlidingTabs(
      tabs: tabs,
      index: index,
      onChanged: onChanged,
      variant: variant,
      height: height,
      trackColor: bg,
      indicatorColor: ind,
      activeColor: fgActive,
      inactiveColor: fgInactive,
      fontSize: fontSize,
      compact: compact,
      padding: padding,
    );
  }
}

class _SlidingTabs extends StatelessWidget {
  const _SlidingTabs({
    required this.tabs,
    required this.index,
    required this.onChanged,
    required this.variant,
    required this.height,
    required this.trackColor,
    required this.indicatorColor,
    required this.activeColor,
    required this.inactiveColor,
    required this.fontSize,
    required this.compact,
    required this.padding,
  });

  final List<OkiMotionTab> tabs;
  final int index;
  final ValueChanged<String> onChanged;
  final OkiTabMotionVariant variant;
  final double height;
  final Color trackColor;
  final Color indicatorColor;
  final Color activeColor;
  final Color inactiveColor;
  final double fontSize;
  final bool compact;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final duration = switch (variant) {
      OkiTabMotionVariant.bounce => const Duration(milliseconds: 380),
      OkiTabMotionVariant.underline => const Duration(milliseconds: 200),
      _ => const Duration(milliseconds: 240),
    };
    final curve = switch (variant) {
      OkiTabMotionVariant.bounce => Curves.easeOutBack,
      OkiTabMotionVariant.underline => Curves.easeOut,
      _ => Curves.easeInOutCubic,
    };
    final isUnderline = variant == OkiTabMotionVariant.underline;
    final inset = compact ? 6.0 : 3.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
        final segment = totalWidth / tabs.length;
        return SizedBox(
          height: height,
          child: Stack(
            children: [
              if (!compact)
                AnimatedPositioned(
                  duration: duration,
                  curve: curve,
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: trackColor, borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              AnimatedPositioned(
                duration: duration,
                curve: curve,
                left: index * segment + inset,
                top: isUnderline ? height - 3.5 : (compact ? 0.0 : 3.0),
                width: segment - inset * 2,
                height: isUnderline ? 3.5 : (compact ? height : height - 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: indicatorColor,
                    borderRadius: BorderRadius.circular(isUnderline ? 2 : 11),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < tabs.length; i++) ...[
                    SizedBox(
                      width: segment,
                      height: height,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => onChanged(tabs[i].id),
                          borderRadius: BorderRadius.circular(11),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (tabs[i].icon != null) ...[
                                  Icon(
                                    tabs[i].icon,
                                    size: compact ? 18 : 16,
                                    color: i == index ? activeColor : inactiveColor,
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Flexible(
                                  child: AnimatedDefaultTextStyle(
                                    duration: duration,
                                    curve: curve,
                                    style: TextStyle(
                                      fontSize: fontSize,
                                      fontWeight: FontWeight.w700,
                                      color: i == index ? activeColor : inactiveColor,
                                    ),
                                    child: Text(
                                      tabs[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Морфинг вкладок в духе X (`#2045`): неактивные показывают только иконку,
/// активная «пилюля» раскрывается, проявляя подпись.
class _MorphTabs extends StatelessWidget {
  const _MorphTabs({
    required this.tabs,
    required this.index,
    required this.onChanged,
    required this.height,
    required this.trackColor,
    required this.indicatorColor,
    required this.activeColor,
    required this.inactiveColor,
    required this.fontSize,
  });

  final List<OkiMotionTab> tabs;
  final int index;
  final ValueChanged<String> onChanged;
  final double height;
  final Color trackColor;
  final Color indicatorColor;
  final Color activeColor;
  final Color inactiveColor;
  final double fontSize;

  static double _labelWidth(BuildContext context, String text, double fontSize) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700);
    final compactWidth = height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
        final widths = [
          for (final tab in tabs)
            compactWidth + 14 + _labelWidth(context, tab.label, fontSize),
        ];
        // Если активная вкладка не помещается целиком, сжимаем все широкие
        // вкладки пропорционально, сохраняя компактную ширину иконок.
        final sum = widths.fold<double>(
          0,
          (total, w) => total + (w > compactWidth ? w : compactWidth),
        );
        final scale = sum > available
            ? (available - compactWidth * tabs.length) /
                math.max(1.0, sum - compactWidth * tabs.length)
            : 1.0;
        final expandedWidths = [
          for (var i = 0; i < tabs.length; i++)
            compactWidth + math.max(0.0, (widths[i] - compactWidth) * scale),
        ];

        return SizedBox(
          height: height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < tabs.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  width: i == index ? expandedWidths[i] : compactWidth.toDouble(),
                  height: height,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: i == index ? indicatorColor : trackColor,
                    borderRadius: BorderRadius.circular(height / 2),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => onChanged(tabs[i].id),
                      borderRadius: BorderRadius.circular(height / 2),
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Positioned(
                            left: (compactWidth - 18) / 2,
                            child: Icon(
                              tabs[i].icon ?? Icons.circle_rounded,
                              size: 18,
                              color: i == index ? activeColor : inactiveColor,
                            ),
                          ),
                          Positioned(
                            left: compactWidth + 4,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOut,
                              opacity: i == index ? 1 : 0,
                              child: Text(
                                tabs[i].label,
                                style: textStyle.copyWith(color: activeColor),
                                maxLines: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Анимация реакции «Нравится» с подключаемыми вариантами
/// ([OkiLikeMotionVariant]). Запускается при переходе `liked: false → true`.
class OkiLikeReaction extends StatefulWidget {
  const OkiLikeReaction({
    super.key,
    required this.liked,
    required this.variant,
    required this.child,
  });

  final bool liked;
  final OkiLikeMotionVariant variant;
  final Widget child;

  @override
  State<OkiLikeReaction> createState() => _OkiLikeReactionState();
}

class _OkiLikeReactionState extends State<OkiLikeReaction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void didUpdateWidget(covariant OkiLikeReaction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.liked && !oldWidget.liked) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final scale = _iconScale(t);
        final dy = _iconOffsetY(t);
        final rotation = _iconRotation(t);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.translate(
              offset: Offset(0, dy),
              child: Transform.rotate(
                angle: rotation,
                child: Transform.scale(scale: scale, child: widget.child),
              ),
            ),
            if (t > 0 && t < 1 && widget.variant != OkiLikeMotionVariant.heartPop &&
                widget.variant != OkiLikeMotionVariant.bounce)
              IgnorePointer(
                child: _particles(t),
              ),
          ],
        );
      },
    );
  }

  double _iconScale(double t) {
    switch (widget.variant) {
      case OkiLikeMotionVariant.heartPop:
        // Duolingo `#1826`: сжатие → упругий выброс с перелётом → покой.
        if (t < 0.16) return 1 - 0.28 * (t / 0.16);
        final u = (t - 0.16) / 0.84;
        return 1 + 0.4 * math.sin(u * math.pi) * (1 - u * 0.35);
      case OkiLikeMotionVariant.bounce:
        return 1 + 0.28 * math.sin(t * math.pi) * (1 - t * 0.3);
      case OkiLikeMotionVariant.burst:
      case OkiLikeMotionVariant.confetti:
        return 1 + 0.24 * math.sin(t * math.pi);
    }
  }

  double _iconOffsetY(double t) {
    if (widget.variant != OkiLikeMotionVariant.heartPop || t < 0.16) return 0;
    final u = (t - 0.16) / 0.84;
    return -8 * math.sin(u * math.pi);
  }

  double _iconRotation(double t) {
    if (widget.variant != OkiLikeMotionVariant.heartPop || t < 0.16) return 0;
    final u = (t - 0.16) / 0.84;
    return 0.11 * math.sin(u * 3 * math.pi) * (1 - u);
  }

  Widget _particles(double t) {
    final confetti = widget.variant == OkiLikeMotionVariant.confetti;
    final colors = confetti
        ? const [Color(0xFFF2B84B), Color(0xFFFF5A6E), Color(0xFF9AD9FF), Color(0xFFFFFFFF)]
        : const [Color(0xFFFF5A6E), Color(0xFFF2B84B), Color(0xFFFF8FA0)];
    final count = confetti ? 8 : 6;
    final radius = (confetti ? 34.0 : 28.0) * Curves.easeOut.transform(t);
    final opacity = (1 - t).clamp(0.0, 1.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < count; i++)
          _particle(
            index: i,
            count: count,
            radius: radius,
            opacity: opacity,
            confetti: confetti,
            color: colors[i % colors.length],
            t: t,
          ),
      ],
    );
  }

  Widget _particle({
    required int index,
    required int count,
    required double radius,
    required double opacity,
    required bool confetti,
    required Color color,
    required double t,
  }) {
    final angle = index * 2 * math.pi / count - math.pi / 2;
    return Positioned(
      left: math.cos(angle) * radius - 3,
      top: (confetti ? math.sin(angle) * radius + 22 * t * t : math.sin(angle) * radius) - 3,
      child: Transform.rotate(
        angle: confetti ? angle + t * 4 : 0,
        child: Opacity(
          opacity: opacity,
          child: Container(
            width: confetti ? 6 : 5,
            height: confetti ? 4 : 5,
            decoration: BoxDecoration(
              color: color,
              shape: confetti ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: confetti ? BorderRadius.circular(1) : null,
            ),
          ),
        ),
      ),
    );
  }
}
