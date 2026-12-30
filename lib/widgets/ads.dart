import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_config.dart';
import '../core/push.dart' show okiNavigatorKey;
import '../state/ads_state.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Открывает ссылку рекламной кампании/попапа.
///
/// Внутренние пути (`/product/...`) и ссылки на собственный сайт открываются
/// внутри приложения, внешние `http(s)` — через браузер. Остальные схемы
/// (`javascript:`, `intent:`, `data:` и т.п.) игнорируются.
Future<void> openAdTarget(String raw, {BuildContext? context}) async {
  final target = raw.trim();
  if (target.isEmpty || target.contains('\n') || target.contains('\r')) return;
  final nav = context != null
      ? Navigator.maybeOf(context)
      : okiNavigatorKey.currentState;
  if (target.startsWith('/') && !target.startsWith('//')) {
    if (nav != null) await nav.pushNamed(target);
    return;
  }
  final uri = Uri.tryParse(target);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return;
  final siteHost = AppConfig.siteHost.toLowerCase();
  final host = uri.host.toLowerCase();
  if (siteHost.isNotEmpty && (host == siteHost || host == 'www.$siteHost')) {
    final path = uri.path.isEmpty ? '/' : uri.path;
    final route = uri.hasQuery ? '$path?${uri.query}' : path;
    if (nav != null) await nav.pushNamed(route);
    return;
  }
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Не удалось открыть браузер — реклама не должна ломать приложение.
  }
}

/// Маленький бейдж «Реклама» / «Промо» (`.ad-badge`).
class AdBadge extends StatelessWidget {
  const AdBadge({super.key, this.label = 'Реклама'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.outline.withValues(alpha: 0.8)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.15,
          letterSpacing: 0.2,
          color: c.muted,
        ),
      ),
    );
  }
}

/// Загружает кампании слота и следит за сменой региона/активности модуля.
class _SlotLoader extends StatefulWidget {
  const _SlotLoader({
    required this.slotId,
    required this.builder,
    required this.emptyBuilder,
  });

  final String slotId;
  final Widget Function(
    BuildContext context,
    AdsController ads,
    List<AdCampaign> campaigns,
  )
  builder;
  final WidgetBuilder emptyBuilder;

  @override
  State<_SlotLoader> createState() => _SlotLoaderState();
}

class _SlotLoaderState extends State<_SlotLoader> {
  AdsController? _ads;
  List<AdCampaign> _campaigns = const [];
  bool _loading = true;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ads = context.read<AppState>().ads;
    if (!identical(ads, _ads)) {
      _ads?.removeListener(_onAdsChanged);
      _ads = ads;
      ads.addListener(_onAdsChanged);
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant _SlotLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slotId != widget.slotId) {
      _campaigns = const [];
      _loading = true;
      _load();
    }
  }

  @override
  void dispose() {
    _ads?.removeListener(_onAdsChanged);
    super.dispose();
  }

  void _onAdsChanged() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final ads = _ads;
    if (ads == null) return;
    final gen = ++_generation;
    final list = await ads.campaignsForSlot(widget.slotId);
    if (!mounted || gen != _generation) return;
    final same = _sameIds(list, _campaigns);
    if (same && !_loading) return;
    setState(() {
      _campaigns = list;
      _loading = false;
    });
  }

  bool _sameIds(List<AdCampaign> a, List<AdCampaign> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final ads = _ads;
    if (ads == null || _campaigns.isEmpty) {
      return widget.emptyBuilder(context);
    }
    return widget.builder(context, ads, _campaigns);
  }
}

/// Слот `home.hero`: пока кампаний нет (или они ещё грузятся) показывает
/// обычный hero главной — без мигания пустого блока, как в вебе.
class AdHeroSlot extends StatelessWidget {
  const AdHeroSlot({super.key, required this.fallback});
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    return _SlotLoader(
      slotId: 'hero',
      emptyBuilder: (_) => fallback,
      builder: (context, ads, campaigns) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: AdHeroCarousel(ads: ads, campaigns: campaigns),
      ),
    );
  }
}

/// Карусель hero-баннеров (порт `AdHeroCarousel`).
class AdHeroCarousel extends StatefulWidget {
  const AdHeroCarousel({super.key, required this.ads, required this.campaigns});
  final AdsController ads;
  final List<AdCampaign> campaigns;

