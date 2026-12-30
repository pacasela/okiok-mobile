import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/ads_state.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/ads.dart';
import '../widgets/app_shell.dart';
import '../widgets/category_grid.dart';
import '../widgets/common.dart';
import '../widgets/listing_card.dart';
import '../widgets/shop_store_card.dart';

/// Главная страница — перенос `HomePage.tsx` (мобильная вёрстка):
/// hero → поиск → каталог (4×2 категорий) → магазины (карусель) → VIP → новые объявления.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _sort = 'new';

  static const _knownTypes = {'hero', 'categories', 'companies', 'stories', 'premium', 'featured', 'listings'};

  List<Map<String, dynamic>> _modules(AppState state) {
    final raw = state.homeConfig['modules'];
    final list = <Map<String, dynamic>>[];
    if (raw is List) {
      for (final m in raw) {
        if (m is! Map) continue;
        final map = Map<String, dynamic>.from(m);
        if (map['enabled'] == false) continue;
        final type = '${map['type'] ?? ''}';
        if (!_knownTypes.contains(type)) continue;
        list.add(map);
      }
    }
    if (list.isNotEmpty) {
      list.sort((a, b) {
        final oa = a['order'] is num ? a['order'] as num : 0;
        final ob = b['order'] is num ? b['order'] as num : 0;
        return oa.compareTo(ob);
      });
      return list;
    }
    return const [
      {'id': 'hero', 'type': 'hero', 'enabled': true, 'order': 0, 'settings': <String, dynamic>{}},
      {'id': 'categories', 'type': 'categories', 'enabled': true, 'order': 1, 'settings': <String, dynamic>{}},
      {'id': 'companies', 'type': 'companies', 'enabled': true, 'order': 2, 'settings': <String, dynamic>{}},
      {'id': 'premium', 'type': 'premium', 'enabled': true, 'order': 3, 'settings': <String, dynamic>{}},
      {'id': 'featured', 'type': 'featured', 'enabled': true, 'order': 4, 'settings': <String, dynamic>{}},
      {'id': 'listings', 'type': 'listings', 'enabled': true, 'order': 5, 'settings': <String, dynamic>{}},
    ];
  }

  String _cfgStr(Map<String, dynamic> m, String key, String fallback) {
    final st = m['settings'];
    if (st is Map) {
      final v = st[key];
      if (v != null && '$v'.trim().isNotEmpty) return '$v';
    }
    return fallback;
  }

  bool _cfgBool(Map<String, dynamic> m, String key, bool fallback) {
    final st = m['settings'];
    if (st is Map && st.containsKey(key)) {
      final v = st[key];
      if (v is bool) return v;
      return '$v' != 'false';
    }
    return fallback;
  }

  int _cfgInt(Map<String, dynamic> m, String key, int fallback) {
    final st = m['settings'];
    if (st is Map) {
      final v = st[key];
      final n = v is num ? v.toInt() : int.tryParse('$v');
      if (n != null && n > 0) return n;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final loading = state.loadingHome && state.listings.isEmpty && state.categories.isEmpty;
    final modules = _modules(state);

    return AppShell(
      activePath: '/',
      child: RefreshIndicator(
        color: c.primary,
        onRefresh: () => context.read<AppState>().loadHomeData(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 14),
              if (state.homeError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.errorBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: c.error.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.cloud_off_rounded, size: 19, color: c.error),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Не удалось загрузить данные',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.error),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          state.homeError!,
                          style: TextStyle(fontSize: 12.5, height: 1.45, color: c.error),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: state.loadingHome ? null : () => context.read<AppState>().loadHomeData(),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            foregroundColor: c.error,
                            side: BorderSide(color: c.error.withValues(alpha: 0.45)),
                            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Повторить'),
                        ),
                      ],
                    ),
                  ),
                ),
              for (final m in modules) ..._renderModule(c, state, m, loading),
              if (state.homeHasMore || state.loadingMoreHome) ...[
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: state.loadingMoreHome ? null : () => context.read<AppState>().loadMoreHome(),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  child: state.loadingMoreHome
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Показать ещё'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _renderModule(OkiColors c, AppState state, Map<String, dynamic> m, bool loading) {
    final type = '${m['type'] ?? ''}';
    switch (type) {
      case 'hero':
        return _hero(c, m);
      case 'categories':
        return _categories(c, state, m, loading);
      case 'companies':
      case 'stories':
        return _shops(c, state, m);
      case 'premium':
        return _premium(c, state, m);
      case 'featured':
        return _featured(c, state, m);
      case 'listings':
        return _listings(c, state, m, loading);
      default:
        return const [];
    }
  }

  List<Widget> _hero(OkiColors c, Map<String, dynamic> m) {
    final state = context.read<AppState>();
    final title = _cfgStr(m, 'heroTitle', state.settings.heroTitle);
    final subtitle = _cfgStr(m, 'heroSubtitle', state.settings.heroSubtitle);
    final showCta = _cfgBool(m, 'showCTA', true);
    final showPaid = _cfgBool(m, 'showPaidButton', true);
    final ctaText = _cfgStr(m, 'ctaText', 'Разместить объявление');
    final paidText = _cfgStr(m, 'paidButtonText', 'Платные услуги');
    return [
      AdHeroSlot(
        fallback: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.primary, c.primary.withValues(alpha: 0.72)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.7, height: 1.15, color: c.onPrimary)),
            if (subtitle.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(subtitle, style: TextStyle(fontSize: 13.5, height: 1.45, color: c.onPrimary.withValues(alpha: 0.88))),
            ],
            if (showCta || showPaid) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (showCta)
                    FilledButton(
                      onPressed: () => Navigator.of(context).pushNamed('/create'),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.onPrimary,
                        foregroundColor: c.primary,
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: Text(ctaText, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  if (showPaid)
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pushNamed('/pricing'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.onPrimary,
                        side: BorderSide(color: c.onPrimary.withValues(alpha: 0.55)),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: Text(paidText, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      ),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _categories(OkiColors c, AppState state, Map<String, dynamic> m, bool loading) {
    final title = _cfgStr(m, 'sectionTitle', 'Каталог');
    final showAll = _cfgBool(m, 'showAllLink', true);
    final allText = _cfgStr(m, 'allLinkText', 'Все категории');
    final limit = _cfgInt(m, 'maxItems', 8);
    return [
      OkiSectionHeading(
        title: title,
        actionLabel: showAll ? allText : null,
        onAction: showAll ? () => Navigator.of(context).pushNamed('/catalog') : null,
      ),
      const SizedBox(height: 13),
      if (state.rootCategories.isEmpty && loading)
        const CategoryGridSkeleton()
      else
        CategoryGrid(categories: state.rootCategories, limit: limit),
      const SizedBox(height: 24),
      const AdAfterCategoriesSlot(),
    ];
  }

  /// Порядок магазинов с учётом рекламы (`ads/shops/promoted`): продвигаемые
  /// магазины идут первыми по priority, остальные сохраняют исходный порядок.
  List<Company> _decoratePromoted(AdsController ads, List<Company> base) {
    final indexed = base.asMap().entries.map((e) {
      final promo = ads.promotionFor(companyId: e.value.id, ownerUserId: e.value.userId);
      return (index: e.key, company: e.value, promo: promo);
    }).toList();
    if (indexed.any((x) => x.promo != null)) {
      indexed.sort((a, b) {
        if ((a.promo != null) != (b.promo != null)) return a.promo != null ? -1 : 1;
        if (a.promo != null && b.promo != null) {
          final byPriority = b.promo!.priority.compareTo(a.promo!.priority);
          if (byPriority != 0) return byPriority;
        }
        return a.index.compareTo(b.index);
      });
    }
    return [
      for (final x in indexed)
        if (x.promo != null) x.company.copyWith(isPromoted: true) else x.company,
    ];
  }

  List<Widget> _shops(OkiColors c, AppState state, Map<String, dynamic> m) {
    final shops = state.homeShops.isNotEmpty ? state.homeShops : state.companies;
    if (shops.isEmpty) return const [];
    final title = _cfgStr(m, 'sectionTitle', 'Шопы');
    return [
      OkiSectionHeading(
        title: title,
        actionLabel: 'Все магазины',
        onAction: () => Navigator.of(context).pushNamed('/stores'),
      ),
      const SizedBox(height: 13),
      ListenableBuilder(
        listenable: state.ads,
        builder: (context, _) => _ShopsCarousel(companies: _decoratePromoted(state.ads, shops)),
      ),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _premium(OkiColors c, AppState state, Map<String, dynamic> m) {
    final premium = state.premiumCompanies
        .map((x) => state.ads.promotionFor(companyId: x.id, ownerUserId: x.userId) != null
            ? x.copyWith(isPromoted: true)
            : x)
        .toList();
    if (premium.isEmpty) return const [];
    final title = _cfgStr(m, 'sectionTitle', 'Премиум-магазины');
    return [
      OkiSectionHeading(title: title, icon: Icons.workspace_premium_rounded),
      const SizedBox(height: 13),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.only(bottom: 4),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < premium.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                SizedBox(width: 200, child: ShopStoreCard(company: premium[i], layout: 'carousel')),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _featured(OkiColors c, AppState state, Map<String, dynamic> m) {
    final featured = state.featured;
    if (featured.isEmpty) return const [];
    final title = _cfgStr(m, 'sectionTitle', 'VIP-объявления');
    return [
      OkiSectionHeading(
        title: title,
        icon: Icons.star_rounded,
        actionLabel: 'Смотреть все',
        onAction: () => Navigator.of(context).pushNamed('/search', arguments: {'featured': true, 'title': title}),
      ),
      const SizedBox(height: 13),
      VipListingRow(listings: featured),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _listings(OkiColors c, AppState state, Map<String, dynamic> m, bool loading) {
    final title = _cfgStr(m, 'sectionTitle', 'Новые объявления');
    final fresh = state.filterListings(sort: _sort);
    return [
      SizedBox(
        height: 32,
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.15, color: c.text),
              ),
            ),
            const SizedBox(width: 8),
            _SortButton(value: _sort, onChanged: (v) => setState(() => _sort = v)),
          ],
        ),
      ),
      const SizedBox(height: 13),
      if (loading)
        const ListingGridSkeleton(count: 6)
      else if (fresh.isEmpty)
        OkiEmptyState(
          title: 'Пока ничего не нашлось',
          message: 'Попробуйте другой запрос или измените фильтры.',
          actionLabel: 'Показать все объявления',
          onAction: () => Navigator.of(context).pushNamed('/search'),
        )
      else
        ListingGrid(listings: fresh),
    ];
  }
}

/// Горизонтальная карусель карточек магазинов (на мобильных — по 2 в ряд)
/// с точками-индикаторами, как в мобильной веб-версии.
class _ShopsCarousel extends StatefulWidget {
  const _ShopsCarousel({required this.companies});
  final List<Company> companies;

  @override
  State<_ShopsCarousel> createState() => _ShopsCarouselState();
}

class _ShopsCarouselState extends State<_ShopsCarousel> {
  final ScrollController _scroll = ScrollController();
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (!mounted) return;
      if ((_scroll.offset - _offset).abs() > 1) setState(() => _offset = _scroll.offset);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final count = widget.companies.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final itemWidth = (constraints.maxWidth - gap) / 2;
        final maxExtent = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
        final progress = maxExtent <= 0 ? 0.0 : (_offset / maxExtent).clamp(0.0, 1.0);
        final active = count <= 1 ? 0 : (progress * (count - 1)).round();
        return Column(
          children: [
            SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              // Одинаковая высота карточек магазинов в одном ряду.
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < count; i++) ...[
                      if (i > 0) const SizedBox(width: gap),
                      SizedBox(width: itemWidth, child: ShopStoreCard(company: widget.companies[i], layout: 'carousel')),
                    ],
                  ],
                ),
              ),
            ),
            if (count > 1 && maxExtent > 0) ...[
              const SizedBox(height: 2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < count; i++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        final target = count <= 1 ? 0.0 : (i / (count - 1)) * _scroll.position.maxScrollExtent;
                        _scroll.animateTo(
                          target,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOut,
                        );
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: i == active ? 18 : 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: i == active ? c.primary : c.outline,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  static const _labels = {
    'new': 'Сначала новые',
    'cheap': 'Сначала дешевле',
    'expensive': 'Сначала дороже',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return PopupMenuButton<String>(
      tooltip: 'Сортировка',
      initialValue: value,
      onSelected: onChanged,
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.outline)),
      itemBuilder: (context) => [
        for (final e in _labels.entries)
          PopupMenuItem<String>(
            value: e.key,
            height: 40,
            child: Row(
              children: [
                Expanded(child: Text(e.value, style: TextStyle(fontSize: 13, color: e.key == value ? c.primary : c.text, fontWeight: e.key == value ? FontWeight.w600 : FontWeight.w400))),
                if (e.key == value) Icon(Icons.check_rounded, size: 16, color: c.primary),
              ],
            ),
          ),
      ],
      child: Container(
        height: 31,
        padding: const EdgeInsets.only(left: 9, right: 6),
        decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.outline)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_labels[value] ?? _labels['new']!, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: c.text)),
            const SizedBox(width: 2),
            Icon(Icons.expand_more_rounded, size: 16, color: c.muted),
          ],
        ),
      ),
    );
  }
}
