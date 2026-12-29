import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/motion.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'oki_motion.dart';

/// Шапка приложения — мобильная версия `Header.tsx`:
/// 64px, бренд слева, справа иконки: поиск, уведомления (для авторизованных),
/// тема, профиль (залитый круг primary-container). Поиск раскрывается строкой под шапкой.
class OkiHeader extends StatefulWidget {
  const OkiHeader({super.key});

  @override
  State<OkiHeader> createState() => _OkiHeaderState();
}

class _OkiHeaderState extends State<OkiHeader> {
  bool _searchOpen = false;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() => _searchOpen = !_searchOpen);
    if (_searchOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
    } else {
      _searchFocus.unfocus();
    }
  }

  void _submitSearch() {
    final q = _searchCtrl.text.trim();
    _searchFocus.unfocus();
    setState(() => _searchOpen = false);
    Navigator.of(context).pushNamed('/search', arguments: {'query': q});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final unreadNotif = state.unreadNotificationsCount;
    final initial = state.user == null ? null : initialsOf(state.user!.name);

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.outline.withValues(alpha: 0.35))),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  children: [
                    // Бренд
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const OkiWordmark(fontSize: 24),
                          Text(
                            'Доска объявлений',
                            style: TextStyle(fontSize: 10, height: 1.5, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    // Действия
                    OkiCircleIconButton(
                      icon: _searchOpen ? Icons.close_rounded : Icons.search_rounded,
                      filled: _searchOpen,
                      background: _searchOpen ? c.primaryContainer : null,
                      color: _searchOpen ? c.primary : null,
                      tooltip: 'Поиск',
                      onTap: _toggleSearch,
                    ),
                    if (state.isLoggedIn) ...[
                      const SizedBox(width: 7),
                      OkiCircleIconButton(
                        icon: Icons.notifications_none_rounded,
                        filled: false,
                        badge: unreadNotif,
                        tooltip: 'Уведомления',
                        onTap: () => Navigator.of(context).pushNamed('/notifications'),
                      ),
                    ],
                    const SizedBox(width: 7),
                    OkiCircleIconButton(
                      icon: state.theme == ThemeVariant.light ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                      filled: false,
                      tooltip: 'Цветовая тема',
                      onTap: () => showThemeSheet(context),
                    ),
                    const SizedBox(width: 7),
                    OkiCircleIconButton(
                      icon: initial == null ? Icons.person_outline_rounded : null,
                      filled: true,
                      tooltip: 'Личный кабинет',
                      onTap: () => showProfileSheet(context),
                      background: c.primaryContainer,
                      color: c.primary,
                      borderColor: Colors.transparent,
                      child: initial == null
                          ? null
                          : Text(initial, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.primary, height: 1)),
                    ),
                  ],
                ),
              ),
            ),
            // Раскрывающаяся строка поиска: плавно выезжает под шапкой.
            AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _searchOpen
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(offset: Offset(0, (1 - t) * -10), child: child),
                        ),
                        child: _searchBar(c),
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }

  /// Современная pill-строка поиска: акцентная иконка-градиент, поле ввода,
  /// круглая кнопка очистки и кнопка «Найти».
  Widget _searchBar(OkiColors c) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.primary.withValues(alpha: 0.45), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: c.primary.withValues(alpha: c.isDark ? 0.30 : 0.16),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 9),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [c.primary, c.onContainer],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.search_rounded, size: 18, color: c.onPrimary),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submitSearch(),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.text),
              decoration: InputDecoration(
                hintText: 'Что ищете?',
                hintStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: c.muted),
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _searchCtrl,
            builder: (context, value, _) {
              if (value.text.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  onTap: () {
                    _searchCtrl.clear();
                    _searchFocus.requestFocus();
                  },
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: c.low, shape: BoxShape.circle),
                    child: Icon(Icons.close_rounded, size: 16, color: c.muted),
                  ),
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: InkWell(
              onTap: _submitSearch,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: BoxDecoration(
                  color: c.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Найти',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.onPrimary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Профильное меню (выезжающая панель снизу — мобильный аналог `ok-profile-menu`).
Future<void> showProfileSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ProfileSheet(),
  );
}