  @override
  State<AdHeroCarousel> createState() => _AdHeroCarouselState();
}

class _AdHeroCarouselState extends State<AdHeroCarousel> {
  final PageController _page = PageController();
  final Set<String> _impressed = <String>{};
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _afterFrame(_trackImpression);
    _scheduleTimer();
  }

  @override
  void didUpdateWidget(covariant AdHeroCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.campaigns.length != widget.campaigns.length ||
        List.generate(
          widget.campaigns.length,
          (i) => i,
        ).any((i) => widget.campaigns[i].id != oldWidget.campaigns[i].id);
    if (changed) {
      _index = 0;
      if (_page.hasClients) _page.jumpToPage(0);
      _afterFrame(_trackImpression);
    }
    _scheduleTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback fn) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) fn();
    });
  }

  String _session() => widget.ads.sessionId;

  void _trackImpression() {
    if (widget.campaigns.isEmpty) return;
    final active =
        widget.campaigns[_index.clamp(0, widget.campaigns.length - 1)];
    if (!_impressed.add(active.id)) return;
    widget.ads.trackCampaign(
      eventId: 'imp-hero-${_session()}-${active.id}',
      type: 'impression',
      campaignId: active.id,
      slotId: 'hero',
    );
  }

  void _scheduleTimer() {
    _timer?.cancel();
    _timer = null;
    final list = widget.campaigns;
    if (list.length <= 1) return;
    final current = list[_index.clamp(0, list.length - 1)];
    if (!current.autoRotate) return;
    final ms = current.rotationIntervalMs < 3000
        ? 3000
        : current.rotationIntervalMs;
    _timer = Timer(Duration(milliseconds: ms), () {
      if (!mounted || list.length <= 1) return;
      final next = (_index + 1) % list.length;
      if (_page.hasClients) {
        _page.animateToPage(
          next,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOut,
        );
      } else {
        setState(() => _index = next);
        _scheduleTimer();
        _trackImpression();
      }
    });
  }

  void _goTo(int index) {
    final n = widget.campaigns.length;
    if (n == 0) return;
    final next = ((index % n) + n) % n;
    if (_page.hasClients) {
      _page.animateToPage(
        next,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    } else {
      setState(() => _index = next);
      _scheduleTimer();
      _trackImpression();
    }
  }

  Future<void> _open(BuildContext context, AdCampaign campaign) async {
    if (campaign.targetUrl.isEmpty) return;
    widget.ads.trackCampaign(
      eventId:
          'clk-hero-${_session()}-${campaign.id}-${DateTime.now().millisecondsSinceEpoch}',
      type: 'click',
      campaignId: campaign.id,
      slotId: 'hero',
    );
    await openAdTarget(campaign.targetUrl, context: context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final list = widget.campaigns;
    if (list.isEmpty) return const SizedBox.shrink();
    final showControls = list.length > 1;
    final index = _index.clamp(0, list.length - 1);

    return Container(
      height: 160,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.outline.withValues(alpha: 0.85)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.isDark ? 0.28 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          PageView.builder(
            controller: _page,
            itemCount: list.length,
            onPageChanged: (i) {
              setState(() => _index = i);
              _scheduleTimer();
              _trackImpression();
            },
            itemBuilder: (context, i) => _AdHeroSlide(
              campaign: list[i],
              device: widget.ads.device,
              onTap: () => _open(context, list[i]),
            ),
          ),
          if (showControls)
            Positioned(
              right: 6,
              bottom: 6,
              child: _AdControls(
                count: list.length,
                index: index,
                onPrev: () => _goTo(index - 1),
                onNext: () => _goTo(index + 1),
                onDot: _goTo,
              ),
            ),
        ],
      ),
    );
  }
}

