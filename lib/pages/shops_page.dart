import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_config.dart';
import '../core/formatters.dart';
import '../data/api_client.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/shop_comments_sheet.dart';
import '../widgets/shop_video_player.dart';

const _ink = Color(0xFF080B12);
const _ink900 = Color(0xFF111722);
const _cream = Color(0xFFFFF8E7);
const _cream70 = Color(0xB3FFF8E7);
const _cream50 = Color(0x80FFF8E7);
const _gold = Color(0xFFE8B84B);

/// Один слайд ленты шопсов.
class ShopFeedItem {
  ShopFeedItem({
    required this.id,
    required this.mediaUrl,
    required this.caption,
    required this.ownerName,
    required this.ownerAvatar,
    required this.isCompany,
    required this.isVerified,
    required this.productTitle,
    required this.productPrice,
    required this.productImage,
    required this.price,
    required this.listingId,
    required this.category,
    required this.likes,
    required this.repliesCount,
    this.ownerId = '',
    this.ownerUserId = '',
    this.ownerSlug,
    this.productSlug = '',
    this.productCompanyCategory = '',
    this.views = 0,
    this.liked = false,
    this.subscribed = false,
    this.canCommentAsCompany = false,
    this.isOutOfStock = false,
    this.mediaType = 'video',
    this.coverImage,
    this.videoUrl,
  });

  final String id;
  final String? mediaUrl;
  final String? videoUrl;
  final String caption;
  final String ownerName;
  final String ownerId;
  final String ownerUserId;
  final String? ownerSlug;
  final String? ownerAvatar;
  final bool isCompany;
  final bool isVerified;
  final String productTitle;
  final String productPrice;
  final String? productImage;
  final double price;
  final String listingId;
  final String productSlug;
  final String productCompanyCategory;
  final String category;
  final String mediaType;
  final String? coverImage;
  final bool canCommentAsCompany;
  int likes;
  int repliesCount;
  int views;
  bool liked;
  bool subscribed;
  bool isOutOfStock;
}

/// Полноэкранная лента шопсов (`ShopsPage.tsx` + `ShopsViewer.tsx`).
class ShopsPage extends StatefulWidget {
  const ShopsPage({super.key, this.startStoryId});

  final String? startStoryId;

  @override
  State<ShopsPage> createState() => _ShopsPageState();
}

class _ShopsPageState extends State<ShopsPage> {
  static const int _pageSize = 10;

  String _tab = 'foryou';
  String _cityFilter = '';
  String _categoryFilter = '';
  final List<ShopFeedItem> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _offset = 0;
  String? _error;
  bool _fetching = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  Future<void> _initialLoad() async {
    await _loadFeed(reset: true);
    await _ensureStartItem();
  }