class _ProfileSheet extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final user = state.user;

    Widget item({required IconData icon, required String title, String? subtitle, Color? iconColor, VoidCallback? onTap, Widget? trailing}) {
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: iconColor ?? c.primary),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                    if (subtitle != null) Text(subtitle, style: TextStyle(fontSize: 12, color: c.muted)),
                  ],
                ),
              ),
              trailing ?? Icon(Icons.chevron_right_rounded, size: 18, color: c.muted),
            ],
          ),
        ),
      );
    }

    void go(String route) {
      Navigator.of(context).pop();
      Navigator.of(context).pushNamed(route);
    }

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 14),
              if (user != null) ...[
                // Шапка профиля
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.outline.withValues(alpha: 0.6))),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                        alignment: Alignment.center,
                        child: Text(initialsOf(user.name), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.onContainer)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(user.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
                            Text(user.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.muted)),
                            const SizedBox(height: 5),
                            OkiPill(
                              label: user.role == 'admin' ? 'Админ' : user.role == 'operator' ? 'Оператор' : user.role == 'business' ? 'Бизнес' : 'Физлицо',
                              background: c.container,
                              foreground: c.muted,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                item(
                  icon: Icons.account_balance_wallet_outlined,
                  iconColor: c.success,
                  title: formatPrice(state.walletLoaded ? state.walletBalance : 0),
                  subtitle: 'Баланс кошелька',
                  onTap: () => go('/wallet'),
                ),
                if (user.role == 'admin') ...[
                  Divider(height: 1, color: c.outline.withValues(alpha: 0.4)),
                  item(
                    icon: Icons.admin_panel_settings_outlined,
                    iconColor: c.primary,
                    title: 'Админ-панель',
                    subtitle: 'Управление системой',
                    onTap: () => go('/admin'),
                  ),
                ],
                Divider(height: 1, color: c.outline.withValues(alpha: 0.4)),
                item(icon: Icons.person_outline_rounded, title: 'Личный кабинет', onTap: () => go('/dashboard')),
                item(icon: Icons.favorite_border_rounded, title: 'Избранное', subtitle: state.favorites.isEmpty ? null : '${state.favorites.length} шт.', onTap: () => go('/dashboard/favorites')),
                item(icon: Icons.chat_bubble_outline_rounded, title: 'Сообщения', onTap: () => go('/messages')),
                item(icon: Icons.quickreply_outlined, title: 'Автоответы', onTap: () => go('/auto-replies')),
                item(icon: Icons.notifications_none_rounded, title: 'Уведомления', onTap: () => go('/notifications')),
                item(icon: Icons.location_on_outlined, title: 'Город', subtitle: state.city.isEmpty ? 'Не выбран' : state.city, onTap: () {
                  Navigator.of(context).pop();
                  showRegionSheet(context);
                }),
                item(icon: Icons.palette_outlined, title: 'Цветовая тема', subtitle: state.theme.label, onTap: () {
                  Navigator.of(context).pop();
                  showThemeSheet(context);
                }),
                item(icon: Icons.animation_outlined, title: 'Анимации', subtitle: state.tabMotion.label, onTap: () {
                  Navigator.of(context).pop();
                  showMotionSheet(context);
                }),
                item(icon: Icons.sell_outlined, title: 'Тарифы и продвижение', onTap: () => go('/pricing')),
                item(icon: Icons.support_agent_rounded, title: 'Поддержка', onTap: () => go('/contacts')),
                Divider(height: 1, color: c.outline.withValues(alpha: 0.4)),
                item(
                  icon: Icons.logout_rounded,
                  iconColor: c.error,
                  title: 'Выйти',
                  trailing: const SizedBox.shrink(),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await context.read<AppState>().signOut();
                    if (context.mounted) showOkiToast(context, 'Вы вышли из аккаунта');
                  },
                ),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Личный кабинет', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
                      const SizedBox(height: 4),
                      Text('Войдите, чтобы публиковать объявления, общаться и сохранять избранное.', style: TextStyle(fontSize: 13, color: c.muted, height: 1.4)),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => go('/signin'),
                        child: const Text('Войти'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => go('/signup'),
                        child: const Text('Зарегистрироваться'),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.outline.withValues(alpha: 0.4)),
                item(icon: Icons.location_on_outlined, title: 'Город', subtitle: state.city.isEmpty ? 'Не выбран' : state.city, onTap: () {
                  Navigator.of(context).pop();
                  showRegionSheet(context);
                }),
                item(icon: Icons.palette_outlined, title: 'Цветовая тема', subtitle: state.theme.label, onTap: () {
                  Navigator.of(context).pop();
                  showThemeSheet(context);
                }),
                item(icon: Icons.animation_outlined, title: 'Анимации', subtitle: state.tabMotion.label, onTap: () {
                  Navigator.of(context).pop();
                  showMotionSheet(context);
                }),
                item(icon: Icons.sell_outlined, title: 'Тарифы и продвижение', onTap: () => go('/pricing')),
                item(icon: Icons.storefront_outlined, title: 'Магазины', onTap: () => go('/stores')),
                item(icon: Icons.support_agent_rounded, title: 'Поддержка', onTap: () => go('/contacts')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Выбор цветовой темы (light / graphite / slate) — `ok-theme-options`.
Future<void> showThemeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final c = ctx.oki;
      final state = ctx.watch<AppState>();
      return Container(
        decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4)))),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.palette_outlined, color: c.primary, size: 22),
                    const SizedBox(width: 9),
                    Text('Цветовая тема', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Оформление применится ко всем экранам OkiOk.', style: TextStyle(fontSize: 12.5, color: c.muted)),
                const SizedBox(height: 14),
                for (final variant in ThemeVariant.values) ...[
                  _ThemeOption(
                    variant: variant,
                    selected: state.theme == variant,
                    onTap: () => state.setTheme(variant),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Выбор анимационных вариантов (вкладки и реакция «Нравится»).
/// Варианты применяются сразу и сохраняются между запусками.
Future<void> showMotionSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.oki;
      final state = ctx.watch<AppState>();
      return Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4)))),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(Icons.animation_outlined, color: c.primary, size: 22),
                          const SizedBox(width: 9),
                          Text('Анимации', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('Живой предпросмотр и выбор вариантов для вкладок и лайков.', style: TextStyle(fontSize: 12.5, color: c.muted)),
                      const SizedBox(height: 14),
                      _MotionPreview(),
                      const SizedBox(height: 16),
                      Text('Анимация вкладок', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.text)),
                      const SizedBox(height: 8),
                      for (final variant in OkiTabMotionVariant.values) ...[
                        _MotionOption(
                          label: variant.label,
                          description: variant.description,
                          selected: state.tabMotion == variant,
                          onTap: () => state.setTabMotion(variant),
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 8),
                      Text('Реакция «Нравится»', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.text)),
                      const SizedBox(height: 8),
                      for (final variant in OkiLikeMotionVariant.values) ...[
                        _MotionOption(
                          label: variant.label,
                          description: variant.description,
                          selected: state.likeMotion == variant,
                          onTap: () => state.setLikeMotion(variant),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),
        ),
      );
    },
  );
}

