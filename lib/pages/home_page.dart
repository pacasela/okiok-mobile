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

const EdgeInsets _pageHPad = EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding);

SliverPadding _paddedSliver(EdgeInsetsGeometry padding, Widget child) =>
    SliverPadding(padding: padding, sliver: SliverToBoxAdapter(child: child));

/// Высота карточки магазина в горизонтальной ленте (`layout: carousel`).
/// Нужна, чтобы ленивый ListView мог задать высоту, не используя дорогой
/// IntrinsicHeight для каждого элемента.
double _shopCarouselCardHeight(BuildContext context) {
  final ts = MediaQuery.textScalerOf(context);
  final textH = ts.scale(16) * 1.2 + 5 + ts.scale(11.5) * 1.3;
  // 92 (баннер) + 32 (верхний отступ тела) + 14 (нижний) + строка текста.
  return 92 + 32 + 14 + (textH > 36 ? textH : 36.0) + 2;
}

/// Главная страница — перенос `HomePage.tsx` (мобильная вёрстка):
/// каталог (4×2 категорий) → магазины (карусель) → VIP → новые объявления.
/// Блок hero «Найдите всё, что нужно» в приложении намеренно убран.
///
/// Вёрстка на слайверах: списки и карусели строятся лениво, без
/// `SingleChildScrollView` + `Column` и без IntrinsicHeight на весь экран.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _sort = 'new';

  // Кэш отсортированной ленты: не копируем и не сортируем 20+ объявлений на
  // каждый rebuild (например, при смене избранного или приходе уведомлений).
  List<Listing>? _sortedRef;
  String? _sortedSort;
  List<Listing> _sortedCache = const [];

  static const _knownTypes = {'categories', 'companies', 'stories', 'premium', 'featured', 'listings'};

  List<Map<String, dynamic>> _modules(Map<String, dynamic> homeConfig) {
    final raw = homeConfig['modules'];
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

  List<Listing> _sortedListings(AppState state, List<Listing> source) {
    if (identical(_sortedRef, source) && _sortedSort == _sort) {
      return _sortedCache;
    }
    final sorted = state.filterListings(sort: _sort, source: source);
    _sortedRef = source;
    _sortedSort = _sort;
    _sortedCache = sorted;
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    // Узкие select вместо watch всего AppState: избранное, география,
    // уведомления и прочие изменения не перестраивают всю главную.
    final state = context.read<AppState>();
    final loadingHome = context.select<AppState, bool>((s) => s.loadingHome);
    final homeError = context.select<AppState, String?>((s) => s.homeError);
    final homeConfig = context.select<AppState, Map<String, dynamic>>((s) => s.homeConfig);
    final rootCategories = context.select<AppState, List<Category>>((s) => s.rootCategories);
    final listings = context.select<AppState, List<Listing>>((s) => s.listings);
    final featured = context.select<AppState, List<Listing>>((s) => s.featured);
    final companies = context.select<AppState, List<Company>>((s) => s.companies);
    final homeShops = context.select<AppState, List<Company>>((s) => s.homeShops);
    final premiumCompanies = context.select<AppState, List<Company>>((s) => s.premiumCompanies);
    final homeHasMore = context.select<AppState, bool>((s) => s.homeHasMore);
    final loadingMoreHome = context.select<AppState, bool>((s) => s.loadingMoreHome);

    final loading = loadingHome && listings.isEmpty && rootCategories.isEmpty;
    final modules = _modules(homeConfig);

    final slivers = <Widget>[
      const SliverToBoxAdapter(child: SizedBox(height: 14)),
      if (homeError != null)
        _paddedSliver(
          const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 18),
          _errorBanner(c, homeError, loadingHome, state),
        ),
      // Рекламный слот home.hero: показывается только при активной кампании,
      // без кампаний не занимает места (обычный hero убран).
      _paddedSliver(
        _pageHPad,
        const AdHeroSlot(fallback: SizedBox.shrink()),
      ),
      for (final m in modules) ..._renderModuleSlivers(
        c,
        state,
        m,
        loading,
        rootCategories: rootCategories,
        listings: listings,
        featured: featured,
        companies: companies,
        homeShops: homeShops,
        premiumCompanies: premiumCompanies,
      ),
      if (homeHasMore || loadingMoreHome)
        _paddedSliver(
          const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 14, OkiMetrics.pagePadding, 0),
          OutlinedButton(
            onPressed: loadingMoreHome ? null : () => context.read<AppState>().loadMoreHome(),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            child: loadingMoreHome
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Показать ещё'),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];

    return AppShell(
      activePath: '/',
      child: RefreshIndicator(
        color: c.primary,
        onRefresh: () => context.read<AppState>().loadHomeData(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: slivers,
        ),
      ),
    );
  }

  Widget _errorBanner(OkiColors c, String error, bool loading, AppState state) {
    return Container(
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
            error,
            style: TextStyle(fontSize: 12.5, height: 1.45, color: c.error),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: loading ? null : () => context.read<AppState>().loadHomeData(),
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
    );
  }

  List<Widget> _renderModuleSlivers(
    OkiColors c,
    AppState state,
    Map<String, dynamic> m,
    bool loading, {
    required List<Category> rootCategories,
    required List<Listing> listings,
    required List<Listing> featured,
    required List<Company> companies,
    required List<Company> homeShops,
    required List<Company> premiumCompanies,
  }) {
    final type = '${m['type'] ?? ''}';
    switch (type) {
      case 'categories':
        return _categoriesSlivers(c, rootCategories, m, loading);
      case 'companies':
      case 'stories':
        return _shopsSlivers(c, state, m, companies, homeShops);
      case 'premium':
        return _premiumSlivers(c, state, m, premiumCompanies);
      case 'featured':
        return _featuredSlivers(c, m, featured);
      case 'listings':
        return _listingsSlivers(c, state, m, loading, listings);
      default:
        return const [];
    }
  }

  List<Widget> _categoriesSlivers(OkiColors c, List<Category> rootCategories, Map<String, dynamic> m, bool loading) {
    final title = _cfgStr(m, 'sectionTitle', 'Каталог');
    final showAll = _cfgBool(m, 'showAllLink', true);
    final allText = _cfgStr(m, 'allLinkText', 'Все категории');
    final limit = _cfgInt(m, 'maxItems', 8);
    return [
      _paddedSliver(
        _pageHPad,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OkiSectionHeading(
              title: title,
              actionLabel: showAll ? allText : null,
              onAction: showAll ? () => Navigator.of(context).pushNamed('/catalog') : null,
            ),
            const SizedBox(height: 13),
            if (rootCategories.isEmpty && loading)
              const CategoryGridSkeleton()
            else
              CategoryGrid(categories: rootCategories, limit: limit),
            const SizedBox(height: 24),
            const AdAfterCategoriesSlot(),
          ],
        ),
      ),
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

  List<Widget> _shopsSlivers(OkiColors c, AppState state, Map<String, dynamic> m, List<Company> companies, List<Company> homeShops) {
    final shops = homeShops.isNotEmpty ? homeShops : companies;
    if (shops.isEmpty) return const [];
    final title = _cfgStr(m, 'sectionTitle', 'Шопы');
    return [
      _paddedSliver(
        _pageHPad,
        OkiSectionHeading(
          title: title,
          actionLabel: 'Все магазины',
          onAction: () => Navigator.of(context).pushNamed('/stores'),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 13)),
      SliverToBoxAdapter(
        child: ListenableBuilder(
          listenable: state.ads,
          builder: (context, _) => _ShopsCarousel(companies: _decoratePromoted(state.ads, shops)),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }

  List<Widget> _premiumSlivers(OkiColors c, AppState state, Map<String, dynamic> m, List<Company> premiumCompanies) {
    if (premiumCompanies.isEmpty) return const [];
    final title = _cfgStr(m, 'sectionTitle', 'Премиум-магазины');
    return [
      _paddedSliver(
        _pageHPad,
        OkiSectionHeading(title: title, icon: Icons.workspace_premium_rounded),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 13)),
      SliverToBoxAdapter(
        child: ListenableBuilder(
          listenable: state.ads,
          builder: (context, _) {
            final premium = premiumCompanies
                .map((x) => state.ads.promotionFor(companyId: x.id, ownerUserId: x.userId) != null ? x.copyWith(isPromoted: true) : x)
                .toList();
            return _ShopCardsRow(companies: premium);
          },
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }

  List<Widget> _featuredSlivers(OkiColors c, Map<String, dynamic> m, List<Listing> featured) {
    if (featured.isEmpty) return const [];
    final title = _cfgStr(m, 'sectionTitle', 'VIP-объявления');
    return [
      _paddedSliver(
        _pageHPad,
        OkiSectionHeading(
          title: title,
          icon: Icons.star_rounded,
          actionLabel: 'Смотреть все',
          onAction: () => Navigator.of(context).pushNamed('/search', arguments: {'featured': true, 'title': title}),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 13)),
      _paddedSliver(_pageHPad, VipListingRow(listings: featured)),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }

  List<Widget> _listingsSlivers(OkiColors c, AppState state, Map<String, dynamic> m, bool loading, List<Listing> listings) {
    final title = _cfgStr(m, 'sectionTitle', 'Новые объявления');
    final fresh = _sortedListings(state, listings);
    final slivers = <Widget>[
      _paddedSliver(
        _pageHPad,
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
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 13)),
    ];

    if (loading) {
      slivers.add(_paddedSliver(_pageHPad, const ListingGridSkeleton(count: 6)));
      return slivers;
    }
    if (fresh.isEmpty) {
      slivers.add(
        _paddedSliver(
          _pageHPad,
          OkiEmptyState(
            title: 'Пока ничего не нашлось',
            message: 'Попробуйте другой запрос или измените фильтры.',
            actionLabel: 'Показать все объявления',
            onAction: () => Navigator.of(context).pushNamed('/search'),
          ),
        ),
      );
      return slivers;
    }

    // Ленивый список по два объявления в ряд: строятся только видимые строки,
    // но карточки в строке по-прежнему выравниваются по высоте.
    slivers.add(
      SliverPadding(
        padding: _pageHPad,
        sliver: SliverList.builder(
          itemCount: (fresh.length + 1) ~/ 2,
          itemBuilder: (context, row) {
            final i = row * 2;
            final hasSecond = i + 1 < fresh.length;
            final hasNextRow = i + 2 < fresh.length;
            return Padding(
              padding: EdgeInsets.only(bottom: hasNextRow ? OkiMetrics.gridGap : 0),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: ListingCard(listing: fresh[i])),
                    if (hasSecond) ...[
                      const SizedBox(width: OkiMetrics.gridGap),
                      Expanded(child: ListingCard(listing: fresh[i + 1])),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    return slivers;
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
  final ValueNotifier<int> _activeIndex = ValueNotifier<int>(0);
  int _active = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _activeIndex.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _ShopsCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.companies.length != widget.companies.length || widget.companies.length <= 1) {
      _active = 0;
      _activeIndex.value = 0;
    }
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final count = widget.companies.length;
    if (!pos.hasContentDimensions || count <= 1) return;
    final maxExtent = pos.maxScrollExtent;
    final next = maxExtent <= 0
        ? 0
        : ((pos.pixels / maxExtent) * (count - 1)).round().clamp(0, count - 1);
    if (next != _active) {
      _active = next;
      _activeIndex.value = next;
    }
  }

  void _goTo(int index) {
    if (!_scroll.hasClients) return;
    final count = widget.companies.length;
    if (count <= 1) return;
    final max = _scroll.position.maxScrollExtent;
    final target = (index / (count - 1)) * max;
    _scroll.animateTo(target, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final count = widget.companies.length;
    final cardHeight = _shopCarouselCardHeight(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final itemWidth = ((constraints.maxWidth - OkiMetrics.pagePadding * 2 - gap) / 2).clamp(80.0, 420.0);
        return Column(
          children: [
            SizedBox(
              height: cardHeight + 12,
              child: ListView.separated(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 4, OkiMetrics.pagePadding, 8),
                itemCount: count,
                separatorBuilder: (context, index) => const SizedBox(width: gap),
                itemBuilder: (context, index) => SizedBox(
                  width: itemWidth,
                  child: ShopStoreCard(company: widget.companies[index], layout: 'carousel'),
                ),
              ),
            ),
            // Точки-индикаторы перестраиваются через ValueListenableBuilder,
            // а не через setState всей карусели на каждый пиксель скролла.
            if (count > 2)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ValueListenableBuilder<int>(
                  valueListenable: _activeIndex,
                  builder: (context, active, _) => Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < count; i++)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _goTo(i),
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
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Горизонтальная ленивая лента карточек магазинов фиксированной ширины
/// (премиум-магазины, 200 px).
class _ShopCardsRow extends StatelessWidget {
  const _ShopCardsRow({required this.companies});
  final List<Company> companies;

  @override
  Widget build(BuildContext context) {
    final cardHeight = _shopCarouselCardHeight(context);
    return SizedBox(
      height: cardHeight + 12,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 4, OkiMetrics.pagePadding, 8),
        itemCount: companies.length,
        separatorBuilder: (context, index) => const SizedBox(width: 12),
        itemBuilder: (context, index) => SizedBox(
          width: 200,
          child: ShopStoreCard(company: companies[index], layout: 'carousel'),
        ),
      ),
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
