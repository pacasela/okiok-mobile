import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/image_upload.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/company_card.dart';
import '../widgets/listing_card.dart';

/// Палитра hero-обложки магазина (одинаково читаема в любой теме).
const _heroText = Colors.white;
const _heroMuted = Color(0xCCFFFFFF);

String _companyInitial(String name) => name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

/// Витрина магазина (`CompanyProfilePage.tsx`): hero-обложка, метрики,
/// действия, табы и товары с поиском/сортировкой.
class CompanyProfilePage extends StatefulWidget {
  const CompanyProfilePage({super.key, required this.slug});

  final String slug;

  @override
  State<CompanyProfilePage> createState() => _CompanyProfilePageState();
}

class _CompanyProfilePageState extends State<CompanyProfilePage> {
  final TextEditingController _queryCtrl = TextEditingController();
  String _tab = 'listings';
  String _sort = 'new';
  String _activeCategory = '';
  bool _reviewsLoaded = false;
  bool _reviewsLoading = false;
  List<Map<String, dynamic>> _reviews = [];
  String _extrasFor = '';
  List<Map<String, dynamic>> _stories = const [];
  List<Map<String, dynamic>> _posts = const [];

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  /// Отзывы о магазине (`GET /reviews/company/:id`).
  Future<void> _loadReviews(Company company) async {
    if (_reviewsLoading || _reviewsLoaded) return;
    final state = context.read<AppState>();
    setState(() {
      _reviewsLoaded = true;
      _reviewsLoading = true;
    });
    try {
      final list = await state.api.fetchReviews('company', company.id);
      if (!mounted) return;
      setState(() {
        _reviews = list;
        _reviewsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _reviewsLoading = false);
    }
  }

  /// Шопсы и посты витрины (`GET /companies/:id/stories|posts`).
  /// Ошибки не ломают страницу: просто не показываем секцию.
  void _ensureExtras(Company company) {
    if (_extrasFor == company.id) return;
    _extrasFor = company.id;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final api = context.read<AppState>().api;
      try {
        final stories = await api.fetchCompanyStories(company.id);
        if (!mounted) return;
        setState(() => _stories = stories);
      } catch (_) {
        // Шопсы необязательны для витрины.
      }
      try {
        final posts = await api.fetchCompanyPosts(company.id);
        if (!mounted) return;
        setState(() => _posts = posts);
      } catch (_) {
        // Посты необязательны для витрины.
      }
    });
  }

  void _requireAuth() {
    showOkiToast(context, 'Войдите, чтобы продолжить', error: true);
    Navigator.of(context).pushNamed('/signin', arguments: {'next': '/company/${widget.slug}'});
  }

  Future<void> _subscribe(AppState state, Company company) async {
    if (!state.isLoggedIn) {
      _requireAuth();
      return;
    }
    final now = !state.isSubscribedTo(company.id);
    try {
      await state.toggleCompanySubscription(company);
      if (!mounted) return;
      showOkiToast(context, now ? 'Вы подписались на магазин «${company.name}»' : 'Вы отписались от магазина');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _write(AppState state, Company company, List<Listing> listings) async {
    if (!state.isLoggedIn) {
      _requireAuth();
      return;
    }
    if (listings.isEmpty) {
      showOkiToast(context, 'У магазина нет активных объявлений для начала чата', error: true);
      return;
    }
    try {
      final id = await state.startConversation(listings.first);
      if (!mounted) return;
      Navigator.of(context).pushNamed('/messages/$id');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final company = state.companyBySlug(widget.slug);

    if (company == null) {
      return AppShell(
        activePath: '/stores',
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(OkiMetrics.pagePadding),
            child: OkiEmptyState(
              icon: Icons.storefront_rounded,
              title: 'Магазин не найден',
              message: 'Возможно, витрина была удалена или скрыта.',
              actionLabel: 'На главную',
              onAction: () => Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => r.isFirst),
            ),
          ),
        ),
      );
    }

    _ensureExtras(company);
    final listings = state.listingsOfCompany(company.id);
    final userId = state.user?.id;
    final isOwner = userId != null && company.userId == userId;
    final subscribed = state.isSubscribedTo(company.id);

    final categories = <String>{for (final l in listings) if ((l.categoryName ?? '').isNotEmpty) l.categoryName!}.toList();
    final q = _queryCtrl.text.trim().toLowerCase();
    var visible = List<Listing>.of(listings);
    if (q.isNotEmpty) {
      visible = visible.where((l) => l.title.toLowerCase().contains(q) || l.description.toLowerCase().contains(q)).toList();
    }
    if (_activeCategory.isNotEmpty) {
      visible = visible.where((l) => l.categoryName == _activeCategory).toList();
    }
    switch (_sort) {
      case 'price_asc':
        visible.sort((a, b) => a.price.compareTo(b.price));
        break;
      case 'price_desc':
        visible.sort((a, b) => b.price.compareTo(a.price));
        break;
      case 'popular':
        visible.sort((a, b) => b.viewsCount.compareTo(a.viewsCount));
        break;
      default:
        visible.sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
    }

    final tabs = <(String, String, int?)>[
      ('listings', 'Витрина', listings.length),
      ('categories', 'Категории', categories.length),
      ('about', 'О магазине', null),
      ('contacts', 'Контакты', null),
      ('reviews', 'Отзывы', null),
    ];

    return AppShell(
      activePath: '/stores',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 14, OkiMetrics.pagePadding, 28),
        children: [
          // Хлебные крошки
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
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Icon(Icons.chevron_right_rounded, size: 16, color: c.muted),
              ),
              Expanded(
                child: Text(company.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.muted)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildHero(c, company),
          const SizedBox(height: 14),
          // Метрики
          Row(
            children: [
              Expanded(child: _metric(c, company.rating > 0 ? company.rating.toStringAsFixed(1) : '—', 'рейтинг')),
              const SizedBox(width: 6),
              Expanded(child: _metric(c, formatNumber(company.reviewsCount), 'отзывов')),
              const SizedBox(width: 6),
              Expanded(child: _metric(c, '${listings.isNotEmpty ? listings.length : company.listingCount}', 'товаров')),
              const SizedBox(width: 6),
              Expanded(child: _metric(c, formatNumber(company.subscriberCount), 'подписчиков')),
            ],
          ),
          const SizedBox(height: 12),
          // Действия
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (isOwner)
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Управление витриной'),
                )
              else
                FilledButton.icon(
                  onPressed: () => _subscribe(state, company),
                  icon: Icon(subscribed ? Icons.check_rounded : Icons.person_add_alt_1_rounded, size: 18),
                  label: Text(subscribed ? 'Вы подписаны' : 'Подписаться'),
                ),
              if (company.phone.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => showOkiToast(context, 'Телефон магазина: ${company.phone}'),
                  icon: const Icon(Icons.phone_outlined, size: 17),
                  label: const Text('Позвонить'),
                ),
              OutlinedButton.icon(
                onPressed: () => _write(state, company, listings),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                label: const Text('Написать'),
              ),
            ],
          ),
          if (_stories.isNotEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _stories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) => _storyThumb(c, _stories[i]),
              ),
            ),
          ],
          const SizedBox(height: 16),
          // Табы
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tabs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final t = tabs[i];
                final active = _tab == t.$1;
                return InkWell(
                  onTap: () => setState(() => _tab = t.$1),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? c.card : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: active ? c.outline.withValues(alpha: 0.6) : Colors.transparent),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          t.$2,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: active ? c.text : c.muted),
                        ),
                        if (t.$3 != null && t.$3! > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(999)),
                            child: Text('${t.$3}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.muted)),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          if (_tab == 'listings') ..._listingsPane(c, listings, visible, categories)
          else if (_tab == 'categories') ..._categoriesPane(c, categories, listings)
          else if (_tab == 'about') ..._aboutPane(c, company)
          else if (_tab == 'contacts') ..._contactsPane(c, company)
          else ..._reviewsPane(c, company),
        ],
      ),
    );
  }

  Widget _buildHero(OkiColors c, Company company) {
    final vip = company.isVipMagazine || company.isPremium;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 232),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.primary, c.onContainer]),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            if (company.coverImage != null && company.coverImage!.isNotEmpty)
              Positioned.fill(child: OkiImage(url: company.coverImage, fallbackColor: Colors.transparent, icon: Icons.storefront_rounded, iconSize: 46))
            else
              Positioned.fill(
                child: Center(child: Icon(Icons.storefront_rounded, size: 64, color: Colors.white.withValues(alpha: 0.16))),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withValues(alpha: 0.12), Colors.black.withValues(alpha: 0.38), Colors.black.withValues(alpha: 0.78)],
                    stops: const [0, 0.45, 1],
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: company.logo != null && company.logo!.isNotEmpty
                          ? OkiImage(url: company.logo, fallbackColor: Colors.white, icon: Icons.storefront_rounded, iconSize: 26)
                          : Text(
                              _companyInitial(company.name),
                              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: c.onContainer),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            company.category.isEmpty ? 'Магазин на OkiOk' : '${company.category} · магазин на OkiOk',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: 0.2, color: _heroMuted),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                child: Text(
                                  company.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.7, height: 1.12, color: _heroText),
                                ),
                              ),
                              if (company.isVerified)
                                const Padding(padding: EdgeInsets.only(left: 5, top: 4), child: Icon(Icons.verified_rounded, size: 18, color: _heroText)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (vip) const StoreBadge(label: 'VIP-магазин', icon: Icons.star_rounded, kind: 'vip'),
                    if (company.isRecommended && !vip)
                      const StoreBadge(label: 'Рекомендуем', icon: Icons.verified_outlined, kind: 'recommend'),
                    if (company.isPromoted) const StoreBadge(label: 'Реклама', icon: Icons.campaign_rounded, kind: 'promo'),
                    if (company.isVerified) const StoreBadge(label: 'Проверен', icon: Icons.verified_rounded, kind: 'verified'),
                  ],
                ),
                if (company.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    company.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, height: 1.5, color: Colors.white.withValues(alpha: 0.88)),
                  ),
                ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Кружок-шопс из ленты магазина: открывает `/shops?story=<id>`.
  Widget _storyThumb(OkiColors c, Map<String, dynamic> story) {
    final id = '${story['id'] ?? ''}';
    final caption = nonEmpty(story['caption']) ?? 'Шопс';
    final cover = nonEmpty(story['cover_image']);
    return SizedBox(
      width: 68,
      child: InkWell(
        onTap: id.isEmpty ? null : () => Navigator.of(context).pushNamed('/shops', arguments: {'story': id}),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          children: [
            Container(
              width: 58,
              height: 58,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [c.primary, c.warning]),
              ),
              child: Container(
                decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                padding: const EdgeInsets.all(2),
                child: ClipOval(
                  child: cover == null
                      ? ColoredBox(
                          color: c.low,
                          child: Icon(Icons.play_circle_outline_rounded, size: 22, color: c.muted),
                        )
                      : OkiImage(url: cover, fallbackColor: c.low, icon: Icons.play_circle_outline_rounded, iconSize: 20),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: c.muted)),
          ],
        ),
      ),
    );
  }

  Widget _metric(OkiColors c, String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outline.withValues(alpha: 0.7)),
      ),
      child: Column(
        children: [
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.15, color: c.text)),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.muted)),
        ],
      ),
    );
  }

  static const _sortOptions = <(String, String, IconData)>[
    ('new', 'Сначала новые', Icons.schedule_rounded),
    ('price_asc', 'Сначала дешёвые', Icons.south_rounded),
    ('price_desc', 'Сначала дорогие', Icons.north_rounded),
    ('popular', 'По популярности', Icons.local_fire_department_rounded),
  ];

  String _sortLabel(String id) {
    for (final o in _sortOptions) {
      if (o.$1 == id) return o.$2;
    }
    return 'Сначала новые';
  }

  /// Нижняя шторка выбора сортировки товаров.
  Future<void> _openSortSheet() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final c = ctx.oki;
        return Container(
          decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text('Сортировка товаров', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                      const Spacer(),
                      OkiCircleIconButton(icon: Icons.close_rounded, filled: false, onTap: () => Navigator.of(ctx).pop()),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final o in _sortOptions) ...[
                    InkWell(
                      onTap: () => Navigator.of(ctx).pop(o.$1),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: _sort == o.$1 ? c.primaryContainer : c.low,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: _sort == o.$1 ? c.primary.withValues(alpha: 0.5) : c.outline.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: _sort == o.$1 ? c.primary : c.container,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(o.$3, size: 18, color: _sort == o.$1 ? c.onPrimary : c.muted),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Text(
                                o.$2,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: _sort == o.$1 ? FontWeight.w700 : FontWeight.w500,
                                  color: _sort == o.$1 ? c.onContainer : c.text,
                                ),
                              ),
                            ),
                            if (_sort == o.$1) Icon(Icons.check_circle_rounded, size: 20, color: c.primary),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
    if (picked != null && picked != _sort && mounted) setState(() => _sort = picked);
  }

  /// Панель витрины: поиск + кнопка сортировки + лента категорий с количеством.
  Widget _productsToolbar(OkiColors c, List<Listing> all, List<String> categories) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.outline.withValues(alpha: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.isDark ? 0.0 : 0.045),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _searchField(c)),
              const SizedBox(width: 8),
              _sortButton(c),
            ],
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _categoryPill(
                    c,
                    label: 'Все товары',
                    count: all.length,
                    selected: _activeCategory.isEmpty,
                    onTap: () {
                      if (_activeCategory.isNotEmpty) setState(() => _activeCategory = '');
                    },
                  ),
                  for (final cat in categories) ...[
                    const SizedBox(width: 6),
                    _categoryPill(
                      c,
                      label: cat,
                      count: all.where((l) => l.categoryName == cat).length,
                      selected: _activeCategory == cat,
                      onTap: () => setState(() => _activeCategory = _activeCategory == cat ? '' : cat),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _searchField(OkiColors c) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(15)),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 19, color: c.primary),
          const SizedBox(width: 7),
          Expanded(
            child: TextField(
              controller: _queryCtrl,
              onChanged: (_) => setState(() {}),
              style: TextStyle(fontSize: 13.5, color: c.text),
              decoration: InputDecoration(
                hintText: 'Поиск по товарам',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                isDense: true,
                hintStyle: TextStyle(fontSize: 13.5, color: c.muted),
              ),
            ),
          ),
          if (_queryCtrl.text.isNotEmpty)
            InkWell(
              onTap: () {
                _queryCtrl.clear();
                setState(() {});
              },
              borderRadius: BorderRadius.circular(999),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(color: c.container, shape: BoxShape.circle),
                child: Icon(Icons.close_rounded, size: 14, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sortButton(OkiColors c) {
    return Tooltip(
      message: 'Сортировка: ${_sortLabel(_sort)}',
      child: InkWell(
        onTap: _openSortSheet,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.primary, c.onContainer]),
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(
                color: c.primary.withValues(alpha: c.isDark ? 0.35 : 0.25),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(Icons.swap_vert_rounded, size: 22, color: c.onPrimary),
              if (_sort != 'new')
                Positioned(
                  top: 9,
                  right: 9,
                  child: Container(width: 7, height: 7, decoration: BoxDecoration(color: c.onPrimary, shape: BoxShape.circle)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryPill(OkiColors c, {required String label, required int count, required bool selected, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.low,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.primary : c.outline.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? c.onPrimary : c.text),
            ),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: selected ? c.onPrimary.withValues(alpha: 0.22) : c.container,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, height: 1.25, color: selected ? c.onPrimary : c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _listingsPane(OkiColors c, List<Listing> all, List<Listing> visible, List<String> categories) {
    if (all.isEmpty) {
      return [
        OkiEmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'В магазине пока нет товаров',
          message: 'Товары появятся, когда магазин опубликует объявления.',
        ),
      ];
    }
    final hasFilter = _queryCtrl.text.trim().isNotEmpty || _activeCategory.isNotEmpty;
    return [
      _productsToolbar(c, all, categories),
      const SizedBox(height: 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 13, color: c.muted),
                  children: [
                    TextSpan(text: hasFilter ? 'Найдено ' : 'В магазине '),
                    TextSpan(
                      text: '${visible.length} ${plural(visible.length, 'товар', 'товара', 'товаров')}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: c.text),
                    ),
                    if (hasFilter) TextSpan(text: ' из ${all.length}'),
                  ],
                ),
              ),
            ),
            if (hasFilter)
              InkWell(
                onTap: () => setState(() {
                  _queryCtrl.clear();
                  _activeCategory = '';
                }),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.restart_alt_rounded, size: 15, color: c.primary),
                      const SizedBox(width: 3),
                      Text('Сбросить', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.primary)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (visible.isEmpty)
        OkiEmptyState(
          icon: Icons.search_off_rounded,
          title: 'Товары не найдены',
          message: 'Попробуйте изменить запрос или выбрать другую категорию.',
          actionLabel: 'Сбросить фильтры',
          onAction: () => setState(() {
            _queryCtrl.clear();
            _activeCategory = '';
          }),
        )
      else
        ListingGrid(listings: visible, shrinkWrap: true, physics: const NeverScrollableScrollPhysics()),
    ];
  }

  List<Widget> _categoriesPane(OkiColors c, List<String> categories, List<Listing> listings) {
    if (categories.isEmpty) {
      return [
        OkiCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.grid_view_rounded, size: 38, color: c.muted),
              const SizedBox(height: 10),
              Text('Категорий пока нет', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text)),
              const SizedBox(height: 6),
              Text(
                listings.isEmpty
                    ? 'Категории товаров появятся, когда магазин опубликует объявления.'
                    : 'Товары магазина распределены по общим разделам каталога.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
              ),
            ],
          ),
        ),
      ];
    }
    return [
      for (final cat in categories) ...[
        OkiCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          radius: 16,
          onTap: () => setState(() {
            _activeCategory = cat;
            _tab = 'listings';
          }),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.grid_view_rounded, size: 20, color: c.onContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cat, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
                    const SizedBox(height: 2),
                    Text(
                      '${listings.where((l) => l.categoryName == cat).length} ${plural(listings.where((l) => l.categoryName == cat).length, 'товар', 'товара', 'товаров')}',
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  List<Widget> _aboutPane(OkiColors c, Company company) {
    return [
      OkiCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Описание', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
            const SizedBox(height: 12),
            Text(
              company.description.isNotEmpty ? company.description : 'Магазин пока не добавил описание.',
              style: TextStyle(fontSize: 14, height: 1.65, color: company.description.isNotEmpty ? c.text : c.muted),
            ),
            if (company.workingHours.isNotEmpty) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 16, color: c.primary),
                  const SizedBox(width: 7),
                  Text('Режим работы', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.text)),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in company.workingHours.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.outline.withValues(alpha: 0.6))),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(e.key, style: TextStyle(fontSize: 11, color: c.muted, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(e.value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            if (company.address.isNotEmpty) ...[
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.location_on_outlined, size: 17, color: c.primary),
                  const SizedBox(width: 7),
                  Expanded(child: Text(company.address, style: TextStyle(fontSize: 13.5, height: 1.45, color: c.text))),
                ],
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => setState(() => _tab = 'contacts'),
              icon: const Icon(Icons.mail_outline_rounded, size: 17),
              label: const Text('Перейти к контактам'),
            ),
          ],
        ),
      ),
      if (_posts.isNotEmpty) ...[
        const SizedBox(height: 12),
        OkiCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Публикации', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
              const SizedBox(height: 6),
              for (var i = 0; i < _posts.length; i++) ...[
                if (i > 0) Divider(height: 18, color: c.outline.withValues(alpha: 0.5)),
                _postRow(c, _posts[i]),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  Widget _postRow(OkiColors c, Map<String, dynamic> post) {
    final media = post['media_urls'];
    final image = media is List && media.isNotEmpty ? '${media.first}' : null;
    final pinned = post['is_pinned'] == true;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (image != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(width: 52, height: 52, child: OkiImage(url: image, fallbackColor: c.low, icon: Icons.image_outlined, iconSize: 18)),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (pinned) ...[Icon(Icons.push_pin_rounded, size: 13, color: c.warning), const SizedBox(width: 4)],
                  Expanded(
                    child: Text(
                      '${post['title'] ?? 'Пост'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${post['content'] ?? ''}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, height: 1.4, color: c.muted),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.visibility_outlined, size: 11, color: c.muted),
                  const SizedBox(width: 3),
                  Text('${post['views'] ?? 0}', style: TextStyle(fontSize: 11, color: c.muted)),
                  const SizedBox(width: 8),
                  Text(formatDate(post['created_at']), style: TextStyle(fontSize: 11, color: c.muted)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _contactsPane(OkiColors c, Company company) {
    final rows = <(IconData, String, String)>[
      if (company.phone.isNotEmpty) (Icons.phone_outlined, 'Телефон', company.phone),
      if (company.email.isNotEmpty) (Icons.mail_outline_rounded, 'Email', company.email),
      if (company.website.isNotEmpty) (Icons.language_rounded, 'Сайт', company.website),
      if (company.city.isNotEmpty)
        (Icons.location_city_outlined, 'Город', [company.city, company.region].where((s) => s.isNotEmpty).join(', ')),
      if (company.address.isNotEmpty) (Icons.location_on_outlined, 'Адрес', company.address),
    ];
    return [
      OkiCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Контакты', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
            const SizedBox(height: 6),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Магазин пока не указал контакты.', style: TextStyle(fontSize: 13.5, color: c.muted)),
              ),
            for (var i = 0; i < rows.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: c.outline.withValues(alpha: 0.5))),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(11)),
                      child: Icon(rows[i].$1, size: 18, color: c.onContainer),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(rows[i].$2.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: c.muted)),
                          const SizedBox(height: 2),
                          Text(rows[i].$3, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      if (company.workingHours.isNotEmpty) ...[
        const SizedBox(height: 12),
        OkiCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('График работы', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
              const SizedBox(height: 10),
              for (final e in company.workingHours.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(child: Text(e.key, style: TextStyle(fontSize: 13.5, color: c.muted))),
                      Text(e.value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _reviewsPane(OkiColors c, Company company) {
    final reviews = company.reviewsCount;
    if (!_reviewsLoaded && !_reviewsLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadReviews(company);
      });
    }
    final real = _reviews;
    return [
      OkiCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Text(company.rating > 0 ? company.rating.toStringAsFixed(1) : '—', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.1, color: c.text)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < 5; i++)
                        Icon(i < company.rating.round() ? Icons.star_rounded : Icons.star_border_rounded, size: 17, color: const Color(0xFFE0A100)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('$reviews ${plural(reviews, 'отзыв', 'отзыва', 'отзывов')} покупателей', style: TextStyle(fontSize: 12.5, color: c.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (_reviewsLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
        )
      else if (real.isEmpty)
        OkiEmptyState(icon: Icons.rate_review_outlined, title: 'Отзывов пока нет', message: 'Станьте первым, кто оставит отзыв о магазине.')
      else
        for (final r in real) ...[
          Builder(builder: (_) {
            final rating = asDouble(r['rating']);
            final author = nonEmpty(r['reviewer_name']) ?? 'Покупатель';
            final title = nonEmpty(r['title']) ?? '';
            final comment = nonEmpty(r['comment']) ?? '';
            final response = nonEmpty(r['response']) ?? '';
            return OkiCard(
              padding: const EdgeInsets.all(14),
              radius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                        child: Text(initialsOf(author), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c.onContainer)),
                      ),
                      const SizedBox(width: 9),
                      Expanded(child: Text(author, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text))),
                      Row(
                        children: [
                          for (var s = 0; s < 5; s++)
                            Icon(s < rating.round() ? Icons.star_rounded : Icons.star_border_rounded, size: 14, color: const Color(0xFFE0A100)),
                        ],
                      ),
                    ],
                  ),
                  if (title.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
                  ],
                  if (comment.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(comment, style: TextStyle(fontSize: 13, height: 1.55, color: c.text)),
                  ],
                  if (response.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(11)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Ответ магазина', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.primary)),
                          const SizedBox(height: 3),
                          Text(response, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
        ],
    ];
  }
}

/// Открыть/создать магазин (`/dashboard/company`, `CompanyEditPage.tsx`):
/// простая форма витрины: название, категория, описание, контакты, обложка и график.
class CompanyEditPage extends StatefulWidget {
  const CompanyEditPage({super.key});

  @override
  State<CompanyEditPage> createState() => _CompanyEditPageState();
}

class _CompanyEditPageState extends State<CompanyEditPage> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _weekdays = TextEditingController(text: '09:00–21:00');
  final _saturday = TextEditingController(text: '10:00–20:00');
  final _sunday = TextEditingController(text: '10:00–18:00');
  String _category = '';
  String _logoUrl = '';
  String _coverUrl = '';
  bool _logoUploading = false;
  bool _coverUploading = false;
  String? _editingId;
  bool _loaded = false;
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final state = context.read<AppState>();
    final uid = state.user?.id;
    Company? existing;
    if (uid != null) {
      for (final c in state.companies) {
        if (c.userId == uid) {
          existing = c;
          break;
        }
      }
    }
    if (existing != null) {
      _editingId = existing.id;
      _name.text = existing.name;
      _category = existing.category;
      _description.text = existing.description;
      _phone.text = existing.phone;
      _email.text = existing.email;
      _website.text = existing.website;
      _address.text = existing.address;
      _city.text = existing.city;
      _logoUrl = existing.logo ?? '';
      _coverUrl = existing.coverImage ?? '';
      final h = existing.workingHours;
      _weekdays.text = h['Пн–Пт'] ?? h['Пн–Сб'] ?? h['Ежедневно'] ?? '09:00–21:00';
      _saturday.text = h['Сб'] ?? '10:00–20:00';
      _sunday.text = h['Вс'] ?? '10:00–18:00';
    }
  }

  @override
  void dispose() {
    for (final ctrl in [_name, _description, _phone, _email, _website, _address, _city, _weekdays, _saturday, _sunday]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  /// Выбор изображения с устройства и загрузка через `POST /upload`
  /// (как `handleLogoUpload` / `handleCoverUpload` в `CompanyEditPage.tsx`).
  Future<void> _pickCompanyImage({required bool cover}) async {
    if (_logoUploading || _coverUploading) return;
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Войдите, чтобы загрузить изображение', error: true);
      return;
    }
    XFile? file;
    try {
      file = cover
          ? await pickGalleryImage(maxWidth: 1600, maxHeight: 900, imageQuality: 86)
          : await pickGalleryImage(maxWidth: 512, maxHeight: 512, imageQuality: 90);
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
      return;
    }
    if (file == null || !mounted) return;
    setState(() {
      if (cover) {
        _coverUploading = true;
      } else {
        _logoUploading = true;
      }
    });
    try {
      final url = await uploadPickedFile(state: state, file: file);
      if (!mounted) return;
      setState(() {
        if (cover) {
          _coverUrl = url;
          _coverUploading = false;
        } else {
          _logoUrl = url;
          _logoUploading = false;
        }
      });
      showOkiToast(context, cover ? 'Обложка загружена' : 'Логотип загружен');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (cover) {
          _coverUploading = false;
        } else {
          _logoUploading = false;
        }
      });
      showOkiToast(context, 'Не удалось загрузить изображение: ${errorMessage(e)}', error: true);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final desc = _description.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Укажите название магазина (минимум 2 символа)');
      return;
    }
    if (desc.length < 10) {
      setState(() => _error = 'Опишите магазин — минимум 10 символов');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final hours = <String, String>{
      'Пн–Пт': _weekdays.text.trim().isEmpty ? '09:00–21:00' : _weekdays.text.trim(),
      'Сб': _saturday.text.trim().isEmpty ? '10:00–20:00' : _saturday.text.trim(),
      'Вс': _sunday.text.trim().isEmpty ? 'выходной' : _sunday.text.trim(),
    };
    final state = context.read<AppState>();
    try {
      final company = await state.saveCompany(
        id: _editingId,
        name: name,
        category: _category,
        description: desc,
        phone: _phone.text.trim(),
        email: _email.text.trim(),
        website: _website.text.trim(),
        address: _address.text.trim(),
        city: _city.text.trim(),
        logo: _logoUrl.trim().isEmpty ? null : _logoUrl.trim(),
        coverImage: _coverUrl.trim().isEmpty ? null : _coverUrl.trim(),
        workingHours: hours,
      );
      if (!mounted) return;
      setState(() => _saving = false);
      showOkiToast(context, 'Витрина магазина сохранена');
      Navigator.of(context).pushReplacementNamed('/company/${company.slug}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    if (!state.isLoggedIn) {
      return AppShell(
        activePath: '/dashboard',
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(OkiMetrics.pagePadding),
            child: OkiEmptyState(
              icon: Icons.storefront_rounded,
              title: 'Откройте свой магазин',
              message: 'Войдите в аккаунт, чтобы создать витрину магазина на OkiOk.',
              actionLabel: 'Войти',
              onAction: () => Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': '/dashboard/company'}),
            ),
          ),
        ),
      );
    }
    final categories = state.rootCategories.map((e) => e.name).toList();
    final currentCategory = categories.contains(_category) ? _category : '';

    return AppShell(
      activePath: '/dashboard',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 18, OkiMetrics.pagePadding, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Личный кабинет', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                    const SizedBox(height: 4),
                    Text(
                      _editingId == null ? 'Открыть магазин' : 'Витрина магазина',
                      style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pushReplacementNamed('/dashboard'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: c.low,
                  side: BorderSide(color: c.outline.withValues(alpha: 0.6)),
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                child: const Text('В кабинет'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Заполните витрину — она появится в каталоге магазинов и будет доступна по короткой ссылке.',
            style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted),
          ),
          const SizedBox(height: 16),
          if (_editingId != null) ...[
            OkiCard(
              padding: const EdgeInsets.all(13),
              radius: 16,
              onTap: () => Navigator.of(context).pushNamed('/dashboard/workspace'),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
                    alignment: Alignment.center,
                    child: Icon(Icons.space_dashboard_outlined, size: 20, color: c.onContainer),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Кабинет компании', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
                        const SizedBox(height: 2),
                        Text(
                          'Обзор, отзывы, сотрудники, аналитика и услуги',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, height: 1.35, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(color: c.errorBg, borderRadius: BorderRadius.circular(13), border: Border.all(color: c.error.withValues(alpha: 0.35))),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 18, color: c.error),
                  const SizedBox(width: 9),
                  Expanded(child: Text(_error!, style: TextStyle(fontSize: 13, color: c.error, fontWeight: FontWeight.w500))),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          OkiLabeledField(
            label: 'Название магазина',
            child: TextField(controller: _name, decoration: const InputDecoration(hintText: 'Например, «ТехноМир»')),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Категория',
            hint: 'Основное направление магазина — показывается в карточке каталога.',
            child: DropdownButtonFormField<String>(
              initialValue: currentCategory,
              isExpanded: true,
              decoration: const InputDecoration(hintText: 'Выберите категорию'),
              dropdownColor: c.card,
              style: TextStyle(fontSize: 14, color: c.text),
              onChanged: (v) => setState(() => _category = v ?? ''),
              items: [
                const DropdownMenuItem(value: '', child: Text('Без категории')),
                for (final name in categories) DropdownMenuItem(value: name, child: Text(name)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Описание',
            hint: 'Расскажите, что продаёте, чем отличаетесь и как доставляете заказы.',
            child: TextField(
              controller: _description,
              maxLines: 5,
              minLines: 4,
              style: TextStyle(fontSize: 14, height: 1.45, color: c.text),
              decoration: const InputDecoration(hintText: 'Чем занимается магазин…'),
            ),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Телефон',
            optional: true,
            child: TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(hintText: '+7 (900) 000-00-00')),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Email',
            optional: true,
            child: TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: 'shop@example.ru')),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Сайт',
            optional: true,
            child: TextField(controller: _website, keyboardType: TextInputType.url, decoration: const InputDecoration(hintText: 'example.ru')),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Адрес',
            optional: true,
            child: TextField(controller: _address, decoration: const InputDecoration(hintText: 'Город, улица, дом')),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Город',
            optional: true,
            child: TextField(controller: _city, decoration: const InputDecoration(hintText: 'Москва')),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Логотип',
            hint: 'Квадратное изображение — показывается в каталоге магазинов и на витрине.',
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 80,
                    height: 80,
                    child: _logoUrl.isEmpty
                        ? Container(
                            color: c.low,
                            alignment: Alignment.center,
                            child: Icon(Icons.storefront_rounded, size: 26, color: c.muted),
                          )
                        : OkiImage(url: _logoUrl, fallbackColor: c.low, icon: Icons.storefront_rounded, iconSize: 24),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _logoUploading || _coverUploading || _saving ? null : () => _pickCompanyImage(cover: false),
                    icon: _logoUploading
                        ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
                        : const Icon(Icons.upload_rounded, size: 18),
                    label: Text(_logoUploading ? 'Загрузка…' : (_logoUrl.isEmpty ? 'Загрузить' : 'Заменить')),
                  ),
                ),
                if (_logoUrl.isNotEmpty && !_logoUploading) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Удалить логотип',
                    onPressed: _saving ? null : () => setState(() => _logoUrl = ''),
                    icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Обложка',
            hint: 'Широкое изображение для шапки витрины (рекомендуем 1200×540).',
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 128,
                    height: 76,
                    child: _coverUrl.isEmpty
                        ? Container(
                            color: c.low,
                            alignment: Alignment.center,
                            child: Icon(Icons.storefront_rounded, size: 26, color: c.muted),
                          )
                        : OkiImage(url: _coverUrl, fallbackColor: c.low, icon: Icons.storefront_rounded, iconSize: 24),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _coverUploading || _logoUploading || _saving ? null : () => _pickCompanyImage(cover: true),
                    icon: _coverUploading
                        ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
                        : const Icon(Icons.upload_rounded, size: 18),
                    label: Text(_coverUploading ? 'Загрузка…' : (_coverUrl.isEmpty ? 'Загрузить' : 'Заменить')),
                  ),
                ),
                if (_coverUrl.isNotEmpty && !_coverUploading) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Удалить обложку',
                    onPressed: _saving ? null : () => setState(() => _coverUrl = ''),
                    icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('График работы', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.text)),
          const SizedBox(height: 10),
          _hoursRow(c, 'Пн–Пт', _weekdays),
          const SizedBox(height: 10),
          _hoursRow(c, 'Суббота', _saturday),
          const SizedBox(height: 10),
          _hoursRow(c, 'Воскресенье', _sunday),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.storefront_rounded, size: 18),
            label: Text(_saving ? 'Сохраняем…' : (_editingId == null ? 'Создать магазин' : 'Сохранить изменения')),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _saving ? null : () => Navigator.of(context).pushReplacementNamed('/dashboard'),
            child: const Text('Отмена'),
          ),
        ],
      ),
    );
  }

  Widget _hoursRow(OkiColors c, String label, TextEditingController ctrl) {
    return Row(
      children: [
        SizedBox(width: 108, child: Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text))),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(controller: ctrl, style: TextStyle(fontSize: 14, color: c.text), decoration: const InputDecoration(hintText: '09:00–21:00')),
        ),
      ],
    );
  }
}