/// Живой предпросмотр выбранных вариантов анимации.
class _MotionPreview extends StatefulWidget {
  const _MotionPreview();

  @override
  State<_MotionPreview> createState() => _MotionPreviewState();
}

class _MotionPreviewState extends State<_MotionPreview> {
  String _tab = 'foryou';
  bool _liked = false;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Предпросмотр', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.muted)),
          const SizedBox(height: 10),
          OkiSegmentedTabs(
            tabs: const [
              OkiMotionTab('foryou', 'Для вас', icon: Icons.play_arrow_rounded),
              OkiMotionTab('following', 'Подписки', icon: Icons.people_rounded),
            ],
            value: _tab,
            onChanged: (v) => setState(() => _tab = v),
            variant: state.tabMotion,
            height: 44,
          ),
          const SizedBox(height: 14),
          Center(
            child: OkiLikeReaction(
              liked: _liked,
              variant: state.likeMotion,
              child: InkWell(
                onTap: () => setState(() => _liked = !_liked),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 240),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                    color: _liked ? c.error.withValues(alpha: 0.12) : c.low,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _liked ? c.error : c.outline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        size: 20,
                        color: _liked ? c.error : c.muted,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _liked ? 'Нравится' : 'Нажмите на сердечко',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _liked ? c.error : c.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MotionOption extends StatelessWidget {
  const _MotionOption({
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Material(
      color: selected ? c.primaryContainer : c.low,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? c.primary : c.outline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                    const SizedBox(height: 2),
                    Text(description, style: TextStyle(fontSize: 11.5, color: c.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                size: 19,
                color: selected ? c.primary : c.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({required this.variant, required this.selected, required this.onTap});

  final ThemeVariant variant;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final desc = switch (variant) {
      ThemeVariant.light => 'Светлая тема OkiOk',
      ThemeVariant.graphite => 'Тёмная тема · графит',
    };
    final swatchBg = switch (variant) {
      ThemeVariant.light => const Color(0xFFF9F9FF),
      ThemeVariant.graphite => const Color(0xFF14161A),
    };
    final bar1 = switch (variant) {
      ThemeVariant.light => const Color(0xFFD6E3FF),
      ThemeVariant.graphite => const Color(0xFF2C3D56),
    };
    final bar2 = switch (variant) {
      ThemeVariant.light => const Color(0xFF415F91),
      ThemeVariant.graphite => const Color(0xFFB3CCF5),
    };
    return Material(
      color: selected ? c.primaryContainer : c.low,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? c.primary : c.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 66),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 68,
                height: 47,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: swatchBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF7D889D).withValues(alpha: 0.38)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(width: 15, height: 20, decoration: BoxDecoration(color: bar1, borderRadius: BorderRadius.circular(4))),
                    const SizedBox(width: 4),
                    Container(width: 15, height: 13, decoration: BoxDecoration(color: bar2, borderRadius: BorderRadius.circular(4))),
                  ],
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(variant.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: selected ? c.onContainer : c.text)),
                    const SizedBox(height: 3),
                    Text(desc, style: TextStyle(fontSize: 12, color: selected ? c.onContainer.withValues(alpha: 0.75) : c.muted)),
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, color: c.primary, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// Выбор региона/города (`.ok-region-options`).
Future<void> showRegionSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _RegionSheet(),
  );
}

class _RegionSheet extends StatefulWidget {
  const _RegionSheet();

  @override
  State<_RegionSheet> createState() => _RegionSheetState();
}

class _RegionSheetState extends State<_RegionSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    // Только города, которые реально есть в базе (`/geography`).
    final cities = state.cities.where((city) => city.toLowerCase().contains(_query.trim().toLowerCase())).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.72,
        decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                child: Row(
                  children: [
                    Icon(Icons.location_on_outlined, color: c.primary, size: 22),
                    const SizedBox(width: 8),
                    Text('Выберите город', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Найти город',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 44),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  children: [
                    for (final city in cities)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          state.setCity(city);
                          Navigator.of(context).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                          decoration: BoxDecoration(
                            color: state.city == city ? c.primaryContainer : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  city,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: state.city == city ? FontWeight.w700 : FontWeight.w400,
                                    color: state.city == city ? c.onContainer : c.text,
                                  ),
                                ),
                              ),
                              if (state.city == city) Icon(Icons.check_rounded, size: 19, color: c.primary),
                            ],
                          ),
                        ),
                      ),
                    if (cities.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(child: Text('Город не найден', style: TextStyle(color: c.muted))),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