class _AdHeroSlide extends StatelessWidget {
  const _AdHeroSlide({
    required this.campaign,
    required this.device,
    required this.onTap,
  });
  final AdCampaign campaign;
  final String device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final image = campaign.imageFor(device);
    final hasTarget = campaign.targetUrl.isNotEmpty;
    final cta = campaign.ctaOrDefault;

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 55,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const AdBadge(label: 'Реклама'),
                  if (campaign.title.trim().isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      campaign.title.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        height: 1.12,
                        color: c.text,
                      ),
                    ),
                  ],
                  if (campaign.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      campaign.description.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.25,
                        color: c.muted,
                      ),
                    ),
                  ],
                  if (hasTarget && cta.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    SizedBox(
                      height: 28,
                      child: FilledButton(
                        onPressed: onTap,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text(
                          cta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            flex: 45,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: hasTarget ? onTap : null,
              child: OkiImage(
                url: image,
                fallbackColor: c.low,
                icon: Icons.image_outlined,
                iconSize: 26,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Компактные стрелки и точки поверх баннера (`.ad-hero__controls`).
class _AdControls extends StatelessWidget {
  const _AdControls({
    required this.count,
    required this.index,
    required this.onPrev,
    required this.onNext,
    required this.onDot,
  });

  final int count;
  final int index;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final ValueChanged<int> onDot;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.outline.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _arrow(c, '‹', onPrev),
          for (var i = 0; i < count; i++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onDot(i),
              child: Container(
                width: i == index ? 12 : 5,
                height: 5,
                margin: const EdgeInsets.symmetric(
                  horizontal: 2.5,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: i == index
                      ? c.primary
                      : c.muted.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          _arrow(c, '›', onNext),
        ],
      ),
    );
  }

  Widget _arrow(OkiColors c, String glyph, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.surface.withValues(alpha: 0.94),
          shape: BoxShape.circle,
          border: Border.all(color: c.outline.withValues(alpha: 0.7)),
        ),
        child: Text(
          glyph,
          style: TextStyle(
            fontSize: 15,
            height: 1.0,
            fontWeight: FontWeight.w700,
            color: c.text,
          ),
        ),
      ),
    );
  }
}

/// Горизонтальный баннер / карусель слота `home.after_categories`.
class AdAfterCategoriesSlot extends StatelessWidget {
  const AdAfterCategoriesSlot({super.key});

  @override
  Widget build(BuildContext context) {
    return _SlotLoader(
      slotId: 'home_after_categories',
      emptyBuilder: (_) => const SizedBox.shrink(),
      builder: (context, ads, campaigns) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 20),
        child: _AdStripCarousel(
          ads: ads,
          campaigns: campaigns,
          slotId: 'home_after_categories',
          isBanner: false,
        ),
      ),
    );
  }
}

/// Универсальный баннер `category_page` / `listing_page` / `search_results`.
/// Как в вебе, показывает только первую (самую приоритетную) кампанию слота.
class AdBannerBlock extends StatelessWidget {
  const AdBannerBlock({
    super.key,
    required this.slotId,
    this.margin = const EdgeInsets.symmetric(vertical: 12),
  });
  final String slotId;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return _SlotLoader(
      slotId: slotId,
      emptyBuilder: (_) => const SizedBox.shrink(),
      builder: (context, ads, campaigns) => Padding(
        padding: margin,
        child: _AdStripCarousel(
          ads: ads,
          campaigns: campaigns.take(1).toList(),
          slotId: slotId,
          isBanner: true,
        ),
      ),
    );
  }
}

class _AdStripCarousel extends StatefulWidget {
  const _AdStripCarousel({
    required this.ads,
    required this.campaigns,
    required this.slotId,
    required this.isBanner,
  });
  final AdsController ads;
  final List<AdCampaign> campaigns;
  final String slotId;
  final bool isBanner;

  @override
  State<_AdStripCarousel> createState() => _AdStripCarouselState();
}

