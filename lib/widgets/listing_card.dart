import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Карточка объявления — перенос `src/components/ListingCard.tsx`.
/// Фото 1.47:1, бейджи слева сверху, сердечко справа, цена 18px, заголовок в
/// 2 строки, факты, «Компания», город и время.
///
/// Высота карточки зависит от содержимого, а внутри ряда карточки
/// выравниваются по самой высокой (см. `ListingGrid`/`VipListingRow`):
/// пустого зарезервированного места под отсутствующие факты или магазин нет.
class ListingCard extends StatelessWidget {
  const ListingCard({super.key, required this.listing});

  final Listing listing;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final isFav = context.select<AppState, bool>((s) => s.isFavorite(listing.id));
    final facts = listing.displayFacts;
    final hasCompany = listing.companySlug != null && listing.companySlug!.isNotEmpty;
    final price = listing.type == 'auction' && listing.price <= 0 ? formatPrice(0, listing.currency) : formatPrice(listing.price, listing.currency);
    final highlighted = listing.isHighlighted;
    final vip = listing.isFeatured;
    // Бейдж «ВЫДЕЛЕНО» убран: выделение остаётся цветом карточки.
    final badges = <ListingBadge>[
      if (listing.badge != null) listing.badge!,
    ];

    final card = Material(
      // Платное «Выделение цветом» красит всю карточку, а не только бейдж.
      color: highlighted
          ? Color.alphaBlend(c.warningBg.withValues(alpha: c.isDark ? 0.45 : 0.7), c.card)
          : c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OkiMetrics.cardRadius),
        side: BorderSide(
          color: highlighted ? c.warning.withValues(alpha: 0.55) : c.outline,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pushNamed(listing.href),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Фото
                AspectRatio(
                  aspectRatio: 1.47,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: c.container,
                        child: listing.images.isNotEmpty
                            ? Hero(
                                tag: 'listing-photo-${listing.id}',
                                child: OkiImage(
                                  url: listing.images.first,
                                  icon: Icons.image_not_supported_outlined,
                                  iconSize: 28,
                                ),
                              )
                            : OkiImage(
                                url: null,
                                icon: Icons.image_not_supported_outlined,
                                iconSize: 28,
                              ),
                      ),
                      if (badges.isNotEmpty)
                        Positioned(
                          top: 7,
                          left: 7,
                          right: 44,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < badges.length; i++) ...[
                                if (i > 0) const SizedBox(height: 4),
                                _CardBadge(badge: badges[i], c: c),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                // Контент
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Flexible(
                            child: Text(
                              price,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.45, height: 1.2, color: c.text),
                            ),
                          ),
                          if (listing.oldPrice != null && listing.oldPrice! > listing.price) ...[
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                formatPrice(listing.oldPrice!, listing.currency),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.4,
                                  color: c.muted,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        listing.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.35, color: c.text),
                      ),
                      if (facts.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final f in facts)
                              Container(
                                constraints: const BoxConstraints(maxWidth: 120),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(8)),
                                child: Text(
                                  f.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 10.5, height: 1.3, color: c.muted),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          if (listing.companyId != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: c.primaryContainer.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Компания',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, height: 1.3, color: c.onContainer),
                              ),
                            ),
                          if (listing.city.isNotEmpty) ...[
                            if (listing.companyId != null) const SizedBox(width: 4),
                            Icon(Icons.location_on_outlined, size: 12, color: c.muted),
                            const SizedBox(width: 2),
                            Flexible(
                              child: Text(
                                listing.city,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10, color: c.muted),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              formatDate(listing.createdAt),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: c.muted),
                            ),
                          ),
                        ],
                      ),
                      if (hasCompany) ...[
                        const SizedBox(height: 6),
                        _shopLink(context, c),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            // Сердечко избранного
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: c.card,
                shape: const CircleBorder(),
                elevation: c.isDark ? 0 : 1,
                shadowColor: Colors.black.withValues(alpha: 0.18),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _toggleFavorite(context),
                  child: SizedBox(
                    width: 29,
                    height: 29,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                      child: Icon(
                        isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        key: ValueKey<bool>(isFav),
                        size: 18,
                        color: isFav ? c.primary : c.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    // VIP: мягкое свечение вокруг карточки (без анимации и пульсации).
    if (!vip) return card;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(OkiMetrics.cardRadius),
        boxShadow: [
          BoxShadow(
            // У выделенных карточка янтарная — и тень в тон, а не синяя.
            color: (highlighted ? c.warning : c.primary)
                .withValues(alpha: c.isDark ? 0.34 : 0.22),
            blurRadius: 18,
            spreadRadius: -2,
            offset: const Offset(0, 8),
          ),
          if (!c.isDark)
            BoxShadow(
              // Нейтральная тень для глубины: на светлом фоне цветная
              // «светится» хуже, чем выглядит объёмная тень.
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
        ],
      ),
      child: card,
    );
  }

  Widget _shopLink(BuildContext context, OkiColors c) {
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.of(context).pushNamed('/company/${listing.companySlug}'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.primary.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.storefront_outlined, size: 13, color: c.onContainer),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  listing.companyName ?? 'Магазин',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.onContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleFavorite(BuildContext context) {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      showOkiToast(context, 'Войдите, чтобы добавлять объявления в избранное');
      Navigator.of(context).pushNamed('/signin');
      return;
    }
    HapticFeedback.selectionClick();
    state.toggleFavorite(listing.id);
  }
}

