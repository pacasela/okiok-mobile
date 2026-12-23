import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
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

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final rootCats = state.rootCategories;
    final companies = state.companies;
    final featured = state.featured;
    final fresh = state.filterListings(sort: _sort);
    final loading = state.loadingHome && state.listings.isEmpty;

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

              // ── ОШИБКА ЗАГРУЗКИ (API недоступен) ──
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

              // ── КАТАЛОГ ──
              OkiSectionHeading(
                title: 'Каталог',
                actionLabel: 'Все категории',
                onAction: () => Navigator.of(context).pushNamed('/catalog'),
              ),
              const SizedBox(height: 13),
              if (rootCats.isEmpty && loading)
                const CategoryGridSkeleton()
              else
                CategoryGrid(categories: rootCats, limit: 8),

              // ── МАГАЗИНЫ (ШОПЫ) ──
              if (companies.isNotEmpty) ...[
                const SizedBox(height: 25),
                OkiSectionHeading(
                  title: 'Шопы',
                  actionLabel: 'Все магазины',
                  onAction: () => Navigator.of(context).pushNamed('/stores'),
                ),
                const SizedBox(height: 13),
                _ShopsCarousel(companies: companies),
              ],

              // ── VIP ──
              if (featured.isNotEmpty) ...[
                const SizedBox(height: 24),
                OkiSectionHeading(
                  title: 'VIP-объявления',
                  icon: Icons.star_rounded,
                  actionLabel: 'Смотреть все',
                  onAction: () => Navigator.of(context).pushNamed('/search', arguments: {'featured': true, 'title': 'VIP-объявления'}),
                ),
                const SizedBox(height: 13),
                VipListingRow(listings: featured),
              ],

              // ── НОВЫЕ ОБЪЯВЛЕНИЯ ──
              const SizedBox(height: 24),
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Новые объявления',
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
            ],
          ),
        ),
      ),
    );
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