  /// Лента шопсов из API (`GET /stories/shops/feed`).
  ///
  /// Сброс (смена вкладки/фильтра) не блокируется уже идущим запросом:
  /// поколение отсекает запоздалый ответ старой ленты, иначе быстрый
  /// переключатель вкладок показывал бы чужую выдачу.
  Future<void> _loadFeed({required bool reset}) async {
    if (!mounted) return;
    if (!reset && (_fetching || !_hasMore)) return;
    final state = context.read<AppState>();
    final generation = reset ? ++_generation : _generation;
    _fetching = true;
    if (reset) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _items.clear();
        _offset = 0;
        _hasMore = false;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final page = await state.api.fetchShopsFeedPage(
        tab: _tab,
        city: _cityFilter.isEmpty ? null : _cityFilter,
        categoryId: _categoryFilter.isEmpty ? null : _categoryFilter,
        viewerCity: state.city,
        offset: reset ? 0 : _offset,
        limit: _pageSize,
      );
      if (!mounted || generation != _generation) return;
      final rows = ApiClient.asList(page['stories']);
      final mapped = rows
          .map(_fromApiFeed)
          .where((e) => e.id.isNotEmpty)
          .toList();
      final seen = {for (final item in _items) item.id};
      final fresh = mapped.where((item) => !seen.contains(item.id)).toList();
      setState(() {
        _items.addAll(fresh);
        _offset = (page['next_offset'] is num)
            ? (page['next_offset'] as num).toInt()
            : _items.length;
        _hasMore = page['has_more'] == true;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) _error = errorMessage(e);
      });
      if (!reset) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (generation == _generation) _fetching = false;
    }
  }

  /// Deep-link `/shops?story=<id>`: догружаем страницы, пока шопс не найдётся.
  Future<void> _ensureStartItem() async {
    final start = widget.startStoryId;
    if (start == null || start.isEmpty) return;
    for (var attempt = 0; attempt < 5; attempt++) {
      if (!mounted || !_hasMore) return;
      if (_items.any((item) => item.id == start)) return;
      final before = _items.length;
      await _loadFeed(reset: false);
      if (_items.length == before) return;
    }
  }

  ShopFeedItem _fromApiFeed(Map<String, dynamic> j) {
    final owner = j['owner'] is Map
        ? Map<String, dynamic>.from(j['owner'] as Map)
        : const <String, dynamic>{};
    final product = j['product'] is Map
        ? Map<String, dynamic>.from(j['product'] as Map)
        : null;
    final likes = j['likes'] is Map
        ? Map<String, dynamic>.from(j['likes'] as Map)
        : const <String, dynamic>{};
    final mediaType = '${j['media_type'] ?? 'video'}';
    final cover = nonEmpty(j['cover_image']);
    final price = product == null ? 0.0 : asDouble(product['price']);
    return ShopFeedItem(
      id: '${j['id'] ?? ''}',
      // В ленте шопс — видео. Обложка служит постером до старта плеера,
      // а сам ролик играет встроенно из videoUrl.
      mediaUrl: mediaType == 'video' ? cover : nonEmpty(j['media_url']),
      videoUrl: nonEmpty(j['media_url']),
      coverImage: cover,
      mediaType: mediaType,
      caption: '${j['caption'] ?? ''}',
      ownerName: '${owner['name'] ?? 'OkiOk'}',
      ownerId: '${owner['id'] ?? ''}',
      ownerUserId: '${owner['user_id'] ?? ''}',
      ownerSlug: nonEmpty(owner['slug']),
      ownerAvatar: nonEmpty(owner['avatar']),
      isCompany: '${j['kind'] ?? ''}' == 'company',
      isVerified: asBool(owner['is_verified']),
      canCommentAsCompany: owner['can_comment_as_company'] == true,
      productTitle: product == null ? '' : '${product['title'] ?? ''}',
      productPrice: product == null ? '' : formatPrice(price),
      productImage: product == null ? null : nonEmpty(product['image']),
      productSlug: product == null ? '' : '${product['slug'] ?? ''}',
      productCompanyCategory: product == null
          ? ''
          : '${product['company_category_name'] ?? ''}',
      price: price,
      listingId: product == null ? '' : '${product['id'] ?? ''}',
      category: product == null
          ? ''
          : '${product['company_category_name'] ?? ''}',
      likes: asInt(likes['count']),
      liked: likes['liked'] == true,
      repliesCount: asInt(j['replies_count']),
      subscribed: j['subscribed'] == true,
      views: asInt(j['views']),
      isOutOfStock: j['is_out_of_stock'] == true,
    );
  }

  void _reloadFeed() {
    _loadFeed(reset: true);
  }

  Future<void> _openFilters(AppState state) async {
    final cities = state.cities;
    final categories = state.categories;
    String city = _cityFilter;
    String cat = _categoryFilter;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _ink900,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            Widget chip(String label, bool active, VoidCallback onTap) {
              return InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: active ? _gold : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: active ? _gold : Colors.white24),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: active ? _ink : _cream70,
                    ),
                  ),
                ),
              );
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                17,
                8,
                17,
                17 + MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.tune_rounded, size: 17, color: _cream),
                        const SizedBox(width: 7),
                        const Expanded(
                          child: Text(
                            'Фильтры',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: _cream,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setSheet(() {
                            city = '';
                            cat = '';
                          }),
                          child: const Text(
                            'Сбросить',
                            style: TextStyle(fontSize: 12.5, color: _cream70),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 14,
                          color: _cream70,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Город продавца',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _cream70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        chip(
                          'Все города',
                          city.isEmpty,
                          () => setSheet(() => city = ''),
                        ),
                        for (final ct in cities.take(30))
                          chip(
                            ct,
                            city == ct,
                            () => setSheet(() => city = city == ct ? '' : ct),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(
                          Icons.sell_outlined,
                          size: 14,
                          color: _cream70,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Категория товара',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _cream70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        chip(
                          'Все категории',
                          cat.isEmpty,
                          () => setSheet(() => cat = ''),
                        ),
                        for (final c in categories.where(
                          (c) => c.parentId == null,
                        ))
                          chip(
                            c.name,
                            cat == c.id,
                            () => setSheet(() => cat = cat == c.id ? '' : c.id),
                          ),
                      ],
                    ),
                    if (cat.isNotEmpty &&
                        categories.any((c) => c.parentId == cat)) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final c in categories.where(
                            (c) => c.parentId == cat,
                          ))
                            chip(
                              c.name,
                              false,
                              () => setSheet(() => cat = c.id),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text(
                          'Применить',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (applied == true && mounted) {
      _cityFilter = city;
      _categoryFilter = cat;
      _reloadFeed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    String categoryName = '';
    if (_categoryFilter.isNotEmpty) {
      for (final c in state.categories) {
        if (c.id == _categoryFilter) {
          categoryName = c.name;
          break;
        }
      }
    }
    return _ShopsViewer(
      items: _items,
      tab: _tab,
      cityFilter: _cityFilter,
      categoryFilter: categoryName.isNotEmpty
          ? categoryName
          : (_categoryFilter.isEmpty ? '' : 'Категория'),
      loading: _loading,
      loadingMore: _loadingMore,
      hasMore: _hasMore,
      error: _error,
      onTab: (v) {
        if (_tab == v) return;
        setState(() => _tab = v);
        _reloadFeed();
      },
      onFilters: () => _openFilters(state),
      onClearFilters: () {
        _cityFilter = '';
        _categoryFilter = '';
        _reloadFeed();
      },
      onRetry: _reloadFeed,
      onLoadMore: () => _loadFeed(reset: false),
      startId: widget.startStoryId,
    );
  }
}

class _ShopsViewer extends StatefulWidget {
  const _ShopsViewer({
    required this.items,
    required this.tab,
    required this.cityFilter,
    required this.categoryFilter,
    required this.loading,
    required this.loadingMore,
    required this.hasMore,
    required this.error,
    required this.onTab,
    required this.onFilters,
    required this.onClearFilters,
    required this.onRetry,
    required this.onLoadMore,
    this.startId,
  });

  final List<ShopFeedItem> items;
  final String tab;
  final String cityFilter;
  final String categoryFilter;
  final bool loading;
  final bool loadingMore;
  final bool hasMore;
  final String? error;
  final ValueChanged<String> onTab;
  final VoidCallback onFilters;
  final VoidCallback onClearFilters;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;
  final String? startId;

  @override
  State<_ShopsViewer> createState() => _ShopsViewerState();
}

class _ShopsViewerState extends State<_ShopsViewer> {
  late PageController _controller;
  int _active = 0;
  bool _startResolved = false;
  Timer? _viewTimer;
  String? _scheduledId;
  final Set<String> _viewed = {};

  @override
  void initState() {
    super.initState();
    var initial = 0;
    final start = widget.startId;
    if (start != null && start.isNotEmpty) {
      final idx = widget.items.indexWhere(
        (e) => e.id == start || e.listingId == start || e.id == 'shop-$start',
      );
      if (idx >= 0) {
        initial = idx;
        _startResolved = true;
      }
    }
    _active = initial;
    _controller = PageController(initialPage: initial);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleView());
  }

  @override
  void didUpdateWidget(covariant _ShopsViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.isEmpty) return;
    final start = widget.startId;
    if (!_startResolved && start != null && start.isNotEmpty) {
      final idx = widget.items.indexWhere(
        (e) => e.id == start || e.listingId == start || e.id == 'shop-$start',
      );
      if (idx >= 0) {
        _startResolved = true;
        _active = idx;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _controller.hasClients) _controller.jumpToPage(idx);
        });
        return;
      }
    }
    if (_active >= widget.items.length) {
      _active = widget.items.length - 1;
    }
    // Список ленты мутируется на месте, поэтому oldWidget.items.length
    // здесь не отличался бы от нового. Сверяем id активного слайда.
    _scheduleView();
  }

  @override
  void dispose() {
    _viewTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Просмотр считаем один раз на шопс за сессию, спустя секунду показа
  /// (как `ShopsViewer.tsx`). Сервер сам решает, уникален ли просмотр.
  void _scheduleView() {
    if (!mounted || widget.items.isEmpty) return;
    final item = widget.items[_active.clamp(0, widget.items.length - 1)];
    if (item.id.isEmpty || _viewed.contains(item.id)) return;
    // Повторные перестройки не должны отодвигать отсчёт заново.
    if (_scheduledId == item.id && (_viewTimer?.isActive ?? false)) return;
    _scheduledId = item.id;
    _viewTimer?.cancel();
    _viewTimer = Timer(const Duration(milliseconds: 1200), () async {
      if (!mounted || _viewed.contains(item.id)) return;
      _viewed.add(item.id);
      try {
        final state = context.read<AppState>();
        final views = item.isCompany
            ? await state.api.recordCompanyStoryView(item.id)
            : await state.api.recordUserStoryView(item.id);
        if (!mounted) return;
        setState(() => item.views = views);
      } catch (_) {
        // Просмотр не критичен: ленту не прерываем.
      }
    });
  }

  void _onPageChanged(int index) {
    setState(() => _active = index);
    _scheduleView();
    if (widget.hasMore && index >= widget.items.length - 3) widget.onLoadMore();
  }

  Future<bool> _requireLogin() async {
    final state = context.read<AppState>();
    if (state.isLoggedIn) return true;
    await Navigator.of(
      context,
    ).pushNamed('/signin', arguments: {'next': '/shops'});
    if (!mounted) return false;
    return context.read<AppState>().isLoggedIn;
  }

  Future<void> _toggleFollow(ShopFeedItem item) async {
    final state = context.read<AppState>();
    final isCompany = item.isCompany;
    final targetId = isCompany ? item.ownerId : item.ownerUserId;
    if (targetId.isEmpty) return;
    if (item.ownerUserId.isNotEmpty && item.ownerUserId == state.user?.id) {
      return;
    }
    if (!await _requireLogin() || !mounted) return;
    final next = !item.subscribed;
    setState(() => item.subscribed = next);
    try {
      final api = context.read<AppState>().api;
      if (isCompany) {
        if (next) {
          await api.subscribeCompany(targetId);
        } else {
          await api.unsubscribeCompany(targetId);
        }
      } else {
        if (next) {
          await api.subscribeUser(targetId);
        } else {
          await api.unsubscribeUser(targetId);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => item.subscribed = !next);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _toggleLike(ShopFeedItem item) async {
    if (!await _requireLogin() || !mounted || item.id.isEmpty) return;
    final wasLiked = item.liked;
    final prev = item.likes;
    setState(() {
      item.liked = !wasLiked;
      item.likes = (prev + (wasLiked ? -1 : 1)).clamp(0, 1 << 31).toInt();
    });
    try {
      final r = await context.read<AppState>().api.toggleStoryLike(
        item.isCompany ? 'company' : 'user',
        item.id,
      );
      if (!mounted) return;
      final liked = r['liked'] == true;
      setState(() {
        item.liked = liked;
        item.likes = (prev + (liked ? 1 : -1)).clamp(0, 1 << 31).toInt();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        item.liked = wasLiked;
        item.likes = prev;
      });
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _messageSeller(ShopFeedItem item) async {
    if (item.isOutOfStock) {
      showOkiToast(context, 'Товар закончился у продавца', error: true);
      return;
    }
    if (item.listingId.isEmpty) {
      showOkiToast(context, 'У шопса нет привязанного товара', error: true);
      return;
    }
    if (!await _requireLogin() || !mounted) return;
    try {
      final id = await context.read<AppState>().api.findOrCreateConversation(
        listingId: item.listingId,
        userId: item.ownerUserId.isEmpty ? null : item.ownerUserId,
      );
      if (!mounted) return;
      if (id == null || id.isEmpty) {
        showOkiToast(context, 'Не удалось открыть чат', error: true);
        return;
      }
      Navigator.of(context).pushNamed('/messages/$id');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  void _share(ShopFeedItem item) {
    final path = '/shops?story=${item.id}';
    final absolute = AppConfig.absolute(path);
    Clipboard.setData(ClipboardData(text: absolute.isEmpty ? path : absolute));
    showOkiToast(context, 'Ссылка на шопс скопирована');
  }

  Future<void> _openComments(ShopFeedItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xF20B1019),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => ShopCommentsSheet(
        storyId: item.id,
        isCompanyStory: item.isCompany,
        ownerName: item.ownerName,
        ownerAvatar: item.ownerAvatar,
        canCommentAsCompany: item.canCommentAsCompany,
        initialCount: item.repliesCount,
        onCountChange: (count) {
          if (!mounted) return;
          setState(() => item.repliesCount = count);
        },
      ),
    );
  }

  void _openAuthor(ShopFeedItem item) {
    if (item.isCompany &&
        item.ownerSlug != null &&
        item.ownerSlug!.isNotEmpty) {
      Navigator.of(context).pushNamed('/company/${item.ownerSlug}');
    } else if (item.ownerUserId.isNotEmpty) {
      Navigator.of(context).pushNamed('/store/${item.ownerUserId}');
    }
  }

  Future<void> _reportStory(ShopFeedItem item) async {
    if (!await _requireLogin()) return;
    if (!mounted) return;
    const reasons = [
      'Спам',
      'Мошенничество',
      'Запрещённый товар',
      'Неполные или ложные данные',
      'Другое',
    ];
    var reason = reasons.first;
    final details = TextEditingController();
    final c = context.oki;
    final submit = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: c.surface,
          title: Text(
            'Жалоба на шопс',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Модератор проверит ролик и товар.',
                  style: TextStyle(fontSize: 13, height: 1.45, color: c.muted),
                ),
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
                const SizedBox(height: 10),
                TextField(
                  controller: details,
                  maxLines: 3,
                  maxLength: 1000,
                  style: TextStyle(fontSize: 13.5, color: c.text),
                  decoration: const InputDecoration(
                    hintText: 'Что именно нарушает правила? (необязательно)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Отправить'),
            ),
          ],
        ),
      ),
    );
    final text = details.text.trim();
    details.dispose();
    if (submit != true || !mounted) return;
    try {
      await context.read<AppState>().api.createComplaint(
        targetType: 'story',
        targetId: item.id,
        reason: reason,
        details: text.isEmpty ? null : text,
      );
      if (!mounted) return;
      showOkiToast(context, 'Жалоба отправлена на рассмотрение');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final topPad = MediaQuery.paddingOf(context).top;
    final state = context.watch<AppState>();
    final isEmpty = items.isEmpty && !widget.loading && widget.error == null;

    return Scaffold(
      backgroundColor: _ink,
      body: Stack(
        children: [
          if (widget.loading && items.isEmpty)
            const _FeedMessage(
              icon: Icons.play_circle_outline_rounded,
              title: 'Загружаем шопсы…',
              subtitle: 'Секунду — подбираем ленту',
              spinner: true,
            )
          else if (widget.error != null && items.isEmpty)
            _FeedMessage(
              icon: Icons.cloud_off_rounded,
              title: 'Не удалось загрузить ленту',
              subtitle: widget.error!,
              actionLabel: 'Повторить',
              onAction: widget.onRetry,
            )
          else if (isEmpty)
            _FeedMessage(
              icon: widget.tab == 'following'
                  ? Icons.people_outline_rounded
                  : Icons.play_circle_outline_rounded,
              title: widget.tab == 'following'
                  ? (state.isLoggedIn
                        ? 'В подписках пока нет шопсов'
                        : 'Войдите, чтобы видеть шопсы подписок')
                  : 'Пока нет активных шопсов',
              subtitle: widget.tab == 'following'
                  ? 'Подпишитесь на магазины в каталоге — их ролики появятся здесь.'
                  : 'Загляните позже или выберите другую категорию.',
              actionLabel:
                  widget.cityFilter.isNotEmpty ||
                      widget.categoryFilter.isNotEmpty ||
                      widget.tab != 'foryou'
                  ? 'Показать все шопсы'
                  : null,
              onAction: () {
                widget.onClearFilters();
                widget.onTab('foryou');
              },
            )
          else
            PageView.builder(
              controller: _controller,
              scrollDirection: Axis.vertical,
              itemCount: items.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, i) {
                final item = items[i];
                return _ShopSlide(
                  item: item,
                  isActive: i == _active,
                  onLike: () => _toggleLike(item),
                  onFollow: () => _toggleFollow(item),
                  onComments: () => _openComments(item),
                  onShare: () => _share(item),
                  onMessage: () => _messageSeller(item),
                  onAuthor: () => _openAuthor(item),
                  onReport: () => _reportStory(item),
                  onProduct: () {
                    final slug = item.productSlug.isNotEmpty
                        ? item.productSlug
                        : item.listingId;
                    if (slug.isEmpty) return;
                    Navigator.of(context).pushNamed('/product/$slug');
                  },
                );
              },
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(
                top: topPad + 6,
                left: 12,
                right: 12,
                bottom: 10,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC000000), Colors.transparent],
                ),
              ),
              child: Row(
                children: [
                  _circleBtn(
                    Icons.arrow_back_rounded,
                    () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _tabBtn(
                              'Для вас',
                              widget.tab == 'foryou',
                              () => widget.onTab('foryou'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _tabBtn(
                              'Подписки',
                              widget.tab == 'following',
                              () => widget.onTab('following'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _circleBtn(Icons.tune_rounded, widget.onFilters),
                      if (widget.cityFilter.isNotEmpty ||
                          widget.categoryFilter.isNotEmpty)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: _gold,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (widget.loadingMore)
            Positioned(
              bottom: 28,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: _cream70,
                        ),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'ещё шопсы',
                        style: TextStyle(fontSize: 11, color: _cream70),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: const Color(0x66000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 21, color: _cream),
        ),
      ),
    );
  }

  Widget _tabBtn(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: active ? _cream : _cream50,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: active ? 24 : 0,
              height: 2.5,
              decoration: BoxDecoration(
                color: _gold,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedMessage extends StatelessWidget {
  const _FeedMessage({
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.spinner = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool spinner;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinner)
              const SizedBox(
                width: 42,
                height: 42,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: _gold,
                ),
              )
            else
              Icon(icon, size: 56, color: _cream50),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: _cream,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: _cream50,
                ),
              ),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _ink,
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShopSlide extends StatelessWidget {
  const _ShopSlide({
    required this.item,
    required this.isActive,
    required this.onLike,
    required this.onFollow,
    required this.onComments,
    required this.onShare,
    required this.onMessage,
    required this.onAuthor,
    required this.onReport,
    required this.onProduct,
  });

  final ShopFeedItem item;

  /// Активный слайд ленты: только он держит встроенный видеоплеер.
  final bool isActive;
  final VoidCallback onLike;
  final VoidCallback onFollow;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onMessage;
  final VoidCallback onAuthor;
  final VoidCallback onReport;
  final VoidCallback onProduct;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final avatarUrl = item.ownerAvatar;
    final userId = context.watch<AppState>().user?.id ?? '';
    final isOwn =
        userId.isNotEmpty &&
        (item.ownerUserId == userId || item.ownerId == userId);
    // Подписка есть и на магазины, и на обычных продавцов (миграция 136).
    final followTarget = item.isCompany ? item.ownerId : item.ownerUserId;
    final canFollow = !isOwn && followTarget.isNotEmpty;
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: _ink900, child: _media()),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x99000000), Colors.transparent],
                stops: [0, 0.22],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Color(0xE6000000),
                  Color(0x66000000),
                  Colors.transparent,
                ],
                stops: [0, 0.32, 0.65],
              ),
            ),
          ),
          Positioned(
            right: 10,
            bottom: bottomPad + 190,
            child: Column(
              children: [
                _ownerRailBadge(
                  item,
                  onAuthor: onAuthor,
                  onFollow: canFollow ? onFollow : null,
                ),
                const SizedBox(height: 14),
                _railBtn(
                  item.liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  onTap: onLike,
                  color: item.liked ? const Color(0xFFFF5A6E) : _cream,
                  count: formatNumber(item.likes),
                  semantic: 'Нравится',
                ),
                const SizedBox(height: 12),
                _railBtn(
                  Icons.chat_bubble_outline_rounded,
                  onTap: onComments,
                  count: formatNumber(item.repliesCount),
                  semantic: 'Комментарии',
                ),
                const SizedBox(height: 12),
                _railBtn(
                  Icons.send_rounded,
                  onTap: onShare,
                  semantic: 'Поделиться',
                  label: 'Поделиться',
                ),
                const SizedBox(height: 12),
                _railBtn(
                  Icons.flag_outlined,
                  onTap: onReport,
                  semantic: 'Пожаловаться',
                  label: 'Жалоба',
                ),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 76,
            bottom: bottomPad + 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    InkWell(
                      onTap: onAuthor,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 38,
                        height: 38,
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [_gold, Color(0xFFF0806A)],
                          ),
                        ),
                        child: Container(
                          decoration: const BoxDecoration(
                            color: _ink900,
                            shape: BoxShape.circle,
                          ),
                          clipBehavior: Clip.antiAlias,
                          alignment: Alignment.center,
                          child: avatarUrl != null && avatarUrl.isNotEmpty
                              ? OkiImage(
                                  url: avatarUrl,
                                  fallbackColor: _ink900,
                                  icon: Icons.person_rounded,
                                  iconSize: 16,
                                )
                              : Text(
                                  item.ownerName.isEmpty
                                      ? '?'
                                      : item.ownerName[0].toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: _gold,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: InkWell(
                        onTap: onAuthor,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                item.ownerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: _cream,
                                ),
                              ),
                            ),
                            if (item.isCompany || item.isVerified) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified_rounded,
                                size: 14,
                                color: _gold,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (canFollow) ...[
                      const SizedBox(width: 10),
                      InkWell(
                        onTap: onFollow,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: item.subscribed ? Colors.transparent : _gold,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: _gold),
                          ),
                          child: Text(
                            item.subscribed ? 'Вы подписаны' : 'Подписаться',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: item.subscribed ? _gold : _ink,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (item.caption.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    item.caption,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: Color(0xE6FFF8E7),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.visibility_outlined,
                      size: 12,
                      color: _cream50,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      formatNumber(item.views),
                      style: const TextStyle(fontSize: 11, color: _cream50),
                    ),
                    if (item.productTitle.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      const Icon(
                        Icons.shopping_bag_outlined,
                        size: 12,
                        color: _cream50,
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        'товар в видео',
                        style: TextStyle(fontSize: 11, color: _cream50),
                      ),
                    ],
                  ],
                ),
                if (item.productTitle.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    constraints: const BoxConstraints(maxWidth: 300),
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: onProduct,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: item.productImage != null
                                        ? OkiImage(
                                            url: item.productImage,
                                            fallbackColor: Colors.white10,
                                            icon: Icons.image_outlined,
                                            iconSize: 18,
                                          )
                                        : Container(
                                            color: Colors.white10,
                                            child: const Icon(
                                              Icons.image_outlined,
                                              size: 18,
                                              color: _cream50,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.productTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: _cream,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item.isOutOfStock
                                                  ? 'Нет в наличии'
                                                  : 'Цена в магазине',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: item.isOutOfStock
                                                    ? const Color(0xFFFFB4AB)
                                                    : _cream70,
                                              ),
                                            ),
                                          ),
                                          if (!item.isOutOfStock)
                                            Text(
                                              item.productPrice,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w800,
                                                color: _gold,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.shopping_bag_outlined,
                                  size: 17,
                                  color: _cream50,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (!item.isOutOfStock && !isOwn)
                          InkWell(
                            onTap: onMessage,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: _gold.withValues(alpha: 0.15),
                                border: const Border(
                                  top: BorderSide(color: Colors.white12),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 14,
                                    color: _gold,
                                  ),
                                  SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      'Написать продавцу',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: _gold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Медиа слайда: активный видео-шопс играет встроенно, остальные
  /// показывают постер, чтобы не держать лишние контроллеры.
  Widget _media() {
    if (item.mediaType == 'video' && isActive) {
      return ShopVideoPlayer(
        key: ValueKey('shop-video-${item.id}'),
        url: _resolveVideoUrl(item.videoUrl),
        posterUrl: item.coverImage ?? item.mediaUrl,
      );
    }
    final preview = item.mediaUrl;
    if (preview != null && preview.isNotEmpty) {
      return OkiImage(
        url: preview,
        fallbackColor: _ink900,
        icon: Icons.storefront_rounded,
        iconSize: 56,
      );
    }
    return _placeholder();
  }

  String _resolveVideoUrl(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return '';
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(value)) {
      return value;
    }
    return AppConfig.absolute(value);
  }

  Widget _placeholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2333), Color(0xFF0B1019)],
        ),
      ),
      child: const Center(
        child: Icon(Icons.storefront_rounded, size: 72, color: Colors.white12),
      ),
    );
  }

  /// Аватар автора в рейле (как в PWA) с кнопкой «+» для подписки.
  Widget _ownerRailBadge(ShopFeedItem item, {VoidCallback? onAuthor, VoidCallback? onFollow}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        InkWell(
          onTap: onAuthor,
          customBorder: const CircleBorder(),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.5),
              color: _ink900,
            ),
            clipBehavior: Clip.antiAlias,
            child: OkiImage(
              url: item.ownerAvatar,
              fallbackColor: _ink900,
              icon: Icons.storefront_rounded,
              iconSize: 18,
            ),
          ),
        ),
        if (onFollow != null)
          Positioned(
            right: -5,
            bottom: -5,
            child: InkWell(
              onTap: onFollow,
              customBorder: const CircleBorder(),
              child: Container(
                width: 21,
                height: 21,
                decoration: BoxDecoration(
                  color: item.subscribed ? _cream70 : _gold,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  item.subscribed ? Icons.check_rounded : Icons.add_rounded,
                  size: 15,
                  color: _ink,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _railBtn(
    IconData icon, {
    VoidCallback? onTap,
    Color color = _cream,
    String? count,
    String? semantic,
    String? label,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.white.withValues(alpha: 0.12),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                icon,
                size: 23,
                color: color,
                semanticLabel: semantic,
              ),
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(height: 4),
          Text(
            count,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _cream70,
            ),
          ),
        ] else if (label != null) ...[
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: _cream70,
            ),
          ),
        ],
      ],
    );
  }
}
