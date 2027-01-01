import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_config.dart';
import '../core/formatters.dart';
import '../core/share.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import '../widgets/ads.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/listing_card.dart';
import '../widgets/reviews_section.dart';

/// Страница объявления OkiOk:
/// галерея с полноэкранным просмотром и зумом, крупная цена, действия,
/// описание с «Показать полностью», характеристики плитками, продавец
/// (с ленивой подгрузкой профиля/рейтинга/магазина), местоположение,
/// безопасная сделка, похожие объявления и закреплённая нижняя панель.
/// Адаптивно от 320px до десктопа: на широких экранах — две колонки.
class ListingDetailPage extends StatefulWidget {
  const ListingDetailPage({super.key, required this.slug});

  final String slug;

  @override
  State<ListingDetailPage> createState() => _ListingDetailPageState();
}

class _ListingDetailPageState extends State<ListingDetailPage> {
  Listing? _listing;
  bool _loading = true;
  int _imageIndex = 0;
  bool _phoneRevealed = false;

  final PageController _pageController = PageController(keepPage: false);

  // ── Лениво подгружаемые данные (не блокируют показ объявления) ──
  bool _similarLoading = false;
  List<Listing> _similar = const [];
  Map<String, dynamic>? _sellerProfile;
  Map<String, dynamic>? _companyExtra;
  Map<String, dynamic>? _userRating;
  Map<String, dynamic>? _listingRating;
  int _extrasGeneration = 0;
  // История изменений объявления (лениво подгружается для владельца).
  List<Map<String, dynamic>>? _changes;
  bool _changesOpen = false;
  bool _changesLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ListingDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slug != widget.slug) {
      _imageIndex = 0;
      _phoneRevealed = false;
      _load();
    }
  }

  Future<void> _load() async {
    final slug = widget.slug;
    final generation = ++_extrasGeneration;
    setState(() {
      _loading = true;
      _imageIndex = 0;
      _phoneRevealed = false;
      _similar = const [];
      _similarLoading = false;
      _sellerProfile = null;
      _companyExtra = null;
      _userRating = null;
      _listingRating = null;
    });
    final state = context.read<AppState>();
    final found = await state.fetchListing(slug);
    if (!mounted || generation != _extrasGeneration || slug != widget.slug) return;
    setState(() {
      _listing = found;
      _loading = false;
    });
    if (found != null && found.id.isNotEmpty) {
      state.api.incrementViews(found.id);
      unawaited(_loadExtras(found, generation));
    }
  }

  /// Догружает похожие объявления, профиль продавца, магазин и рейтинги.
  /// Каждый запрос независим: ошибка любого не ломает страницу.
  Future<void> _loadExtras(Listing l, int generation) async {
    final state = context.read<AppState>();
    final api = state.api;
    bool current() => mounted && generation == _extrasGeneration && _listing?.id == l.id;

    // Локальная подборка из уже загруженных объявлений — как мгновенный
    // предварительный ответ, пока сервер не вернул точные похожие.
    final localSimilar = state.similarListings(l);
    if (!current()) return;
    setState(() {
      _similar = localSimilar;
      _similarLoading = true;
    });

    Future<void> similar() async {
      try {
        final rows = await api.fetchSimilarListings(l.slug);
        final parsed = rows
            .map(Listing.fromJson)
            .where((item) => item.id.isNotEmpty && item.id != l.id)
            .toList();
        if (!current()) return;
        setState(() {
          if (parsed.isNotEmpty) _similar = parsed.take(8).toList();
          _similarLoading = false;
        });
      } catch (_) {
        if (!current()) return;
        setState(() => _similarLoading = false);
      }
    }

    Future<void> profile() async {
      if (l.userId.isEmpty) return;
      try {
        final p = await api.fetchPublicProfile(l.userId);
        if (!current() || p.isEmpty) return;
        setState(() => _sellerProfile = p);
      } catch (_) {}
    }

    Future<void> company() async {
      final slug = l.companySlug;
      if (slug == null || slug.isEmpty) return;
      try {
        final co = await api.fetchCompanyBySlug(slug);
        if (!current() || co == null || co.isEmpty) return;
        setState(() => _companyExtra = co);
      } catch (_) {}
    }

    Future<void> userRating() async {
      if (_isCompanyListing(l) || l.userId.isEmpty) return;
      try {
        final agg = await api.fetchRatingAggregate('user', l.userId);
        if (!current() || asInt(agg['count']) <= 0) return;
        setState(() => _userRating = agg);
      } catch (_) {}
    }

    Future<void> listingRating() async {
      if (l.id.isEmpty) return;
      try {
        final agg = await api.fetchRatingAggregate('listing', l.id);
        if (!current() || asInt(agg['count']) <= 0) return;
        setState(() => _listingRating = agg);
      } catch (_) {}
    }

    await Future.wait([similar(), profile(), company(), userRating(), listingRating()]);
    if (current()) setState(() => _similarLoading = false);
  }

  bool _isCompanyListing(Listing l) =>
      l.companyId != null ||
      (l.companySlug != null && l.companySlug!.isNotEmpty) ||
      l.sellerRole == 'business';

  Future<void> _toggleFavorite() async {
    final state = context.read<AppState>();
    final l = _listing;
    if (l == null) return;
    if (!state.isLoggedIn) {
      showOkiToast(context, 'Войдите, чтобы добавлять объявления в избранное');
      Navigator.of(context).pushNamed('/signin');
      return;
    }
    final was = state.isFavorite(l.id);
    HapticFeedback.selectionClick();
    await state.toggleFavorite(l.id);
    if (!mounted) return;
    showOkiToast(context, was ? 'Удалено из избранного' : 'Добавлено в избранное');
  }

  Future<void> _startChat() async {
    final state = context.read<AppState>();
    final l = _listing;
    if (l == null) return;
    if (!state.isLoggedIn) {
      showOkiToast(context, 'Войдите, чтобы написать продавцу');
      Navigator.of(context).pushNamed('/signin');
      return;
    }
    if (state.user != null && state.user!.id == l.userId) {
      showOkiToast(context, 'Нельзя написать самому себе', error: true);
      return;
    }
    try {
      final id = await state.startConversation(l);
      if (!mounted) return;
      Navigator.of(context).pushNamed('/messages/$id');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _call(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) {
      showOkiToast(context, 'Некорректный номер телефона', error: true);
      return;
    }
    try {
      final ok = await launchUrl(Uri(scheme: 'tel', path: digits), mode: LaunchMode.externalApplication);
      if (!ok && mounted) showOkiToast(context, 'Не удалось открыть звонилку', error: true);
    } catch (_) {
      if (mounted) showOkiToast(context, 'Не удалось открыть звонилку', error: true);
    }
  }

  Future<void> _openMap(double lat, double lng) async {
    final uri = Uri.parse('https://yandex.ru/maps/?pt=${lng.toStringAsFixed(6)},${lat.toStringAsFixed(6)}&z=16&l=map');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) showOkiToast(context, 'Не удалось открыть карту', error: true);
    } catch (_) {
      if (mounted) showOkiToast(context, 'Не удалось открыть карту', error: true);
    }
  }

  Future<void> _openGallery(List<String> images, int initialIndex) async {
    if (images.isEmpty) return;
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, __, ___) => _FullscreenGallery(images: images, initialIndex: initialIndex),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  Future<void> _report(Listing l) async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      showOkiToast(context, 'Войдите, чтобы отправить жалобу', error: true);
      Navigator.of(context).pushNamed('/signin', arguments: {'next': '/product/${l.slug}'});
      return;
    }
    const reasons = ['Спам', 'Мошенничество', 'Запрещённый товар', 'Неполные или ложные данные', 'Другое'];
    var reason = reasons.first;
    final details = TextEditingController();
    final c = context.oki;
    final submit = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: c.surface,
          title: Text('Жалоба на объявление', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Выберите причину — модератор проверит материал.', style: TextStyle(fontSize: 13, height: 1.45, color: c.muted)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in reasons)
                      ChoiceChip(
                        label: Text(r, style: const TextStyle(fontSize: 12)),
                        selected: reason == r,
                        onSelected: (_) => setDialog(() => reason = r),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: details,
                  maxLines: 3,
                  maxLength: 1000,
                  style: TextStyle(fontSize: 13.5, color: c.text),
                  decoration: const InputDecoration(hintText: 'Что именно нарушает правила? (необязательно)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Отправить жалобу')),
          ],
        ),
      ),
    );
    final detailsText = details.text.trim();
    details.dispose();
    if (submit != true || !mounted) return;
    try {
      await state.api.createComplaint(
        targetType: 'listing',
        targetId: l.id,
        reason: reason,
        details: detailsText.isEmpty ? null : detailsText,
      );
      if (!mounted) return;
      showOkiToast(context, 'Жалоба отправлена на рассмотрение');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _share() async {
    final l = _listing;
    if (l == null) return;
    final path = '/product/${l.slug}';
    final absolute = AppConfig.absolute(path);
    final url = absolute.isEmpty ? path : absolute;
    final title = l.title.trim();
    final text = title.isEmpty ? url : '$title — $url';
    // Системное меню «Поделиться»; если платформа его не поддерживает —
    // копируем ссылку в буфер обмена, как раньше.
    final shared = await shareText(text: text, subject: title.isEmpty ? 'Объявление OkiOk' : title);
    if (shared || !mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    showOkiToast(context, 'Ссылка скопирована');
  }

  // ──────────────────────────────── Build ────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();

    if (_loading) {
      return AppShell(
        activePath: '/product/${widget.slug}',
        child: const _DetailSkeleton(),
      );
    }

    final l = _listing;
    if (l == null) {
      return AppShell(
        activePath: '/404',
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: OkiEmptyState(
              icon: Icons.flag_outlined,
              title: 'Объявление не найдено',
              message: 'Возможно, оно было удалено или заблокировано.',
              actionLabel: 'На главную',
              onAction: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ),
        ),
      );
    }

    final isOwner = state.user != null && state.user!.id == l.userId;
    final isFav = state.isFavorite(l.id);
    final isCompany = _isCompanyListing(l);

    return AppShell(
      activePath: '/product/${l.slug}',
      bottomBar: _BottomActionBar(
        listing: l,
        isOwner: isOwner,
        isCompany: isCompany,
        isFav: isFav,
        onFavorite: _toggleFavorite,
        onChat: _startChat,
        onPromote: () => Navigator.of(context).pushNamed(
              isCompany ? '/pricing?tab=company' : '/promote/${l.id}',
            ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final wide = w >= 900;
          final hPad = w < 360 ? 12.0 : (wide ? 28.0 : OkiMetrics.pagePadding);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1160),
                child: wide ? _buildWide(c, l, isOwner: isOwner, isFav: isFav, isCompany: isCompany) : _buildNarrow(c, l, isOwner: isOwner, isFav: isFav, isCompany: isCompany),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildWide(OkiColors c, Listing l, {required bool isOwner, required bool isFav, required bool isCompany}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Breadcrumbs(listing: l),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _gallery(l, isOwner: isOwner, isFav: isFav),
                  const SizedBox(height: 18),
                  _descriptionCard(l),
                  const SizedBox(height: 16),
                  _specsCard(l, isCompany: isCompany),
                  const SizedBox(height: 16),
                  _locationCard(l),
                  if ((l.companyId ?? '').isNotEmpty) ...[
                    const SizedBox(height: 18),
                    OkiReviewsSection(targetType: 'listing', targetId: l.id),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 24),
            SizedBox(
              width: 364,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _priceActionsCard(l, isOwner: isOwner, isFav: isFav, isCompany: isCompany),
                  const SizedBox(height: 16),
                  _sellerCard(l, isCompany: isCompany),
                  AdBannerBlock(slotId: 'listing_page', margin: const EdgeInsets.only(top: 16)),
                  const SizedBox(height: 16),
                  _safetyCard(),
                ],
              ),
            ),
          ],
        ),
        ..._similarSection(c),
      ],
    );
  }

  Widget _buildNarrow(OkiColors c, Listing l, {required bool isOwner, required bool isFav, required bool isCompany}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Breadcrumbs(listing: l),
        const SizedBox(height: 10),
        _gallery(l, isOwner: isOwner, isFav: isFav),
        const SizedBox(height: 14),
        _priceActionsCard(l, isOwner: isOwner, isFav: isFav, isCompany: isCompany),
        const SizedBox(height: 14),
        _descriptionCard(l),
        const SizedBox(height: 14),
        _specsCard(l, isCompany: isCompany),
        const SizedBox(height: 14),
        _sellerCard(l, isCompany: isCompany),
        AdBannerBlock(slotId: 'listing_page', margin: const EdgeInsets.only(top: 14)),
        const SizedBox(height: 14),
        _locationCard(l),
        if ((l.companyId ?? '').isNotEmpty) ...[
          const SizedBox(height: 16),
          OkiReviewsSection(targetType: 'listing', targetId: l.id),
        ],
        const SizedBox(height: 14),
        _safetyCard(),
        ..._similarSection(c),
      ],
    );
  }

  // ─────────────────────────────── Галерея ───────────────────────────────

  Widget _gallery(Listing l, {required bool isOwner, required bool isFav}) {
    final c = context.oki;
    final images = l.images;
    final count = images.length;
    final idx = count == 0 ? 0 : _imageIndex.clamp(0, count - 1);
    final badges = _galleryBadges(l);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: c.container,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: c.outline.withValues(alpha: 0.6)),
          ),
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (count == 0)
                  ColoredBox(
                    color: c.low,
                    child: Center(child: Icon(Icons.image_outlined, size: 52, color: c.muted)),
                  )
                else
                  PageView.builder(
                    key: ValueKey('gallery-${l.id}'),
                    controller: _pageController,
                    itemCount: count,
                    onPageChanged: (i) => setState(() => _imageIndex = i),
                    itemBuilder: (context, i) {
                      final photo = OkiImage(
                        url: images[i],
                        icon: Icons.image_outlined,
                        iconSize: 42,
                        fallbackColor: c.container,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _openGallery(images, i),
                        // Hero только для главного фото: из карточки в списке
                        // картинка плавно перелетает в галерею объявления.
                        child: i == 0
                            ? Hero(tag: 'listing-photo-${l.id}', child: photo)
                            : photo,
                      );
                    },
                  ),
                if (badges.isNotEmpty)
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 58,
                    child: Wrap(spacing: 6, runSpacing: 6, children: badges),
                  ),
                if (!isOwner)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: _RoundActionButton(
                      icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      active: isFav,
                      tooltip: isFav ? 'Убрать из избранного' : 'В избранное',
                      onTap: _toggleFavorite,
                    ),
                  ),
                if (count > 0)
                  Positioned(
                    left: 12,
                    bottom: 12,
                    child: _RoundActionButton(
                      icon: Icons.fullscreen_rounded,
                      tooltip: 'Открыть фото',
                      onTap: () => _openGallery(images, idx),
                    ),
                  ),
                if (count > 1)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: c.card.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.outline.withValues(alpha: 0.7)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.photo_library_outlined, size: 13, color: c.muted),
                          const SizedBox(width: 5),
                          Text('${idx + 1} / $count', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.text)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (count > 1) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: count,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final active = i == idx;
                return GestureDetector(
                  onTap: () {
                    setState(() => _imageIndex = i);
                    if (_pageController.hasClients) {
                      _pageController.animateToPage(i, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic);
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 82,
                    decoration: BoxDecoration(
                      color: c.container,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: active ? c.primary : c.outline.withValues(alpha: 0.6), width: active ? 2.5 : 1),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: OkiImage(url: images[i], icon: Icons.image_outlined, iconSize: 18),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _galleryBadges(Listing l) {
    final c = context.oki;
    final badges = <Widget>[];
    if (l.type == 'auction') {
      badges.add(_TagChip(label: 'АУКЦИОН', fg: c.onPrimary, bg: c.primary));
    } else if (l.isFeatured) {
      badges.add(_TagChip(label: 'VIP', fg: c.onPrimary, bg: c.primary));
    }
    if (l.isUrgent || l.status == 'boosted') {
      badges.add(_TagChip(label: 'СРОЧНО', fg: c.warning, bg: c.warningBg));
    }
    if (l.allowTrade || l.price <= 0) {
      badges.add(_TagChip(label: 'ТОРГ', fg: c.text, bg: c.card));
    }
    if (l.badge == ListingBadge.fresh && badges.isEmpty) {
      badges.add(_TagChip(label: 'НОВОЕ', fg: c.onContainer, bg: c.primaryContainer));
    }
    return badges;
  }

  // ──────────────────────── Цена, заголовок, действия ────────────────────────

  Widget _priceActionsCard(Listing l, {required bool isOwner, required bool isFav, required bool isCompany}) {
    final c = context.oki;
    final listingRating = _listingRating;
    final isActive = l.status == 'active' || l.status == 'boosted';

    return OkiCard(
      padding: const EdgeInsets.all(16),
      radius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _TagChip(
                label: getStatusLabel(l.status),
                fg: isActive ? c.onContainer : c.muted,
                bg: isActive ? c.primaryContainer : c.low,
              ),
              if (l.condition.isNotEmpty) _TagChip(label: getConditionLabel(l.condition), fg: c.muted, bg: c.low),
              _TagChip(
                label: isCompany ? 'Компания' : 'Частное объявление',
                fg: isCompany ? c.onContainer : c.muted,
                bg: isCompany ? c.primaryContainer.withValues(alpha: 0.7) : c.low,
              ),
              if (l.allowTrade) _TagChip(label: 'Торг возможен', fg: c.warning, bg: c.warningBg),
              if (listingRating != null) _RatingTag(aggregate: listingRating),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            l.title,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.22, color: c.text),
          ),
          const SizedBox(height: 10),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              Text(
                formatPrice(l.price, l.currency),
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1.1, height: 1.08, color: c.text),
              ),
              if (l.oldPrice != null && l.oldPrice! > l.price)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    formatPrice(l.oldPrice!, l.currency),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c.muted,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _MetaText(icon: Icons.schedule_rounded, text: formatDate(l.createdAt).isEmpty ? 'Недавно' : formatDate(l.createdAt)),
              _MetaText(icon: Icons.visibility_outlined, text: '${formatNumber(l.viewsCount)} ${plural(l.viewsCount, 'просмотр', 'просмотра', 'просмотров')}'),
              if (l.city.isNotEmpty) _MetaText(icon: Icons.location_on_outlined, text: l.city),
            ],
          ),
          const SizedBox(height: 16),
          if (isOwner) ..._ownerActions(l, isCompany) else ..._buyerActions(l, isFav: isFav),
        ],
      ),
    );
  }

  Future<void> _toggleChanges(Listing l) async {
    if (_changesOpen) {
      setState(() => _changesOpen = false);
      return;
    }
    setState(() {
      _changesOpen = true;
      if (_changes == null) _changesLoading = true;
    });
    if (_changes != null) return;
    try {
      final rows = await context.read<AppState>().api.fetchListingChanges(l.id);
      if (mounted) setState(() => _changes = rows);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _changesLoading = false);
    }
  }

  Future<void> _deleteListing(Listing l) async {
    final c = context.oki;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить объявление?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c.text)),
        content: Text('Объявление будет удалено навсегда. Действие нельзя отменить.', style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: c.error),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigator = Navigator.of(context);
    try {
      await context.read<AppState>().deleteListing(l.id);
      navigator.pop();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    }
  }

  List<Widget> _ownerActions(Listing l, bool isCompany) {
    final c = context.oki;
    return [
      Text('Это ваше объявление — можно отредактировать или продвинуть.', style: TextStyle(fontSize: 13, height: 1.4, color: c.muted)),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => Navigator.of(context).pushNamed('/edit/${l.id}'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('Редактировать'),
      ),
      const SizedBox(height: 9),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).pushNamed(
              isCompany ? '/pricing?tab=company' : '/promote/${l.id}',
            ),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: c.low),
        icon: const Icon(Icons.bolt_rounded, size: 18),
        label: const Text('Продвинуть объявление'),
      ),
      const SizedBox(height: 9),
      OutlinedButton.icon(
        onPressed: () => _deleteListing(l),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          foregroundColor: c.error,
          side: BorderSide(color: c.error.withValues(alpha: 0.4)),
        ),
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        label: const Text('Удалить объявление'),
      ),
      const SizedBox(height: 4),
      SizedBox(
        width: double.infinity,
        child: TextButton.icon(
          onPressed: () => Navigator.of(context).pushNamed('/dashboard'),
          icon: const Icon(Icons.person_outline_rounded, size: 17),
          label: const Text('Открыть в личном кабинете'),
        ),
      ),
      SizedBox(
        width: double.infinity,
        child: TextButton.icon(
          onPressed: () => _toggleChanges(l),
          icon: Icon(_changesOpen ? Icons.expand_less_rounded : Icons.history_rounded, size: 17),
          label: Text(_changesOpen ? 'Скрыть историю' : 'История изменений'),
        ),
      ),
      if (_changesOpen) ...[
        if (_changesLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          )
        else if ((_changes ?? const []).isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('Изменений пока нет', style: TextStyle(fontSize: 12.5, color: c.muted)),
          )
        else
          for (final ch in _changes!) _changeRow(c, ch),
      ],
      const SizedBox(height: 4),
      Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(child: _SubAction(icon: Icons.ios_share_rounded, label: 'Поделиться', onTap: _share)),
          Expanded(child: _SubAction(icon: Icons.flag_outlined, label: 'Пожаловаться', onTap: () => _report(l))),
        ],
      ),
    ];
  }

  Widget _changeRow(OkiColors c, Map<String, dynamic> ch) {
    final action = (ch['action'] ?? '').toString();
    final oldValue = ch['old_value'] is Map ? Map<String, dynamic>.from(ch['old_value'] as Map) : const <String, dynamic>{};
    final newValue = ch['new_value'] is Map ? Map<String, dynamic>.from(ch['new_value'] as Map) : const <String, dynamic>{};
    final label = action == 'price'
        ? 'Цена: ${formatPrice(asDouble(oldValue['price']))} → ${formatPrice(asDouble(newValue['price']))}'
        : action == 'status'
            ? 'Статус: ${getStatusLabel((oldValue['status'] ?? '').toString())} → ${getStatusLabel((newValue['status'] ?? '').toString())}'
            : action;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
          const SizedBox(height: 2),
          Text(formatDate((ch['created_at'] ?? '').toString()), style: TextStyle(fontSize: 11, color: c.muted)),
        ],
      ),
    );
  }

  List<Widget> _buyerActions(Listing l, {required bool isFav}) {
    final c = context.oki;
    final hasPhone = !l.hidePhone && l.phone != null && l.phone!.isNotEmpty;
    return [
      FilledButton.icon(
        onPressed: _startChat,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
        label: const Text('Написать продавцу'),
      ),
      const SizedBox(height: 9),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => setState(() => _phoneRevealed = true),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                backgroundColor: c.low,
                side: BorderSide(color: c.outline.withValues(alpha: 0.8)),
                textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              icon: Icon(hasPhone ? Icons.phone_outlined : Icons.phone_disabled_outlined, size: 18),
              label: Text(
                hasPhone ? 'Показать телефон' : 'Телефон скрыт',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _SquareActionButton(
            icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            active: isFav,
            tooltip: isFav ? 'Убрать из избранного' : 'Добавить в избранное',
            onTap: _toggleFavorite,
          ),
        ],
      ),
      if (_phoneRevealed) ...[
        const SizedBox(height: 9),
        if (hasPhone)
          Material(
            color: c.primaryContainer,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _call(l.phone!),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.phone_in_talk_outlined, size: 19, color: c.onContainer),
                    const SizedBox(width: 9),
                    Expanded(
                      child: SelectableText(
                        l.phone!,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.onContainer),
                      ),
                    ),
                    Icon(Icons.open_in_new_rounded, size: 15, color: c.onContainer.withValues(alpha: 0.7)),
                  ],
                ),
              ),
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(14)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.phone_disabled_outlined, size: 18, color: c.muted),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Продавец скрыл номер телефона. Напишите ему в чат.',
                    style: TextStyle(fontSize: 12.5, height: 1.4, color: c.muted),
                  ),
                ),
              ],
            ),
          ),
      ],
      const SizedBox(height: 10),
      Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(child: _SubAction(icon: Icons.ios_share_rounded, label: 'Поделиться', onTap: _share)),
          Expanded(child: _SubAction(icon: Icons.flag_outlined, label: 'Пожаловаться', onTap: () => _report(l))),
        ],
      ),
    ];
  }

  // ─────────────────────────────── Описание ───────────────────────────────

  Widget _descriptionCard(Listing l) {
    final empty = l.description.trim().isEmpty;
    return OkiCard(
      padding: const EdgeInsets.all(16),
      radius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(icon: Icons.description_outlined, title: 'Описание'),
          const SizedBox(height: 10),
          _ExpandableDescription(
            text: empty ? 'Продавец не добавил описание.' : l.description.trim(),
            muted: empty,
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── Характеристики ────────────────────────────

  Widget _specsCard(Listing l, {required bool isCompany}) {
    final factLabels = l.facts.map((f) => f.label.trim().toLowerCase()).toSet();
    final location = [l.city, if (l.district != null && l.district!.trim().isNotEmpty) l.district!.trim()]
        .where((s) => s.isNotEmpty)
        .join(', ');
    final items = <_SpecItem>[
      if (location.isNotEmpty)
        _SpecItem(icon: Icons.location_on_outlined, label: 'Местоположение', value: location),
      if (l.categoryName != null && l.categoryName!.isNotEmpty && !factLabels.contains('категория'))
        _SpecItem(icon: Icons.category_outlined, label: 'Категория', value: l.categoryName!),
      if (l.condition.isNotEmpty && !factLabels.contains('состояние'))
        _SpecItem(icon: Icons.verified_outlined, label: 'Состояние', value: getConditionLabel(l.condition)),
      if (l.createdAt != null && l.createdAt!.isNotEmpty)
        _SpecItem(icon: Icons.schedule_rounded, label: 'Размещено', value: formatDate(l.createdAt)),
      _SpecItem(icon: Icons.visibility_outlined, label: 'Просмотры', value: formatNumber(l.viewsCount)),
      _SpecItem(
        icon: l.allowTrade ? Icons.handshake_outlined : Icons.sell_outlined,
        label: 'Торг',
        value: l.allowTrade ? 'Возможен' : 'Не предусмотрен',
      ),
      _SpecItem(
        icon: isCompany ? Icons.storefront_outlined : Icons.person_outline_rounded,
        label: 'Продавец',
        value: isCompany ? 'Компания' : 'Частное лицо',
      ),
      ...l.facts
          .where((f) => f.value.trim().isNotEmpty)
          .map((f) => _SpecItem(icon: _iconForSpec(f.label), label: f.label, value: f.value)),
    ];

    return OkiCard(
      padding: const EdgeInsets.all(16),
      radius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(icon: Icons.tune_rounded, title: 'Характеристики'),
          const SizedBox(height: 12),
          _SpecGrid(items: items),
        ],
      ),
    );
  }

  // ──────────────────────────── Местоположение ────────────────────────────

  Widget _locationCard(Listing l) {
    final c = context.oki;
    final hasCoords = l.lat != null && l.lng != null;
    final city = l.city.trim();
    final district = l.district?.trim() ?? '';
    return OkiCard(
      padding: const EdgeInsets.all(16),
      radius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(icon: Icons.place_outlined, title: 'Местоположение'),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(14)),
                alignment: Alignment.center,
                child: Icon(Icons.location_on_rounded, size: 24, color: c.onContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      city.isEmpty ? 'Город не указан' : city,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.2, color: c.text),
                    ),
                    if (district.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(district, style: TextStyle(fontSize: 13, color: c.muted)),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      hasCoords ? 'Продавец отметил точку на карте' : 'Точный адрес продавец сообщает в чате',
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (hasCoords) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _openMap(l.lat!, l.lng!),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                backgroundColor: c.low,
                side: BorderSide(color: c.outline.withValues(alpha: 0.8)),
              ),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Открыть на карте'),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────── Продавец ───────────────────────────────

  Widget _sellerCard(Listing l, {required bool isCompany}) {
    final c = context.oki;
    final state = context.read<AppState>();
    final company = l.companySlug == null ? null : state.companyBySlug(l.companySlug!);
    final profile = _sellerProfile;
    final companyExtra = _companyExtra;

    String? pick(List<dynamic> values) {
      for (final v in values) {
        if (v == null) continue;
        final s = v.toString().trim();
        if (s.isNotEmpty) return s;
      }
      return null;
    }

    final displayName = pick([
          companyExtra?['name'],
          company?.name,
          l.companyName,
          profile?['business_name'],
          l.sellerName,
          profile?['name'],
        ]) ??
        'Продавец';
    final avatarUrl = pick([
      companyExtra?['logo'],
      company?.logo,
      l.companyLogo,
      profile?['business_logo'],
      l.sellerAvatar,
      profile?['avatar'],
    ]);
    final verified = asBool(companyExtra?['is_verified'] ?? company?.isVerified ?? l.companyIsVerified);
    final route = (l.companySlug != null && l.companySlug!.isNotEmpty)
        ? '/company/${l.companySlug}'
        : (l.userId.isNotEmpty ? '/store/${l.userId}' : null);

    return OkiCard(
      padding: const EdgeInsets.all(16),
      radius: 24,
      onTap: route == null ? null : () => Navigator.of(context).pushNamed(route),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: _SectionTitle(icon: Icons.storefront_outlined, title: 'Продавец')),
              if (verified)
                _TagChip(
                  label: 'Проверен',
                  icon: Icons.verified_rounded,
                  fg: c.onContainer,
                  bg: c.primaryContainer,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: c.primaryContainer,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.outline.withValues(alpha: 0.5)),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: avatarUrl != null
                    ? OkiImage(url: avatarUrl, icon: Icons.storefront_outlined, iconSize: 22)
                    : Text(
                        initialsOf(displayName),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.onContainer),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.22, color: c.text),
                          ),
                        ),
                        if (verified) ...[
                          const SizedBox(width: 4),
                          Icon(Icons.verified_rounded, size: 17, color: c.primary),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isCompany ? 'Компания · Бизнес-аккаунт' : 'Частное лицо',
                      style: TextStyle(fontSize: 12.5, color: c.muted),
                    ),
                  ],
                ),
              ),
              if (route != null) Icon(Icons.chevron_right_rounded, size: 22, color: c.muted),
            ],
          ),
          _SellerExtras(
            listing: l,
            isCompany: isCompany,
            profile: profile,
            companyExtra: companyExtra,
            userRating: _userRating,
            route: route,
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── Безопасная сделка ────────────────────────────

  Widget _safetyCard() {
    final c = context.oki;
    const tips = [
      'Проверяйте товар при встрече',
      'Не переводите предоплату незнакомцам',
      'Не сообщайте коды из SMS',
      'Общайтесь и договаривайтесь в чате OkiOk',
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.outline.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Icon(Icons.shield_outlined, size: 17, color: c.onContainer),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Безопасная сделка',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: c.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          for (final tip in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(Icons.check_circle_outline_rounded, size: 16, color: c.primary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tip, style: TextStyle(fontSize: 13, height: 1.4, color: c.muted)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ──────────────────────────── Похожие объявления ────────────────────────────

  List<Widget> _similarSection(OkiColors c) {
    if (!_similarLoading && _similar.isEmpty) return const [];
    return [
      const SizedBox(height: 26),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              'Похожие объявления',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.2, color: c.text),
            ),
          ),
          if (!_similarLoading && _similar.isNotEmpty)
            Text(
              formatNumber(_similar.length),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.muted),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (_similar.isEmpty)
        LayoutBuilder(
          builder: (context, constraints) {
            final two = constraints.maxWidth >= 312;
            const gap = OkiMetrics.gridGap;
            final w = two ? (constraints.maxWidth - gap) / 2 : constraints.maxWidth;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < (two ? 2 : 1); i++) SizedBox(width: w, child: const ListingCardSkeleton()),
              ],
            );
          },
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = width < 312 ? 1 : (width >= 1040 ? 4 : (width >= 720 ? 3 : 2));
            const gap = OkiMetrics.gridGap;
            final itemWidth = (width - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in _similar) SizedBox(width: itemWidth, child: ListingCard(listing: item)),
              ],
            );
          },
        ),
    ];
  }
}

