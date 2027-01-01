import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/header.dart';
import '../widgets/offline_banner.dart';

/// Оболочка экрана: шапка OkiOk + прокручиваемое содержимое + нижняя навигация.
/// Полный аналог `AppLayout.tsx` на мобильной вёрстке.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.child,
    this.activePath = '',
    this.showBottomNav = true,
    this.background,
    this.bottomBar,
  });

  final Widget child;
  final String activePath;
  final bool showBottomNav;
  final Color? background;

  /// Дополнительная закреплённая панель над нижней навигацией (например,
  /// действия на странице объявления). Не перекрывает контент: находится
  /// в `bottomNavigationBar` и учитывается `Scaffold` при раскладке.
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final wide = showBottomNav && MediaQuery.sizeOf(context).width >= 900;
    if (wide) {
      // Планшеты и широкая ландшафтная ориентация: навигация слева вместо
      // нижнего меню, чтобы не отнимать высоту у контента.
      return Scaffold(
        backgroundColor: background,
        body: Row(
          children: [
            OkiNavRail(activePath: activePath),
            Expanded(
              child: Column(
                children: [
                  const OkiHeader(),
                  const OfflineBanner(),
                  Expanded(
                    child: SafeArea(
                      top: false,
                      bottom: bottomBar == null,
                      child: child,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: bottomBar,
      );
    }
    final bottom = (bottomBar == null && !showBottomNav)
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bottomBar != null) bottomBar!,
              if (showBottomNav) OkiBottomNav(activePath: activePath),
            ],
          );
    return Scaffold(
      backgroundColor: background,
      body: Column(
        children: [
          const OkiHeader(),
          const OfflineBanner(),
          Expanded(
            child: SafeArea(
              top: false,
              bottom: !showBottomNav && bottomBar == null,
              child: child,
            ),
          ),
        ],
      ),
      bottomNavigationBar: bottom,
    );
  }
}

/// Внутренняя страница с кнопкой «Назад» (для экранов, открытых из меню/каталога).
class OkiSubPage extends StatelessWidget {
  const OkiSubPage({
    super.key,
    required this.title,
    required this.child,
    this.actions,
    this.showBottomNav = true,
    this.activePath = '',
    this.bottomBar,
    this.subtitle,
    this.onBack,
    this.leading,
    this.onSubtitleTap,
    this.subtitleAccent = false,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget>? actions;
  final bool showBottomNav;
  final String activePath;
  final Widget? bottomBar;
  final VoidCallback? onBack;

  /// Аватар/иконка слева от заголовка (например, фото объявления в чате).
  final Widget? leading;

  /// Клик по подзаголовку (например, переход к объявлению из чата).
  final VoidCallback? onSubtitleTap;

  /// Выделить подзаголовок цветом primary (кликабельная ссылка).
  final bool subtitleAccent;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _SubHeader(
              title: title,
              subtitle: subtitle,
              actions: actions,
              onBack: onBack,
              leading: leading,
              onSubtitleTap: onSubtitleTap,
              subtitleAccent: subtitleAccent,
            ),
            const OfflineBanner(),
            Expanded(child: child),
            // bottomBar (например, поле ввода в чате) держим внутри body, а не
            // в bottomNavigationBar: Scaffold поднимает body над клавиатурой,
            // а слот bottomNavigationBar остаётся под ней и перекрывал ввод.
            if (bottomBar != null) bottomBar!,
          ],
        ),
      ),
      bottomNavigationBar: showBottomNav ? OkiBottomNav(activePath: activePath) : null,
    );
  }
}

class _SubHeader extends StatelessWidget {
  const _SubHeader({
    required this.title,
    this.subtitle,
    this.actions,
    this.onBack,
    this.leading,
    this.onSubtitleTap,
    this.subtitleAccent = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final VoidCallback? onBack;
  final Widget? leading;
  final VoidCallback? onSubtitleTap;
  final bool subtitleAccent;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final subtitleColor = subtitleAccent ? c.primary : c.muted;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.outline.withValues(alpha: 0.35))),
      ),
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack ?? () {
              final nav = Navigator.of(context);
              if (nav.canPop()) {
                nav.pop();
              } else {
                nav.pushReplacementNamed('/');
              }
            },
            icon: Icon(Icons.arrow_back_rounded, color: c.text, size: 22),
            tooltip: 'Назад',
          ),
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                if (subtitle != null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onSubtitleTap,
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: subtitleAccent ? FontWeight.w600 : FontWeight.w400,
                        color: subtitleColor,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (actions != null) ...actions!,
        ],
      ),
    );
  }
}