class _AdStripCarouselState extends State<_AdStripCarousel> {
  final PageController _page = PageController();
  final Set<String> _impressed = <String>{};
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _scheduleTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _trackImpression();
    });
  }

  @override
  void didUpdateWidget(covariant _AdStripCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.campaigns.length != widget.campaigns.length ||
        List.generate(
          widget.campaigns.length,
          (i) => i,
        ).any((i) => widget.campaigns[i].id != oldWidget.campaigns[i].id);
    if (changed) {
      _index = 0;
      if (_page.hasClients) _page.jumpToPage(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _trackImpression();
      });
    }
    _scheduleTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    super.dispose();
  }

  void _trackImpression() {
    if (widget.campaigns.isEmpty) return;
    final active =
        widget.campaigns[_index.clamp(0, widget.campaigns.length - 1)];
    if (!_impressed.add(active.id)) return;
    final session = widget.ads.sessionId;
    if (widget.isBanner) {
      widget.ads.trackCampaign(
        eventId: 'imp-banner-${widget.slotId}-$session-${active.id}',
        type: 'impression',
        campaignId: active.id,
        slotId: widget.slotId,
      );
    } else {
      widget.ads.trackCampaign(
        eventId: 'imp-strip-$session-${active.id}',
        type: 'impression',
        campaignId: active.id,
        slotId: widget.slotId,
      );
    }
  }

  void _scheduleTimer() {
    _timer?.cancel();
    _timer = null;
    final list = widget.campaigns;
    if (widget.isBanner || list.length <= 1) return;
    final current = list[_index.clamp(0, list.length - 1)];
    if (!current.autoRotate) return;
    final ms = current.rotationIntervalMs < 3000
        ? 3000
        : current.rotationIntervalMs;
    _timer = Timer(Duration(milliseconds: ms), () {
      if (!mounted || list.length <= 1) return;
      final next = (_index + 1) % list.length;
      if (_page.hasClients) {
        _page.animateToPage(
          next,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOut,
        );
      } else {
        setState(() => _index = next);
        _scheduleTimer();
        _trackImpression();
      }
    });
  }

  void _goTo(int index) {
    final n = widget.campaigns.length;
    if (n == 0) return;
    final next = ((index % n) + n) % n;
    if (_page.hasClients) {
      _page.animateToPage(
        next,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    } else {
      setState(() => _index = next);
      _scheduleTimer();
      _trackImpression();
    }
  }

  Future<void> _open(BuildContext context, AdCampaign campaign) async {
    if (campaign.targetUrl.isEmpty) return;
    final session = widget.ads.sessionId;
    final slotId = widget.slotId;
    widget.ads.trackCampaign(
      eventId: widget.isBanner
          ? 'clk-banner-$slotId-$session-${campaign.id}-${DateTime.now().millisecondsSinceEpoch}'
          : 'clk-strip-$session-${campaign.id}-${DateTime.now().millisecondsSinceEpoch}',
      type: 'click',
      campaignId: campaign.id,
      slotId: slotId,
    );
    await openAdTarget(campaign.targetUrl, context: context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final list = widget.campaigns;
    if (list.isEmpty) return const SizedBox.shrink();
    final index = _index.clamp(0, list.length - 1);
    final showControls = !widget.isBanner && list.length > 1;
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.outline.withValues(alpha: 0.85)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.isDark ? 0.24 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          PageView.builder(
            controller: _page,
            physics: list.length > 1 && !widget.isBanner
                ? const PageScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            onPageChanged: (i) {
              setState(() => _index = i);
              _scheduleTimer();
              _trackImpression();
            },
            itemBuilder: (context, i) => _AdStripSlide(
              campaign: list[i],
              device: widget.ads.device,
              badgeText: widget.isBanner ? 'Промо' : 'Реклама',
              ctaFallback: widget.isBanner ? 'Подробнее' : 'Открыть',
              onTap: () => _open(context, list[i]),
              onTapImageOnly: widget.isBanner,
            ),
          ),
          if (showControls)
            Positioned(
              right: 6,
              bottom: 6,
              child: _AdControls(
                count: list.length,
                index: index,
                onPrev: () => _goTo(index - 1),
                onNext: () => _goTo(index + 1),
                onDot: _goTo,
              ),
            ),
        ],
      ),
    );
  }
}

class _AdStripSlide extends StatelessWidget {
  const _AdStripSlide({
    required this.campaign,
    required this.device,
    required this.badgeText,
    required this.ctaFallback,
    required this.onTap,
    required this.onTapImageOnly,
  });