// ═══════════════════════════════ Виджеты ═══════════════════════════════

IconData _iconForSpec(String label) {
  final s = label.toLowerCase();
  bool has(List<String> keys) => keys.any(s.contains);
  if (has(['состояни'])) return Icons.verified_outlined;
  if (has(['город', 'район', 'адрес', 'местополож', 'улиц', 'метро', 'регион'])) return Icons.location_on_outlined;
  if (has(['категор', 'вид'])) return Icons.category_outlined;
  if (has(['просмотр', 'показ'])) return Icons.visibility_outlined;
  if (has(['размещ', 'дата', 'создан', 'опублик'])) return Icons.schedule_rounded;
  if (has(['цена', 'стоимост', 'бюджет'])) return Icons.payments_outlined;
  if (has(['торг', 'обмен'])) return Icons.swap_horiz_rounded;
  if (has(['марка', 'бренд', 'модель', 'производител'])) return Icons.sell_rounded;
  if (has(['цвет', 'оттенок'])) return Icons.palette_outlined;
  if (has(['размер', 'длина', 'ширина', 'высота', 'вес', 'объём', 'объем', 'площад', 'диаметр'])) return Icons.straighten_rounded;
  if (has(['год', 'выпуск'])) return Icons.calendar_month_outlined;
  if (has(['мощност', 'скорост', 'пробег', 'двигател', 'расход'])) return Icons.speed_rounded;
  if (has(['память', 'процессор', 'экран', 'диагонал', 'аккумулятор'])) return Icons.smartphone_rounded;
  if (has(['этаж', 'комнат'])) return Icons.home_work_outlined;
  if (has(['материал', 'комплектац'])) return Icons.layers_outlined;
  if (has(['гаранти', 'документ', 'сертификат'])) return Icons.verified_outlined;
  if (has(['доставк', 'самовывоз'])) return Icons.local_shipping_outlined;
  return Icons.tune_rounded;
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.listing});

  final Listing listing;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final hasCategory = listing.categoryName != null && listing.categorySlug != null;
    return Row(
      children: [
        Material(
          color: c.card,
          shape: CircleBorder(side: BorderSide(color: c.outline.withValues(alpha: 0.7))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              final nav = Navigator.of(context);
              if (nav.canPop()) {
                nav.pop();
              } else {
                nav.pushReplacementNamed('/');
              }
            },
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(Icons.arrow_back_rounded, size: 20, color: c.text),
            ),
          ),
        ),
        const SizedBox(width: 9),
        if (hasCategory) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: InkWell(
              onTap: () => Navigator.of(context).pushNamed('/category/${listing.categorySlug}'),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.category_outlined, size: 13, color: c.muted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        listing.categoryName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Icon(Icons.chevron_right_rounded, size: 16, color: c.muted),
          ),
        ],
        Expanded(
          child: Text(
            listing.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.text),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(10)),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: c.onContainer),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            title,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text),
          ),
        ),
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, required this.bg, required this.fg, this.icon});

  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, height: 1.2, letterSpacing: 0.1, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingTag extends StatelessWidget {
  const _RatingTag({required this.aggregate});

  final Map<String, dynamic> aggregate;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final avg = asDouble(aggregate['average']);
    final count = asInt(aggregate['count']);
    return _TagChip(
      label: '${avg.toStringAsFixed(1)} · ${formatCount(count, 'отзыв', 'отзыва', 'отзывов')}',
      icon: Icons.star_rounded,
      fg: c.text,
      bg: c.low,
    );
  }
}

