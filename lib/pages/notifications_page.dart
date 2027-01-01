import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Уведомления — перенос `NotificationsPage.tsx`:
/// список карточек с отметкой о прочтении, «Прочитать все» и переходом по ссылке.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<AppState>().ensureNotifications());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// Ленивая догрузка: когда до конца списка осталось меньше ~280 px,
  /// запрашиваем следующую страницу (кнопка «Показать ещё» — запасной путь).
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.maxScrollExtent - pos.pixels > 280) return;
    final state = context.read<AppState>();
    if (!state.notificationsLoaded || !state.notificationsHasMore || state.loadingMoreNotifications) return;
    state.loadMoreNotifications();
  }

  void _open(AppNotification n) {
    final state = context.read<AppState>();
    if (!n.isRead) state.markNotificationRead(n.id);
    final link = n.link;
    if (link == null || link.isEmpty) return;
    if (link.startsWith('/')) {
      Navigator.of(context).pushNamed(link);
    } else {
      showOkiToast(context, 'Ссылка из уведомления: $link');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final items = state.notifications;
    final unread = state.unreadNotificationsCount;
    final hasFooter = state.notificationsHasMore || state.loadingMoreNotifications;
    final sidePadding = const EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding);

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Личный кабинет', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.notifications_none_rounded, size: 24, color: c.text),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text('Уведомления', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    unread > 0 ? '$unread ${plural(unread, 'непрочитанное', 'непрочитанных', 'непрочитанных')}' : 'Все уведомления прочитаны',
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ],
              ),
            ),
            if (unread > 0)
              OutlinedButton.icon(
                onPressed: () {
                  state.markAllNotificationsRead();
                  showOkiToast(context, 'Все уведомления прочитаны');
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: c.primaryContainer,
                  foregroundColor: c.onContainer,
                  side: BorderSide.none,
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                icon: const Icon(Icons.done_all_rounded, size: 16),
                label: const Text('Прочитать все'),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );

    return AppShell(
      activePath: '/notifications',
      child: RefreshIndicator(
        color: c.primary,
        onRefresh: () => context.read<AppState>().refreshNotifications(),
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: sidePadding,
              sliver: SliverToBoxAdapter(child: header),
            ),
            if (!state.notificationsLoaded)
              SliverPadding(
                padding: sidePadding,
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(height: 9),
                        const Skeleton(height: 84, radius: 18),
                      ],
                    ],
                  ),
                ),
              )
            else if (items.isEmpty)
              const SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding),
                sliver: SliverToBoxAdapter(
                  child: OkiEmptyState(
                    icon: Icons.notifications_none_rounded,
                    title: 'Нет уведомлений',
                    message: 'Здесь появятся ответы на объявления, сообщения и новости сервиса.',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: sidePadding,
                sliver: SliverList.builder(
                  itemCount: items.length + (hasFooter ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == items.length) {
                      if (state.loadingMoreNotifications) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: OutlinedButton.icon(
                          onPressed: () => context.read<AppState>().loadMoreNotifications(),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                          icon: const Icon(Icons.expand_more_rounded, size: 18),
                          label: const Text('Показать ещё'),
                        ),
                      );
                    }
                    final n = items[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: _NotifTile(n: n, onTap: () => _open(n)),
                    );
                  },
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }
}

class _NotifTile extends StatelessWidget {
  const _NotifTile({required this.n, required this.onTap});
  final AppNotification n;
  final VoidCallback onTap;

  IconData get _icon {
    switch (n.type) {
      case 'message':
        return Icons.chat_bubble_outline_rounded;
      case 'listing':
        return Icons.sell_outlined;
      case 'wallet':
        return Icons.account_balance_wallet_outlined;
      case 'forum':
        return Icons.forum_outlined;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Material(
      color: n.isRead ? c.card : c.primaryContainer.withValues(alpha: c.isDark ? 0.38 : 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: n.isRead ? c.outline.withValues(alpha: 0.55) : c.primary.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: n.isRead ? c.container : c.primary, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(_icon, size: 19, color: n.isRead ? c.muted : c.onPrimary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            n.title,
                            style: TextStyle(fontSize: 14, fontWeight: n.isRead ? FontWeight.w600 : FontWeight.w800, height: 1.3, color: c.text),
                          ),
                        ),
                        if (!n.isRead)
                          Container(
                            margin: const EdgeInsets.only(left: 8, top: 5),
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                    if (n.body.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(n.body, style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted)),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.schedule_rounded, size: 12, color: c.muted),
                        const SizedBox(width: 4),
                        Text(formatDateTime(n.createdAt), style: TextStyle(fontSize: 11.5, color: c.muted)),
                        const Spacer(),
                        if (n.link != null && n.link!.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Открыть', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.primary)),
                              const SizedBox(width: 2),
                              Icon(Icons.chevron_right_rounded, size: 15, color: c.primary),
                            ],
                          ),
                      ],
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
