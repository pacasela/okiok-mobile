import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/listing_card.dart';
import '../widgets/reviews_section.dart';

/// Витрина продавца (`StorePage.tsx`, `/store/:userId`): шапка с аватаром,
/// городом и датой регистрации, отзывы и сетка активных объявлений.
class StorePage extends StatefulWidget {
  const StorePage({super.key, required this.userId});

  final String userId;

  @override
  State<StorePage> createState() => _StorePageState();
}

class _StorePageState extends State<StorePage> {
  Map<String, dynamic>? _profile;
  bool _subscribed = false;
  int _subscribers = 0;
  bool _followBusy = false;
  bool _profileLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_profileLoaded) return;
    _profileLoaded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProfile());
  }

  Future<void> _loadProfile() async {
    try {
      final map = await context.read<AppState>().api.fetchProfile(widget.userId);
      final p = map['profile'] is Map ? Map<String, dynamic>.from(map['profile'] as Map) : map;
      if (!mounted || p['id'] == null) return;
      setState(() {
        _profile = p;
        _subscribed = p['subscribed'] == true;
        _subscribers = asInt(p['subscribers_count']);
      });
    } catch (_) {
      // Профиль может быть недоступен (неверный id) — показываем витрину
      // по локальным объявлениям, как раньше.
    }
  }

  Future<void> _toggleFollow() async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      Navigator.of(context).pushNamed('/signin', arguments: {'next': '/store/${widget.userId}'});
      return;
    }
    if (state.user?.id == widget.userId || _followBusy) return;
    setState(() => _followBusy = true);
    try {
      final api = state.api;
      final next = !_subscribed;
      final res = next
          ? await api.subscribeUser(widget.userId)
          : await api.unsubscribeUser(widget.userId);
      if (!mounted) return;
      setState(() {
        _subscribed = res['subscribed'] == true;
        _subscribers = asInt(res['subscribers_count']);
      });
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final userId = widget.userId;
    final p = _profile;

    Company? company;
    final candidates = List<Company>.of(state.companies);
    final byId = state.companyBySlug(userId);
    if (byId != null) candidates.add(byId);
    for (final x in candidates) {
      if (x.id == userId || x.userId == userId) {
        company = x;
        break;
      }
    }
    final listings = state.listings
        .where((l) => l.userId == userId || (company != null && l.companyId == company.id))
        .toList();
    final first = listings.isNotEmpty ? listings.first : null;

    if (p == null && company == null && listings.isEmpty) {
      return AppShell(
        activePath: '/stores',
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(OkiMetrics.pagePadding),
            child: OkiEmptyState(
              icon: Icons.storefront_rounded,
              title: 'Магазин не найден',
              message: 'Возможно, продавец удалил профиль.',
              actionLabel: 'На главную',
              onAction: () => Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => r.isFirst),
            ),
          ),
        ),
      );
    }

    final name = (nonEmpty(p?['business_name'])) ??
        company?.name ?? first?.sellerName ?? nonEmpty(p?['name']) ?? 'Продавец';
    final description = nonEmpty(p?['business_description']) ?? company?.description ?? '';
    final logo = nonEmpty(p?['business_logo']) ?? company?.logo;
    final isBusiness = p?['role'] == 'business' || company != null || first?.companyId != null;
    final since = nonEmpty(p?['created_at']) ?? company?.createdAt ?? first?.createdAt;
    final city = first?.city.isNotEmpty == true ? first!.city : (company?.address ?? 'Россия');
    final isSelf = state.user != null && state.user!.id == userId;

    Future<void> contactSeller() async {
      if (!state.isLoggedIn) {
        Navigator.of(context).pushNamed('/signin', arguments: {'next': '/store/$userId'});
        return;
      }
      if (isSelf) {
        showOkiToast(context, 'Нельзя написать самому себе', error: true);
        return;
      }
      if (first == null) {
        showOkiToast(context, 'У продавца нет объявлений для начала чата', error: true);
        return;
      }
      try {
        final id = await state.startConversation(first);
        if (!context.mounted) return;
        Navigator.of(context).pushNamed('/messages/$id');
      } catch (e) {
        if (!context.mounted) return;
        showOkiToast(context, errorMessage(e), error: true);
      }
    }

    return AppShell(
      activePath: '/stores',
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 14, OkiMetrics.pagePadding, 0),
            sliver: SliverList.list(
              children: [
          Row(
            children: [
              InkWell(
                onTap: () => Navigator.of(context).pushNamed('/stores'),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('Магазины', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                ),
              ),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.chevron_right_rounded, size: 16, color: c.muted)),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.muted))),
            ],
          ),
          const SizedBox(height: 12),
          // Шапка продавца
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  child: logo != null && logo.isNotEmpty
                      ? OkiImage(url: logo, fallbackColor: c.primaryContainer, icon: Icons.storefront_rounded, iconSize: 28)
                      : Text(initialsOf(name), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: c.onContainer)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.7, height: 1.15, color: c.text)),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(description, style: TextStyle(fontSize: 13.5, height: 1.55, color: c.muted)),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 5,
                        children: [
                          if (isBusiness) _meta(c, Icons.storefront_rounded, 'Бизнес-аккаунт'),
                          if (since != null) _meta(c, Icons.calendar_today_outlined, 'На сайте с ${formatDate(since)}'),
                          _meta(c, Icons.location_on_outlined, city),
                          if (p != null)
                            _meta(c, Icons.people_outline_rounded, '$_subscribers ${plural(_subscribers, 'подписчик', 'подписчика', 'подписчиков')}'),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!isSelf) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _followBusy ? null : _toggleFollow,
                    icon: Icon(_subscribed ? Icons.check_rounded : Icons.person_add_outlined, size: 18),
                    label: Text(_subscribed ? 'Вы подписаны' : 'Подписаться'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: contactSeller,
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                    label: const Text('Написать'),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 22),
          OkiReviewsSection(targetType: 'user', targetId: userId),
          const SizedBox(height: 22),
          OkiSectionHeading(title: 'Товары магазина${listings.isNotEmpty ? ' (${listings.length})' : ''}'),
          const SizedBox(height: 12),
          if (listings.isEmpty)
            OkiEmptyState(
              icon: Icons.storefront_rounded,
              title: 'Объявлений пока нет',
              message: 'В магазине нет активных товаров.',
            )
              ],
            ),
          ),
          if (listings.isNotEmpty)
            SliverListingGrid(
              listings: listings,
              padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 0),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }
  Widget _meta(OkiColors c, IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: c.muted),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 12.5, color: c.muted)),
      ],
    );
  }
}