class _MetaText extends StatelessWidget {
  const _MetaText({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: c.muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.muted),
          ),
        ),
      ],
    );
  }
}

class _SubAction extends StatelessWidget {
  const _SubAction({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: c.muted,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icon(icon, size: 16, color: c.muted),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Круглая кнопка поверх фото (избранное, полноэкранный просмотр).
class _RoundActionButton extends StatelessWidget {
  const _RoundActionButton({required this.icon, required this.onTap, this.tooltip, this.active = false});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final button = Material(
      color: active ? c.primary : c.card.withValues(alpha: 0.94),
      shape: CircleBorder(side: BorderSide(color: active ? c.primary : c.outline.withValues(alpha: 0.7))),
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.2),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icon, size: 21, color: active ? c.onPrimary : c.text),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Квадратная кнопка-действие (избранное в карточке и нижней панели).
class _SquareActionButton extends StatelessWidget {
  const _SquareActionButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.active = false,
    this.size = 48,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final button = Material(
      color: active ? c.primaryContainer : c.low,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: active ? c.primary : c.outline.withValues(alpha: 0.8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: 21, color: active ? c.primary : c.text),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Описание с обрезкой до [collapsedLines] строк и кнопкой «Показать полностью».
class _ExpandableDescription extends StatefulWidget {
  const _ExpandableDescription({required this.text, this.muted = false});

  final String text;
  final bool muted;

  static const int collapsedLines = 5;

  @override
  State<_ExpandableDescription> createState() => _ExpandableDescriptionState();
}

class _ExpandableDescriptionState extends State<_ExpandableDescription> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _ExpandableDescription oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final style = TextStyle(
      fontSize: 14,
      height: 1.55,
      color: widget.muted ? c.muted : c.text.withValues(alpha: 0.88),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: _ExpandableDescription.collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Text(
                widget.text,
                style: style,
                maxLines: _expanded ? null : _ExpandableDescription.collapsedLines,
                overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              ),
            ),
            if (overflows || _expanded)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _expanded ? 'Свернуть' : 'Показать полностью',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.primary),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(_expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: c.primary),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SpecItem {
  const _SpecItem({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;
}

class _SpecTile extends StatelessWidget {
  const _SpecTile({required this.item});

  final _SpecItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.outline.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Icon(item.icon, size: 17, color: c.onContainer),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.2, color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.value,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.3, color: c.text),
          ),
        ],
      ),
    );
  }
}