/// Бейдж карточки со своим цветом для каждого типа услуги.
class _CardBadge extends StatelessWidget {
  const _CardBadge({required this.badge, required this.c});

  final ListingBadge badge;
  final OkiColors c;

  @override
  Widget build(BuildContext context) {
    late final Color bg;
    late final Color fg;
    switch (badge) {
      case ListingBadge.urgent:
        bg = c.errorBg;
        fg = c.error;
        break;
      case ListingBadge.vip:
        bg = c.primaryContainer;
        fg = c.onContainer;
        break;
      case ListingBadge.fresh:
        bg = c.successBg;
        fg = c.success;
        break;
      case ListingBadge.trade:
        bg = c.container;
        fg = c.muted;
        break;
      case ListingBadge.auction:
        bg = c.primaryContainer;
        fg = c.onContainer;
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(
        badge.label,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, height: 1.2, color: fg, letterSpacing: 0.1),
      ),
    );
  }
}

/// Скелетон карточки объявления (`ListingCardSkeleton`).
class ListingCardSkeleton extends StatelessWidget {
  const ListingCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(OkiMetrics.cardRadius),
        border: Border.all(color: c.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AspectRatio(aspectRatio: 1.47, child: Skeleton(height: double.infinity, radius: 0)),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Skeleton(width: 84, height: 18),
                SizedBox(height: 8),
                Skeleton(width: 130, height: 12),
                SizedBox(height: 6),
                Skeleton(width: 96, height: 12),
                SizedBox(height: 10),
                Skeleton(width: 110, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Сетка объявлений: 2 колонки на мобильных (gap 12px), как `.ok-listing-grid`.
class ListingGrid extends StatelessWidget {
  const ListingGrid({super.key, required this.listings, this.shrinkWrap = true, this.physics, this.padding = EdgeInsets.zero});

  final List<Listing> listings;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        const gap = OkiMetrics.gridGap;
        final itemWidth = (w - gap) / 2;
        return SingleChildScrollView(
          padding: padding,
          physics: physics ?? (shrinkWrap ? const NeverScrollableScrollPhysics() : null),
          child: Column(
            children: [
              for (var i = 0; i < listings.length; i += 2) ...[
                if (i > 0) const SizedBox(height: gap),
                // Карточки одного ряда всегда одной высоты, но ряд не
                // растягивается под «самый богатый» контент во всей сетке.
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: itemWidth, child: ListingCard(listing: listings[i])),
                      if (i + 1 < listings.length) ...[
                        const SizedBox(width: gap),
                        SizedBox(width: itemWidth, child: ListingCard(listing: listings[i + 1])),
                      ],
                    ],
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

/// Ленивая сетка объявлений (2 колонки) для `CustomScrollView`:
/// строки строятся только по мере прокрутки, карточки в строке выровнены
/// по высоте. Используется на главной, в поиске и избранном.
class SliverListingGrid extends StatelessWidget {
  const SliverListingGrid({
    super.key,
    required this.listings,
    this.padding = EdgeInsets.zero,
    this.gap = OkiMetrics.gridGap,
  });

  final List<Listing> listings;
  final EdgeInsetsGeometry padding;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: padding,
      sliver: SliverList.builder(
        itemCount: (listings.length + 1) ~/ 2,
        itemBuilder: (context, row) {
          final i = row * 2;
          final hasSecond = i + 1 < listings.length;
          final hasNextRow = i + 2 < listings.length;
          return Padding(
            padding: EdgeInsets.only(bottom: hasNextRow ? gap : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ListingCard(listing: listings[i])),
                  if (hasSecond) ...[
                    SizedBox(width: gap),
                    Expanded(child: ListingCard(listing: listings[i + 1])),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class ListingGridSkeleton extends StatelessWidget {
  const ListingGridSkeleton({super.key, this.count = 6});
  final int count;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - OkiMetrics.gridGap) / 2;
        return Wrap(
          spacing: OkiMetrics.gridGap,
          runSpacing: OkiMetrics.gridGap,
          children: [for (var i = 0; i < count; i++) SizedBox(width: itemWidth, child: const ListingCardSkeleton())],
        );
      },
    );
  }
}

/// Горизонтальная лента VIP-объявлений. Ширина карточки совпадает с сеткой
/// (2 колонки), чтобы VIP-карточка была того же размера, что и обычная.
class VipListingRow extends StatelessWidget {
  const VipListingRow({super.key, required this.listings});

  final List<Listing> listings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - OkiMetrics.gridGap) / 2;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < listings.length; i++) ...[
                  if (i > 0) const SizedBox(width: OkiMetrics.gridGap),
                  SizedBox(width: itemWidth, child: ListingCard(listing: listings[i])),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