/// Вступление в компанию по коду приглашения (`CompanyJoinPage.tsx`).
class CompanyJoinPage extends StatefulWidget {
  const CompanyJoinPage({super.key, required this.code});

  final String code;

  @override
  State<CompanyJoinPage> createState() => _CompanyJoinPageState();
}

class _CompanyJoinPageState extends State<CompanyJoinPage> {
  String _state = 'loading';
  String _message = '';

  @override
  void initState() {
    super.initState();
    _join();
  }

  /// Реальное принятие приглашения: `POST /companies/join/:code`.
  /// Раньше страница просто ждала таймер и показывала успех, ничего не делая.
  Future<void> _join() async {
    final state = context.read<AppState>();
    final code = widget.code.trim();
    if (code.isEmpty) {
      setState(() {
        _state = 'error';
        _message = 'Приглашение недействительно';
      });
      return;
    }
    if (!state.isLoggedIn) {
      setState(() {
        _state = 'error';
        _message = 'Войдите в аккаунт, чтобы принять приглашение';
      });
      return;
    }
    try {
      final r = await state.api.joinCompany(code);
      if (!mounted) return;
      final msg = (r['message'] ?? '').toString();
      setState(() {
        _state = 'done';
        _message = msg.isNotEmpty ? msg : 'Вы вступили в компанию';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = 'error';
        _message = e is ApiException ? e.message : 'Приглашение недействительно или истекло';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => r.isFirst)),
        title: const Text('Приглашение в компанию'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.outline.withValues(alpha: 0.7)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_state == 'loading') ...[
                  const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3)),
                  const SizedBox(height: 16),
                  Text('Проверяем приглашение…', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
                  const SizedBox(height: 6),
                  Text('Это займёт пару секунд.', style: TextStyle(fontSize: 13.5, color: c.muted)),
                ] else if (_state == 'done') ...[
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(color: c.successBg, shape: BoxShape.circle),
                    child: Icon(Icons.check_circle_outline_rounded, size: 36, color: c.success),
                  ),
                  const SizedBox(height: 16),
                  Text('Вы в компании!', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: c.text)),
                  const SizedBox(height: 8),
                  Text(_message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted)),
                  const SizedBox(height: 18),
                  FilledButton(onPressed: () => Navigator.of(context).pushReplacementNamed('/dashboard'), child: const Text('Перейти в кабинет')),
                ] else ...[
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(color: c.errorBg, shape: BoxShape.circle),
                    child: Icon(Icons.highlight_off_rounded, size: 36, color: c.error),
                  ),
                  const SizedBox(height: 16),
                  Text('Приглашение недействительно', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: c.text)),
                  const SizedBox(height: 8),
                  Text(_message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted)),
                  const SizedBox(height: 8),
                  Text(
                    'Ссылка могла истечь (действует 7 дней) или уже быть использована. Попросите владельца компании выслать новую.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, height: 1.5, color: c.muted),
                  ),
                  const SizedBox(height: 18),
                  OutlinedButton(onPressed: () => Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => r.isFirst), child: const Text('На главную')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