class _SpecGrid extends StatelessWidget {
  const _SpecGrid({required this.items});

  final List<_SpecItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final columns = constraints.maxWidth >= 280 ? 2 : 1;
        if (columns == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: gap),
                _SpecTile(item: items[i]),
              ],
            ],
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < items.length; i += 2) {
          if (rows.isNotEmpty) rows.add(const SizedBox(height: gap));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _SpecTile(item: items[i])),
                  const SizedBox(width: gap),
                  Expanded(
                    child: i + 1 < items.length ? _SpecTile(item: items[i + 1]) : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      },
    );
  }
}

/// Дополнительные данные о продавце, подгруженные лениво из API:
/// рейтинг, дата регистрации, описание магазина и ссылка на витрину.
class _SellerExtras extends StatelessWidget {
  const _SellerExtras({
    required this.listing,
    required this.isCompany,
    this.profile,
    this.companyExtra,
    this.userRating,
    this.route,
  });

  final Listing listing;
  final bool isCompany;
  final Map<String, dynamic>? profile;
  final Map<String, dynamic>? companyExtra;
  final Map<String, dynamic>? userRating;
  final String? route;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final p = profile;
    final company = companyExtra;

    final memberSince = p?['created_at'] ?? company?['created_at'];
    final description = (p?['business_description'] ?? company?['description'] ?? '').toString().trim();

