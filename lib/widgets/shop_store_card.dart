import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Карточка магазина (`.ok-shop-showcase` из `ShopStoreCard.tsx`):
/// баннер 92px (mobile carousel), логотип-плитка поверх, название,
/// категория · рейтинг, круглая CTA-стрелка, бейджи «Проверен»/VIP.
class ShopStoreCard extends StatelessWidget {
  const ShopStoreCard({super.key, required this.company, this.layout = 'carousel'});

  final Company company;

  /// `carousel` / `pair` / `single`.
  final String layout;

  double get _bannerHeight {
    switch (layout) {
      case 'single':
        return 150;
      case 'pair':
        return 120;
      default:
        return 92;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final bannerH = _bannerHeight;
    final logoSize = layout == 'single' ? 60.0 : 52.0;

    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: company.isPremium ? const Color(0xFFE0A100).withValues(alpha: 0.55) : c.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pushNamed('/company/${company.slug}'),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Баннер
                SizedBox(
                  height: bannerH,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [c.low, c.container],
                          ),
                        ),
                        child: company.coverImage != null && company.coverImage!.isNotEmpty
                            ? OkiImage(url: company.coverImage, fallbackColor: c.container, icon: Icons.storefront_outlined)
                            : CustomPaint(painter: _PatternPainter(c.primary.withValues(alpha: 0.15))),
                      ),
                      if (company.coverImage != null && company.coverImage!.isNotEmpty)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.black.withValues(alpha: 0.04), Colors.black.withValues(alpha: 0.28)],
                            ),
                          ),
                        ),
                      if (company.coverImage == null || company.coverImage!.isEmpty)
                        Center(
                          child: Icon(Icons.storefront_outlined, size: 36, color: c.primary.withValues(alpha: 0.7)),
                        ),
                      // Бейджи
                      Positioned(
                        top: 10,
                        left: 10,
                        right: 10,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (company.isVerified)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: c.surface.withValues(alpha: 0.86),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: c.outline.withValues(alpha: 0.7)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.verified_rounded, size: 12, color: c.primary),
                                    const SizedBox(width: 4),
                                    Text('Проверен', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.text, height: 1)),
                                  ],
                                ),
                              ),
                            if (company.isPremium)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [Color(0xFFF7C948), Color(0xFFE0A100)]),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.star_rounded, size: 12, color: Color(0xFF2C2100)),
                                    SizedBox(width: 3),
                                    Text('VIP', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF2C2100), height: 1)),
                                  ],
                                ),
                              ),
                            if (company.isPromoted)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: c.warningBg,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: c.warning.withValues(alpha: 0.4)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.campaign_rounded, size: 12, color: c.warning),
                                    const SizedBox(width: 3),
                                    Text('Реклама', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: c.warning, height: 1)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Тело
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 32, 14, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              company.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: layout == 'single' ? 19 : 16, fontWeight: FontWeight.w700, letterSpacing: -0.3, height: 1.2, color: c.text),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              [
                                if (company.category.isNotEmpty) company.category,
                                if (company.rating > 0) '★ ${company.rating.toStringAsFixed(1)}',
                                if (company.listingCount > 0) formatCount(company.listingCount, 'товар', 'товара', 'товаров'),
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: c.muted, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
                        alignment: Alignment.center,
                        child: Icon(Icons.arrow_forward_rounded, size: 18, color: c.onContainer),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // Логотип
            Positioned(
              left: 14,
              top: bannerH - logoSize * 0.62,
              child: Container(
                width: logoSize,
                height: logoSize,
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: company.isPremium ? const Color(0xFFF7C948) : c.card, width: 3),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: c.isDark ? 0.3 : 0.12), blurRadius: 14, offset: const Offset(0, 5))],
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: company.logo != null && company.logo!.isNotEmpty
                    ? OkiImage(url: company.logo, icon: Icons.storefront_outlined, iconSize: 22)
                    : Text(
                        initialsOf(company.name),
                        style: TextStyle(fontSize: logoSize * 0.34, fontWeight: FontWeight.w800, color: c.onContainer),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    canvas.drawCircle(Offset(size.width * 0.22, size.height * 0.32), size.height * 0.3, p);
    canvas.drawCircle(Offset(size.width * 0.8, size.height * 0.25), size.height * 0.22, p);
    canvas.drawCircle(Offset(size.width * 0.68, size.height * 0.85), size.height * 0.34, p);
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) => oldDelegate.color != color;
}

class ShopStoreCardSkeleton extends StatelessWidget {
  const ShopStoreCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Skeleton(height: 92, radius: 0),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 34, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Skeleton(width: 100, height: 14),
                SizedBox(height: 8),
                Skeleton(width: 140, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