  final AdCampaign campaign;
  final String device;
  final String badgeText;
  final String ctaFallback;
  final VoidCallback onTap;
  final bool onTapImageOnly;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final image = campaign.imageFor(device);
    final hasTarget = campaign.targetUrl.isNotEmpty;
    final cta = campaign.ctaText.trim().isNotEmpty
        ? campaign.ctaText.trim()
        : (hasTarget ? ctaFallback : '');

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 54,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.max,
                children: [
                  AdBadge(label: badgeText),
                  if (campaign.title.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      campaign.title.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.25,
                        height: 1.12,
                        color: c.text,
                      ),
                    ),
                  ],
                  if (campaign.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      campaign.description.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.22,
                        color: c.muted,
                      ),
                    ),
                  ],
                  if (hasTarget && cta.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 27,
                      child: OutlinedButton(
                        onPressed: onTap,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 27),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          side: BorderSide(
                            color: c.primary.withValues(alpha: 0.5),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text(
                          cta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            flex: 46,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: hasTarget && onTapImageOnly ? onTap : null,
              child: OkiImage(
                url: image,
                fallbackColor: c.low,
                icon: Icons.image_outlined,
                iconSize: 26,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Глобальный слой всплывающих рекламных уведомлений (`global.popup`).
///
/// Монтируется один раз в `MaterialApp.builder`; показывает не более одного
/// попапа, соблюдает условия/частоту/время показа и шлёт события показа,
/// клика и закрытия.
class AdPopupLayer extends StatefulWidget {
  const AdPopupLayer({super.key, this.enabled = true});

  /// Слой активен только после сплэша и инициализации приложения.
  final bool enabled;

  @override
  State<AdPopupLayer> createState() => _AdPopupLayerState();
}

class _AdPopupLayerState extends State<AdPopupLayer>
    with WidgetsBindingObserver {
  AdsController? _ads;
  final Set<String> _impressed = <String>{};
  List<AdPopup> _popups = const [];
  String _popupsKey = '';
  bool _popupsLoading = false;
  bool _started = false;
  bool _resumed = true;
  AdPopup? _active;
  DateTime _nextAllowedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _ticker;
  Timer? _closeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ads = context.read<AppState>().ads;
    if (!identical(ads, _ads)) {
      _ads?.removeListener(_onAdsChanged);
      _ads = ads;
      ads.addListener(_onAdsChanged);
      _syncState();
    }
  }

  @override
  void didUpdateWidget(covariant AdPopupLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) _start();
    if (!widget.enabled && _active != null) _hide(notifyServer: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ads?.removeListener(_onAdsChanged);
    _ticker?.cancel();
    _closeTimer?.cancel();
    super.dispose();
  }

  void _start() {
    if (_started) return;
    _started = true;
    final ads = _ads;
    if (ads != null) {
      ads.mountedAt = DateTime.now();
      ads.routeChangedAt = DateTime.now();
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _syncState();
    _checkPopups();
  }

  void _onAdsChanged() {
    if (!mounted) return;
    _syncState();
    _checkPopups();
    if (widget.enabled) _evaluate();
  }

  void _syncState() {
    final ads = _ads;
    if (ads == null) return;
    if (!ads.moduleEnabled) {
      if (_popups.isNotEmpty || _active != null) {
        _closeTimer?.cancel();
        setState(() {
          _popups = const [];
          _popupsKey = '';
          _active = null;
        });
      }
      return;
    }
    final key = '${ads.device}|${ads.region}';
    if (_popupsKey.isNotEmpty && _popupsKey != key) {
      _closeTimer?.cancel();
      if (_active != null) setState(() => _active = null);
    }
  }

  Future<void> _checkPopups() async {
    if (!widget.enabled || _popupsLoading) return;
    final ads = _ads;
    if (ads == null) return;
    _popupsLoading = true;
    try {
      final enabled = await ads.checkModule();
      if (!enabled) return;
      final key = '${ads.device}|${ads.region}';
      if (_popupsKey == key) return;
      final list = await ads.loadPopups(force: true);
      if (!mounted) return;
      final currentKey = '${ads.device}|${ads.region}';
      if (currentKey != key) return;
      setState(() {
        _popups = list;
        _popupsKey = key;
      });
    } finally {
      _popupsLoading = false;
    }
  }

  void _tick() {
    if (!mounted || !widget.enabled || !_resumed) return;
    final ads = _ads;
    if (ads == null) return;
    ads.tickActive(visible: true);
    _evaluate();
  }

  void _evaluate() {
    if (!mounted || !widget.enabled || _active != null || _popups.isEmpty) {
      return;
    }
    final ads = _ads;
    if (ads == null) return;
    final now = DateTime.now();
    if (now.isBefore(_nextAllowedAt)) return;
    for (final popup in _popups) {
      if (!ads.popupFrequencyAllows(popup, now)) continue;
      if (!ads.popupConditionsMatch(popup, now)) continue;
      _show(popup);
      return;
    }
  }

  void _show(AdPopup popup) {
    final ads = _ads;
    if (ads == null) return;
    final now = DateTime.now();
    ads.markPopupShown(popup, now);
    if (_impressed.add(popup.id)) {
      ads.trackPopup(
        eventId: 'imp-popup-${ads.sessionId}-${popup.id}',
        type: 'impression',
        popupId: popup.id,
      );
    }
    _closeTimer?.cancel();
    setState(() => _active = popup);
    final seconds = popup.visibleSeconds < 1 ? 1 : popup.visibleSeconds;
    _closeTimer = Timer(Duration(seconds: seconds), () {
      // Автозакрытие по таймеру не считается «закрытием пользователем»
      // (как и в вебе, suppressAfterCloseHours применяется только к ручному
      // закрытию и клику по кнопке).
      if (mounted) _hide(notifyServer: false);
    });
  }

  void _hide({required bool notifyServer, bool markClosed = false}) {
    final popup = _active;
    if (popup == null) return;
    final ads = _ads;
    _closeTimer?.cancel();
    _closeTimer = null;
    if (ads != null) {
      if (markClosed) ads.markPopupClosed(popup, DateTime.now());
      if (notifyServer) {
        ads.trackPopup(
          eventId:
              'cls-popup-${ads.sessionId}-${popup.id}-${DateTime.now().millisecondsSinceEpoch}',
          type: 'close',
          popupId: popup.id,
        );
      }
    }
    _nextAllowedAt = DateTime.now().add(const Duration(milliseconds: 1500));
    if (mounted) setState(() => _active = null);
  }

  Future<void> _onCta(AdPopup popup) async {
    final ads = _ads;
    if (ads != null) {
      ads.trackPopup(
        eventId:
            'clk-popup-${ads.sessionId}-${popup.id}-${DateTime.now().millisecondsSinceEpoch}',
        type: 'click',
        popupId: popup.id,
      );
      ads.markPopupClosed(popup, DateTime.now());
    }
    _hide(notifyServer: false);
    if (popup.targetUrl.isNotEmpty) {
      await openAdTarget(popup.targetUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return const SizedBox.shrink();
    }
    if (!_started) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start();
      });
    }
    final popup = _active;
    if (popup == null) return const SizedBox.shrink();
    return _AdPopupCard(
      popup: popup,
      onClose: () => _hide(notifyServer: true, markClosed: true),
      onCta: () => _onCta(popup),
    );
  }
}

class _AdPopupCard extends StatelessWidget {
  const _AdPopupCard({
    required this.popup,
    required this.onClose,
    required this.onCta,
  });
  final AdPopup popup;
  final VoidCallback onClose;
  final VoidCallback onCta;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final hasTarget = popup.targetUrl.isNotEmpty;
    final cta = popup.ctaText.isNotEmpty
        ? popup.ctaText
        : (hasTarget ? 'Подробнее' : '');
    final showCta = hasTarget || cta.isNotEmpty;

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Material(
                  color: c.surface,
                  elevation: 12,
                  shadowColor: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(22),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (popup.imageUrl.isNotEmpty)
                            SizedBox(
                              height: 140,
                              child: OkiImage(
                                url: popup.imageUrl,
                                fallbackColor: c.low,
                                icon: Icons.image_outlined,
                                iconSize: 28,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const AdBadge(label: 'Реклама'),
                                if (popup.title.trim().isNotEmpty) ...[
                                  const SizedBox(height: 7),
                                  Text(
                                    popup.title.trim(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.4,
                                      height: 1.18,
                                      color: c.text,
                                    ),
                                  ),
                                ],
                                if (popup.body.trim().isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    popup.body.trim(),
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.45,
                                      color: c.muted,
                                    ),
                                  ),
                                ],
                                if (showCta) ...[
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: onCta,
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                      ),
                                    ),
                                    child: Text(
                                      cta.isEmpty ? 'Подробнее' : cta,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.42),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onClose,
                            child: const SizedBox(
                              width: 34,
                              height: 34,
                              child: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Наблюдатель навигации: обновляет счётчики условий попапов.
class AdRouteObserver extends NavigatorObserver {
  AdRouteObserver(this.ads);
  final AdsController ads;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute == null) return;
    final name = route.settings.name;
    if (name != null) ads.onRouteChanged(name);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    final name = previousRoute?.settings.name;
    if (name != null) ads.onRouteChanged(name);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    final name = newRoute?.settings.name;
    if (name != null) ads.onRouteChanged(name);
  }
}