    double rating = 0;
    int reviews = 0;
    if (isCompany) {
      rating = asDouble(company?['rating'] ?? listing.companyRating);
      reviews = asInt(company?['reviews_count']);
    } else if (userRating != null) {
      rating = asDouble(userRating!['average']);
      reviews = asInt(userRating!['count']);
    }

    final chips = <Widget>[
      if (rating > 0)
        _InfoPill(
          icon: Icons.star_rounded,
          iconColor: const Color(0xFFE0A100),
          text: reviews > 0
              ? '${rating.toStringAsFixed(1)} · ${formatCount(reviews, 'отзыв', 'отзыва', 'отзывов')}'
              : rating.toStringAsFixed(1),
        ),
      if (memberSince != null && memberSince.toString().isNotEmpty)
        _InfoPill(
          icon: Icons.schedule_rounded,
          text: 'На OkiOk с ${formatExpiryDate(memberSince)}',
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: chips),
        ],
        if (description.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, height: 1.45, color: c.muted),
          ),
        ],
        if (route != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.primaryContainer.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(isCompany ? Icons.storefront_outlined : Icons.person_outline_rounded, size: 16, color: c.onContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isCompany ? 'Перейти в магазин' : 'Другие объявления продавца',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.onContainer),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: c.onContainer),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.text, this.iconColor});

  final IconData icon;
  final String text;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.outline.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: iconColor ?? c.muted),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Закреплённая нижняя панель с ценой и главным действием.
