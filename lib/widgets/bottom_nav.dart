import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/tokens.dart';

/// Нижняя навигация (`MobileBottomNav.tsx`): Главная · Шопсы · Подать (CTA) ·
/// Сообщения · Профиль. Высота 76px, фон container, верхняя граница outline.
class OkiBottomNav extends StatelessWidget {
  const OkiBottomNav({super.key, required this.activePath});

  final String activePath;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final unread = context.select<AppState, int>((s) => s.unreadMessagesCount);

    bool isActive(String path) {
      if (path == '/') return activePath == '/';
      if (path == '/dashboard') {
        return activePath == '/dashboard' || activePath == '/wallet';
      }
      return activePath == path || activePath.startsWith('$path/');
    }

    void go(String path) {
      final nav = Navigator.of(context);
      if (path == '/') {
        HapticFeedback.selectionClick();
        nav.popUntil((r) => r.isFirst);
        return;
      }
      if (activePath == path) return;
      HapticFeedback.selectionClick();
      nav.pushNamedAndRemoveUntil(path, (r) => r.isFirst);
    }

    Widget item({
      required String label,
      required IconData icon,
      IconData? activeIcon,
      required bool active,
      required VoidCallback onTap,
      int badge = 0,
    }) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 58,
                    height: 32,
                    decoration: BoxDecoration(
                      color: active ? c.primaryContainer : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    alignment: Alignment.center,
                    child: Icon(active ? (activeIcon ?? icon) : icon, size: 23, color: active ? c.onContainer : c.muted),
                  ),
                  if (badge > 0)
                    Positioned(
                      top: -2,
                      right: -6,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 16),
                        height: 16,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          badge > 99 ? '99+' : '$badge',
                          style: TextStyle(fontSize: 9, height: 1, fontWeight: FontWeight.w700, color: c.onPrimary),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.15,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? c.text : c.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: c.container,
        border: Border(top: BorderSide(color: c.outline)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.015), blurRadius: 25, offset: const Offset(0, -5))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 76,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Row(
              children: [
                item(
                  label: 'Главная',
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home_rounded,
                  active: isActive('/'),
                  onTap: () => go('/'),
                ),
                item(
                  label: 'Шопсы',
                  icon: Icons.play_circle_outline_rounded,
                  activeIcon: Icons.play_circle_fill_rounded,
                  active: isActive('/shops'),
                  onTap: () => go('/shops'),
                ),
                // CTA «Подать»
                Expanded(
                  child: InkWell(
                    onTap: () => showCreateTypeSheet(context),
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 36,
                          height: 32,
                          decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(12)),
                          alignment: Alignment.center,
                          child: Icon(Icons.add_rounded, size: 23, color: c.onPrimary),
                        ),
                        const SizedBox(height: 5),
                        Flexible(
                          child: Text(
                            'Подать',
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            softWrap: false,
                            style: TextStyle(fontSize: 10, height: 1.15, color: c.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                item(
                  label: 'Сообщения',
                  icon: Icons.chat_bubble_outline_rounded,
                  activeIcon: Icons.chat_bubble_rounded,
                  active: isActive('/messages'),
                  badge: unread,
                  onTap: () => go('/messages'),
                ),
                item(
                  label: 'Профиль',
                  icon: Icons.person_outline_rounded,
                  activeIcon: Icons.person_rounded,
                  active: isActive('/dashboard'),
                  onTap: () => go('/dashboard'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Боковая навигация для планшетов и широких экранов (>= 900 px):
/// те же разделы, что и в нижнем меню, но вертикально.
class OkiNavRail extends StatelessWidget {
  const OkiNavRail({super.key, required this.activePath});

  final String activePath;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final unread = context.select<AppState, int>((s) => s.unreadMessagesCount);

    bool isActive(String path) {
      if (path == '/') return activePath == '/';
      if (path == '/dashboard') return activePath == '/dashboard' || activePath == '/wallet';
      return activePath == path || activePath.startsWith('$path/');
    }

    void go(String path) {
      final nav = Navigator.of(context);
      if (path == '/') {
        HapticFeedback.selectionClick();
        nav.popUntil((r) => r.isFirst);
        return;
      }
      if (activePath == path) return;
      HapticFeedback.selectionClick();
      nav.pushNamedAndRemoveUntil(path, (r) => r.isFirst);
    }

    Widget item({
      required String label,
      required IconData icon,
      IconData? activeIcon,
      required bool active,
      required VoidCallback onTap,
      int badge = 0,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            width: 68,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 52,
                      height: 32,
                      decoration: BoxDecoration(
                        color: active ? c.primaryContainer : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        active ? (activeIcon ?? icon) : icon,
                        size: 22,
                        color: active ? c.onContainer : c.muted,
                      ),
                    ),
                    if (badge > 0)
                      Positioned(
                        top: -2,
                        right: -4,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 16),
                          height: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(8)),
                          child: Text(
                            badge > 99 ? '99+' : '$badge',
                            style: TextStyle(fontSize: 9, height: 1, fontWeight: FontWeight.w700, color: c.onPrimary),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.15,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? c.text : c.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: c.surface,
      child: Container(
        width: 88,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: c.outline.withValues(alpha: 0.6))),
        ),
        child: SafeArea(
          right: false,
          child: Column(
            children: [
              const SizedBox(height: 14),
              item(
                label: 'Главная',
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
                active: isActive('/'),
                onTap: () => go('/'),
              ),
              item(
                label: 'Шопсы',
                icon: Icons.play_circle_outline_rounded,
                activeIcon: Icons.play_circle_fill_rounded,
                active: isActive('/shops'),
                onTap: () => go('/shops'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    showCreateTypeSheet(context);
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    width: 68,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 42,
                          height: 34,
                          decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(13)),
                          alignment: Alignment.center,
                          child: Icon(Icons.add_rounded, size: 24, color: c.onPrimary),
                        ),
                        const SizedBox(height: 4),
                        Text('Подать', style: TextStyle(fontSize: 10, height: 1.15, color: c.muted)),
                      ],
                    ),
                  ),
                ),
              ),
              item(
                label: 'Сообщения',
                icon: Icons.chat_bubble_outline_rounded,
                activeIcon: Icons.chat_bubble_rounded,
                active: isActive('/messages'),
                badge: unread,
                onTap: () => go('/messages'),
              ),
              item(
                label: 'Профиль',
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
                active: isActive('/dashboard'),
                onTap: () => go('/dashboard'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Модалка «Что публикуем?» (`CreateTypeModal`): Обычное объявление / Видео шопс.
/// Оформлена в тёмной палитре, как в веб-версии (фон #14161A, акцент #B3CCF5).
Future<void> showCreateTypeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const _CreateTypeSheet(),
  );
}

class _CreateTypeSheet extends StatefulWidget {
  const _CreateTypeSheet();

  @override
  State<_CreateTypeSheet> createState() => _CreateTypeSheetState();
}

class _CreateTypeSheetState extends State<_CreateTypeSheet> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    // Цвета — из текущей темы приложения (светлая/тёмная), как в веб-версии.
    // Раньше здесь были жёстко зашиты тёмные цвета, поэтому в светлой теме
    // открывалось чёрное окно.
    final c = context.oki;
    return Material(
      key: const ValueKey('create-type-sheet'),
      color: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.outline,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Что публикуем?',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.text),
                    ),
                  ),
                  Material(
                    color: c.low,
                    shape: CircleBorder(side: BorderSide(color: c.outline)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(Icons.close_rounded, size: 18, color: c.muted),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Равные по ширине и высоте карточки: IntrinsicHeight +
              // stretch выравнивают их по самой высокой, Expanded — по ширине.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _typeCard(
                        c,
                        id: 'regular',
                        icon: Icons.work_outline_rounded,
                        title: 'Обычное объявление',
                        subtitle: 'Подробное объявление с фотографиями',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _typeCard(
                        c,
                        id: 'shop',
                        icon: Icons.play_arrow_rounded,
                        title: 'Видео шопс',
                        subtitle: 'Короткое видео с карточкой товара',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'Загрузка видео шопсов увеличивает видимость на 50%',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: c.primary, height: 1.4),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: Opacity(
                  opacity: _selected == null ? 0.4 : 1,
                  child: Material(
                    color: c.primary,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _selected == null ? null : _next,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Далее',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.onPrimary),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.arrow_forward_rounded, size: 16, color: c.onPrimary),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeCard(
    OkiColors c, {
    required String id,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final selected = _selected == id;
    return Material(
      key: ValueKey('create-type-card-$id'),
      color: selected ? c.primaryContainer : c.low,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? c.primary : c.outline,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _selected = id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 172),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 22, color: c.primary),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.25, color: c.text),
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, height: 1.35, color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _next() {
    final selected = _selected;
    if (selected == null) return;
    Navigator.of(context).pop();
    Navigator.of(context).pushNamed(selected == 'regular' ? '/create' : '/dashboard/stories');
  }
}
