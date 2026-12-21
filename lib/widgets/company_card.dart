import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Значок проверенной компании (`.ok-verified-inline`).
class VerifiedIcon extends StatelessWidget {
  const VerifiedIcon({super.key, this.size = 15});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.verified_rounded, size: size, color: context.oki.primary);
  }
}

/// Бейдж магазина на обложке (`.ok-store-badge`): VIP / «Рекомендуем» / «Реклама».
class StoreBadge extends StatelessWidget {
  const StoreBadge({super.key, required this.label, required this.icon, this.kind = 'plain'});

  final String label;
  final IconData icon;
  final String kind;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    late final Color bg;
    late final Color fg;
    late final Color border;
    switch (kind) {
      case 'vip':
        bg = const Color(0xFFF2B705);
        fg = const Color(0xFF2C2100);
        border = const Color(0xFFF7C948);
        break;
      case 'promo':
        bg = c.primary;
        fg = c.onPrimary;
        border = c.primary;
        break;
      case 'recommend':
        bg = c.surface.withValues(alpha: 0.88);
        fg = c.primary;
        border = c.outline;
        break;
      case 'verified':
        bg = c.successBg;
        fg = c.success;
        border = c.success.withValues(alpha: 0.3);
        break;
      default:
        bg = c.surface.withValues(alpha: 0.88);
        fg = c.text;
        border = c.outline;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: Border.all(color: border)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: fg),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: fg, height: 1.2)),
        ],
      ),
    );
  }
}

/// Карточка магазина в каталоге (`CompanyCard.tsx`): обложка, бейджи, логотип,
/// метрики, описание и явный переход «Открыть магазин».
class CompanyCard extends StatelessWidget {
  const CompanyCard({super.key, required this.company, this.compact = false});

  final Company company;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final vip = company.isVipMagazine || company.isPremium;
    final hasBadges = vip || company.isRecommended || company.isPromoted;

    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OkiMetrics.cardRadius),
        side: BorderSide(color: c.outline.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pushNamed('/company/${company.slug}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Обложка 2.2:1
            AspectRatio(
              aspectRatio: 2.2,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  OkiImage(url: company.coverImage, fallbackColor: c.container, icon: Icons.storefront_rounded, iconSize: 34),
                  if (hasBadges)
                    Positioned(
                      top: 10,
                      right: 10,
                      left: 10,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          if (vip) const StoreBadge(label: 'VIP', icon: Icons.star_rounded, kind: 'vip'),
                          if (company.isRecommended && !vip)
                            const StoreBadge(label: 'Рекомендуем', icon: Icons.verified_outlined, kind: 'recommend'),
                          if (company.isPromoted) const StoreBadge(label: 'Реклама', icon: Icons.campaign_rounded, kind: 'promo'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            // Тело: логотип + название и метрики
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Transform.translate(
                offset: const Offset(0, -22),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.primaryContainer,
                        border: Border.all(color: c.card, width: 3),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: company.logo != null && company.logo!.isNotEmpty
                          ? OkiImage(url: company.logo, fallbackColor: c.primaryContainer, icon: Icons.storefront_rounded, iconSize: 22)
                          : Text(
                              (company.name.isEmpty ? '?' : company.name[0]).toUpperCase(),
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.onContainer),
                            ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Flexible(
                                  child: Text(
                                    company.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w800, color: c.text),
                                  ),
                                ),
                                if (company.isVerified) const Padding(padding: EdgeInsets.only(left: 4, top: 2), child: VerifiedIcon(size: 14)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 9,
                              runSpacing: 2,
                              children: [
                                _meta(c, Icons.star_rounded, company.rating.toStringAsFixed(1), color: c.text, suffix: company.reviewsCount > 0 ? '(${company.reviewsCount})' : null),
                                if (company.listingCount > 0) _meta(c, Icons.inventory_2_outlined, '${company.listingCount}'),
                                if (!compact && company.subscriberCount > 0) _meta(c, Icons.people_outline_rounded, '${company.subscriberCount}'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!compact && company.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Transform.translate(
                  offset: const Offset(0, -12),
                  child: Text(
                    company.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.55, color: c.muted),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Container(
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.outline.withValues(alpha: 0.8)),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Открыть магазин', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.primary)),
                    const SizedBox(width: 7),
                    Icon(Icons.arrow_forward_rounded, size: 14, color: c.primary),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _meta(OkiColors c, IconData icon, String text, {Color? color, String? suffix}) {
    final tone = color ?? c.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: tone),
        const SizedBox(width: 3),
        Text(
          suffix == null ? text : '$text $suffix',
          style: TextStyle(fontSize: 11.5, color: tone, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

/// Скелетон карточки магазина.
class CompanyCardSkeleton extends StatelessWidget {
  const CompanyCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(OkiMetrics.cardRadius),
        border: Border.all(color: c.outline.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AspectRatio(aspectRatio: 2.2, child: Skeleton(height: double.infinity, radius: 0)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Skeleton(width: 50, height: 50, radius: 25),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [Skeleton(height: 15, width: 120), SizedBox(height: 7), Skeleton(height: 12, width: 80)],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