/// Нижний SafeArea не нужен: под панелью всегда идёт OkiBottomNav, который
/// сам добавляет отступ под системную навигацию.
class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.listing,
    required this.isOwner,
    required this.isCompany,
    required this.isFav,
    required this.onFavorite,
    required this.onChat,
    required this.onPromote,
  });

  final Listing listing;
  final bool isOwner;
  final bool isCompany;
  final bool isFav;
  final VoidCallback onFavorite;
  final VoidCallback onChat;
  final VoidCallback onPromote;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final subtitle = isOwner
        ? 'Ваше объявление'
        : [
            isCompany ? 'Компания' : 'Частное лицо',
            if (listing.city.isNotEmpty) listing.city,
          ].join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: c.card,
        border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.6))),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, -4)),
        ],
      ),
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1160),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatPrice(listing.price, listing.currency),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.15, color: c.text),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: c.muted),
                      ),
                    ],
                  ),
                ),
                if (isOwner)
                  FilledButton.icon(
                    onPressed: onPromote,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text('Продвинуть'),
                  )
                else ...[
                  _SquareActionButton(
                    icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    active: isFav,
                    size: 44,
                    tooltip: isFav ? 'Убрать из избранного' : 'В избранное',
                    onTap: onFavorite,
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: onChat,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                    label: const Text('Написать'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════ Полноэкранная галерея ═══════════════════════

class _FullscreenGallery extends StatefulWidget {
  const _FullscreenGallery({required this.images, required this.initialIndex});

  final List<String> images;
  final int initialIndex;

  @override
  State<_FullscreenGallery> createState() => _FullscreenGalleryState();
}

class _FullscreenGalleryState extends State<_FullscreenGallery> {
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  bool _zoomed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: okiSystemUiOverlayStyle(dark: true),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: PageView.builder(
                controller: _controller,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
                itemCount: images.length,
                onPageChanged: (i) => setState(() {
                  _index = i;
                  _zoomed = false;
                }),
                itemBuilder: (context, i) => _ZoomPage(
                  url: images[i],
                  onZoomChanged: (z) {
                    if (i == _index && z != _zoomed) setState(() => _zoomed = z);
                  },
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      _GalleryBarButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Закрыть',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      if (images.length > 1)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${_index + 1} / ${images.length}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      const Spacer(),
                      const SizedBox(width: 42),
                    ],
                  ),
                ),
              ),
            ),
            if (images.length > 1 && !_zoomed)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Center(
                      child: SizedBox(
                        height: 54,
                        child: ListView.separated(
                          shrinkWrap: true,
                          scrollDirection: Axis.horizontal,
                          itemCount: images.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, i) {
                            final active = i == _index;
                            return GestureDetector(
                              onTap: () {
                                _controller.animateToPage(i, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 54,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active ? Colors.white : Colors.white.withValues(alpha: 0.25),
                                    width: active ? 2 : 1,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: OkiImage(url: images[i], icon: Icons.image_outlined, iconSize: 16, fallbackColor: const Color(0xFF1A1D24)),
                              ),
                            );
                          },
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
  }
}

class _GalleryBarButton extends StatelessWidget {
  const _GalleryBarButton({required this.icon, required this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: 42, height: 42, child: Icon(icon, size: 22, color: Colors.white)),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Страница фото в полноэкранной галерее: пинч-зум и двойной тап.
/// Пока масштаб > 1, свайп страниц отключён и доступно перетаскивание фото.
class _ZoomPage extends StatefulWidget {
  const _ZoomPage({required this.url, required this.onZoomChanged});

  final String url;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomPage> createState() => _ZoomPageState();
}

class _ZoomPageState extends State<_ZoomPage> {
  final TransformationController _tc = TransformationController();
  bool _zoomed = false;

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  void _updateZoom() {
    final z = _tc.value.getMaxScaleOnAxis() > 1.02;
    if (z != _zoomed) {
      setState(() => _zoomed = z);
      widget.onZoomChanged(z);
    }
  }

  void _toggleDoubleTap() {
    if (_zoomed) {
      _tc.value = Matrix4.identity();
      _updateZoom();
    } else {
      _tc.value = Matrix4.diagonal3Values(2.0, 2.0, 1.0);
      _updateZoom();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: _toggleDoubleTap,
      child: InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 4,
        panEnabled: _zoomed,
        onInteractionEnd: (_) => _updateZoom(),
        child: Center(
          child: OkiImage(
            url: widget.url,
            fit: BoxFit.contain,
            icon: Icons.image_outlined,
            iconSize: 46,
            fallbackColor: const Color(0xFF1A1D24),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════ Загрузка (скелетон) ═══════════════════════════

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth < 360 ? 12.0 : OkiMetrics.pagePadding;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 28),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Skeleton(width: 40, height: 40, radius: 20),
                  SizedBox(width: 10),
                  Skeleton(width: 150, height: 13),
                ],
              ),
              SizedBox(height: 12),
              Skeleton(height: 250, radius: 24),
              SizedBox(height: 14),
              Skeleton(height: 16, width: 200),
              SizedBox(height: 10),
              Skeleton(height: 26, width: 150),
              SizedBox(height: 16),
              Skeleton(height: 48, radius: 24),
              SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Skeleton(height: 48, radius: 24)),
                  SizedBox(width: 8),
                  Skeleton(width: 48, height: 48, radius: 14),
                ],
              ),
              SizedBox(height: 20),
              Skeleton(height: 16, width: 140),
              SizedBox(height: 10),
              Skeleton(height: 13),
              SizedBox(height: 7),
              Skeleton(height: 13),
              SizedBox(height: 7),
              Skeleton(height: 13, width: 220),
              SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: Skeleton(height: 86, radius: 16)),
                  SizedBox(width: 8),
                  Expanded(child: Skeleton(height: 86, radius: 16)),
                ],
              ),
              SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Skeleton(height: 86, radius: 16)),
                  SizedBox(width: 8),
                  Expanded(child: Skeleton(height: 86, radius: 16)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
