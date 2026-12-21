import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_config.dart';
import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';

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
  });

  final String id;
  final String? mediaUrl;
  final String caption;
  final String ownerName;
  final String ownerId;
  final String? ownerAvatar;
  final bool isCompany;
  final bool isVerified;
  final String productTitle;
  final String productPrice;
  final String? productImage;
  final double price;
  final String listingId;
  final String category;
  int likes;
  int repliesCount;
}

/// Полноэкранная лента шопсов (`ShopsPage.tsx` + `ShopsViewer.tsx`).
class ShopsPage extends StatefulWidget {
  const ShopsPage({super.key, this.startStoryId});

  final String? startStoryId;

  @override
  State<ShopsPage> createState() => _ShopsPageState();
}

class _ShopsPageState extends State<ShopsPage> {
  String _tab = 'foryou';
  String _cityFilter = '';
  String _categoryFilter = '';
  List<ShopFeedItem>? _apiFeed;
  bool _loadingFeed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadApiFeed());
  }

  /// Лента шопсов из API (`GET /stories/shops/feed`).
  Future<void> _loadApiFeed() async {
    if (_loadingFeed || !mounted) return;
    final state = context.read<AppState>();
    setState(() => _loadingFeed = true);
    try {
      String? categoryId;
      if (_categoryFilter.isNotEmpty) {
        for (final cat in state.categories) {
          if (cat.name == _categoryFilter) {
            categoryId = cat.id;
            break;
          }
        }
      }
      final rows = await state.api.fetchShopsFeed(
        tab: _tab,
        city: _cityFilter.isEmpty ? null : _cityFilter,
        categoryId: categoryId,
      );
      if (!mounted) return;
      final mapped = rows.map(_fromApiFeed).where((e) => e.mediaUrl != null || e.caption.isNotEmpty).toList();
      setState(() {
        _apiFeed = mapped.isEmpty ? null : mapped;
        _loadingFeed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingFeed = false);
    }
  }

  ShopFeedItem _fromApiFeed(Map<String, dynamic> j) {
    final owner = j['owner'] is Map ? Map<String, dynamic>.from(j['owner'] as Map) : const <String, dynamic>{};
    final product = j['product'] is Map ? Map<String, dynamic>.from(j['product'] as Map) : null;
    final likes = j['likes'] is Map ? Map<String, dynamic>.from(j['likes'] as Map) : const <String, dynamic>{};
    final isVideo = '${j['media_type'] ?? ''}' == 'video';
    final price = product == null ? 0.0 : asDouble(product['price']);
    return ShopFeedItem(
      id: '${j['id'] ?? ''}',
      mediaUrl: isVideo ? (nonEmpty(j['cover_image']) ?? nonEmpty(j['media_url'])) : nonEmpty(j['media_url']),
      caption: '${j['caption'] ?? ''}',
      ownerName: '${owner['name'] ?? 'OkiOk'}',
      ownerId: '${owner['id'] ?? ''}',
      ownerAvatar: nonEmpty(owner['avatar']),
      isCompany: '${j['kind'] ?? ''}' == 'company',
      isVerified: asBool(owner['is_verified']),
      productTitle: product == null ? '' : '${product['title'] ?? ''}',
      productPrice: product == null ? '' : formatPrice(price),
      productImage: product == null ? null : nonEmpty(product['image']),
      price: price,
      listingId: product == null ? '' : '${product['id'] ?? ''}',
      category: '',
      likes: asInt(likes['count']),
      repliesCount: asInt(j['replies_count']),
    );
  }

  void _reloadFeed() {
    setState(() => _apiFeed = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadApiFeed());
  }

  Future<void> _openFilters(AppState state, List<ShopFeedItem> all) async {
    final cities = <String>{for (final l in state.listings) if (l.city.isNotEmpty) l.city}.toList();
    final cats = <String>{for (final l in state.listings) if ((l.categoryName ?? '').isNotEmpty) l.categoryName!}.toList();
    String city = _cityFilter;
    String cat = _categoryFilter;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _ink900,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setSheet) {
          Widget chip(String label, bool active, VoidCallback onTap) {
            return InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: active ? _gold : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: active ? _gold : Colors.white24),
                ),
                child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: active ? _ink : _cream70)),
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(17, 8, 17, 17 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded, size: 17, color: _cream),
                      const SizedBox(width: 7),
                      const Expanded(child: Text('Фильтры', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _cream))),
                      TextButton(
                        onPressed: () => setSheet(() {
                          city = '';
                          cat = '';
                        }),
                        child: const Text('Сбросить', style: TextStyle(fontSize: 12.5, color: _cream70)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    const Icon(Icons.location_on_outlined, size: 14, color: _cream70),
                    const SizedBox(width: 5),
                    Text('Город', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _cream70)),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      chip('Все города', city.isEmpty, () => setSheet(() => city = '')),
                      for (final ct in cities) chip(ct, city == ct, () => setSheet(() => city = city == ct ? '' : ct)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    const Icon(Icons.sell_outlined, size: 14, color: _cream70),
                    const SizedBox(width: 5),
                    Text('Категория товара', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _cream70)),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      chip('Все категории', cat.isEmpty, () => setSheet(() => cat = '')),
                      for (final c in cats) chip(c, cat == c, () => setSheet(() => cat = cat == c ? '' : c)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: _ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                      child: const Text('Применить', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
    if (applied == true && mounted) {
      setState(() {
        _cityFilter = city;
        _categoryFilter = cat;
      });
      _reloadFeed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = _apiFeed ?? const <ShopFeedItem>[];
    return _ShopsViewer(
      items: items,
      tab: _tab,
      cityFilter: _cityFilter,
      categoryFilter: _categoryFilter,
      emptyFollowing: _tab == 'following' && _cityFilter.isEmpty && _categoryFilter.isEmpty && items.isEmpty,
      onTab: (v) {
        setState(() => _tab = v);
        _reloadFeed();
      },
      onFilters: () => _openFilters(state, items),
      onClearFilters: () => setState(() {
        _cityFilter = '';
        _categoryFilter = '';
      }),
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
    required this.emptyFollowing,
    required this.onTab,
    required this.onFilters,
    required this.onClearFilters,
    this.startId,
  });

  final List<ShopFeedItem> items;
  final String tab;
  final String cityFilter;
  final String categoryFilter;
  final bool emptyFollowing;
  final ValueChanged<String> onTab;
  final VoidCallback onFilters;
  final VoidCallback onClearFilters;
  final String? startId;

  @override
  State<_ShopsViewer> createState() => _ShopsViewerState();
}

class _ShopsViewerState extends State<_ShopsViewer> {
  late PageController _controller;
  int _active = 0;
  bool _muted = true;
  final Set<String> _liked = {};
  final Set<String> _followed = {};

  @override
  void initState() {
    super.initState();
    var initial = 0;
    final start = widget.startId;
    if (start != null) {
      final idx = widget.items.indexWhere((e) => e.id == start || e.listingId == start || e.id == 'shop-$start');
      if (idx >= 0) initial = idx;
    }
    _active = initial;
    _controller = PageController(initialPage: initial);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void didUpdateWidget(covariant _ShopsViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length && _active >= widget.items.length && widget.items.isNotEmpty) {
      _active = widget.items.length - 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleFollow(ShopFeedItem item) async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      await Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
      return;
    }
    Company? company;
    for (final c in state.companies) {
      if (c.id == item.ownerId || c.slug == item.ownerId) {
        company = c;
        break;
      }
    }
    if (company == null) {
      showOkiToast(context, 'Магазин не найден в каталоге', error: true);
      return;
    }
    try {
      final count = await state.toggleCompanySubscription(company);
      if (!mounted) return;
      setState(() => _followed.contains(item.id) ? _followed.remove(item.id) : _followed.add(item.id));
      showOkiToast(
        context,
        _followed.contains(item.id) ? 'Вы подписались на ${item.ownerName} · $count подписчиков' : 'Вы отписались от ${item.ownerName}',
      );
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _toggleLike(ShopFeedItem item) async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      await Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
      return;
    }
    if (item.id.isEmpty) return;
    try {
      final r = await state.api.toggleStoryLike(item.isCompany ? 'company' : 'user', item.id);
      if (!mounted) return;
      final liked = r['liked'] == true;
      setState(() {
        if (liked) {
          if (!_liked.contains(item.id)) {
            _liked.add(item.id);
            item.likes += 1;
          }
        } else if (_liked.remove(item.id)) {
          item.likes = item.likes > 0 ? item.likes - 1 : 0;
        }
      });
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _messageSeller(ShopFeedItem item) async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      await Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
      return;
    }
    Listing? listing;
    for (final l in state.listings) {
      if (l.id == item.listingId) {
        listing = l;
        break;
      }
    }
    if (listing == null) {
      showOkiToast(context, 'У магазина пока нет активных товаров', error: true);
      return;
    }
    try {
      final id = await state.startConversation(listing);
      if (!mounted) return;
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => _CommentsSheet(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final topPad = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: _ink,
      body: Stack(
        children: [
          if (items.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.emptyFollowing ? Icons.people_outline_rounded : Icons.play_circle_outline_rounded, size: 56, color: _cream50),
                    const SizedBox(height: 14),
                    Text(
                      widget.emptyFollowing ? 'Пока нет шопсов от подписок' : 'Шопсов пока нет',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _cream),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.emptyFollowing
                          ? 'Подпишитесь на магазины в каталоге — их товары и истории появятся в этой ленте.'
                          : 'Загляните позже или выберите другую категорию.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13.5, height: 1.5, color: _cream50),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        if (widget.emptyFollowing)
                          OutlinedButton(
                            onPressed: () => Navigator.of(context).pushNamed('/stores'),
                            style: OutlinedButton.styleFrom(foregroundColor: _cream, side: const BorderSide(color: Colors.white24)),
                            child: const Text('В каталог магазинов'),
                          ),
                        if (widget.cityFilter.isNotEmpty || widget.categoryFilter.isNotEmpty || widget.tab != 'foryou')
                          FilledButton(
                            onPressed: () {
                              widget.onClearFilters();
                              widget.onTab('foryou');
                            },
                            style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: _ink),
                            child: const Text('Показать все шопсы'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            PageView.builder(
              controller: _controller,
              scrollDirection: Axis.vertical,
              itemCount: items.length,
              onPageChanged: (i) => setState(() => _active = i),
              itemBuilder: (context, i) {
                final item = items[i];
                return _ShopSlide(
                  item: item,
                  liked: _liked.contains(item.id),
                  followed: _followed.contains(item.id),
                  onLike: () => _toggleLike(item),
                  onFollow: () => _toggleFollow(item),
                  onComments: () => _openComments(item),
                  onShare: () => _share(item),
                  onMute: () => setState(() => _muted = !_muted),
                  muted: _muted,
                  onMessage: () => _messageSeller(item),
                  onProduct: () {
                    if (item.listingId.isEmpty) return;
                    Navigator.of(context).pushNamed('/product/${item.listingId}');
                  },
                );
              },
            ),
          // Верхняя панель
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(top: topPad + 6, left: 12, right: 12, bottom: 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC000000), Colors.transparent]),
              ),
              child: Row(
                children: [
                  _circleBtn(Icons.close_rounded, () => Navigator.of(context).maybePop()),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _tabBtn('Для вас', widget.tab == 'foryou', () => widget.onTab('foryou')),
                        const SizedBox(width: 20),
                        _tabBtn('Подписки', widget.tab == 'following', () => widget.onTab('following')),
                      ],
                    ),
                  ),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _circleBtn(Icons.tune_rounded, widget.onFilters),
                      if (widget.cityFilter.isNotEmpty || widget.categoryFilter.isNotEmpty)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(width: 9, height: 9, decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle)),
                        ),
                    ],
                  ),
                ],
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
        child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 21, color: _cream)),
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
            Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: active ? _cream : _cream50)),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: active ? 24 : 0,
              height: 2.5,
              decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(2)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopSlide extends StatelessWidget {
  const _ShopSlide({
    required this.item,
    required this.liked,
    required this.followed,
    required this.onLike,
    required this.onFollow,
    required this.onComments,
    required this.onShare,
    required this.onMute,
    required this.muted,
    required this.onMessage,
    required this.onProduct,
  });

  final ShopFeedItem item;
  final bool liked;
  final bool followed;
  final VoidCallback onLike;
  final VoidCallback onFollow;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onMute;
  final bool muted;
  final VoidCallback onMessage;
  final VoidCallback onProduct;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final avatarUrl = item.ownerAvatar;
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            color: _ink900,
            child: item.mediaUrl != null
                ? Image.network(
                    item.mediaUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _placeholder(),
                  )
                : _placeholder(),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Colors.transparent], stops: [0, 0.22]),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xE6000000), Color(0x66000000), Colors.transparent],
                stops: [0, 0.3, 0.6],
              ),
            ),
          ),
          // Центральная иконка Play (как в исходнике)
          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: Color(0x80000000), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, size: 32, color: _cream),
            ),
          ),
          // Правый рейл действий
          Positioned(
            right: 12,
            bottom: bottomPad + 185,
            child: Column(
              children: [
                _railBtn(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, onTap: onLike, color: liked ? const Color(0xFFFF5A6E) : _cream, count: formatNumber(item.likes)),
                const SizedBox(height: 14),
                _railBtn(Icons.chat_bubble_outline_rounded, onTap: onComments, count: formatNumber(item.repliesCount)),
                const SizedBox(height: 14),
                _railBtn(Icons.send_rounded, onTap: onShare),
                const SizedBox(height: 14),
                _railBtn(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, onTap: onMute),
              ],
            ),
          ),
          // Автор, подпись, карточка товара
          Positioned(
            left: 16,
            right: 70,
            bottom: bottomPad + 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [_gold, Color(0xFFF0806A)]),
                      ),
                      child: Container(
                        decoration: const BoxDecoration(color: _ink900, shape: BoxShape.circle),
                        clipBehavior: Clip.antiAlias,
                        alignment: Alignment.center,
                        child: avatarUrl != null && avatarUrl.isNotEmpty
                            ? OkiImage(url: avatarUrl, fallbackColor: _ink900, icon: Icons.person_rounded, iconSize: 16)
                            : Text(item.ownerName.isEmpty ? '?' : item.ownerName[0].toUpperCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _gold)),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(item.ownerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _cream)),
                          ),
                          if (item.isVerified) ...[const SizedBox(width: 4), const Icon(Icons.verified_rounded, size: 14, color: _gold)],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: onFollow,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: followed ? Colors.transparent : _gold,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: _gold),
                        ),
                        child: Text(
                          followed ? 'Вы подписаны' : 'Подписаться',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: followed ? _gold : _ink),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(item.caption, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xE6FFF8E7))),
                const SizedBox(height: 10),
                // Карточка товара
                Container(
                  constraints: const BoxConstraints(maxWidth: 280),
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
                                      ? Image.network(item.productImage!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: Colors.white10, child: const Icon(Icons.image_outlined, size: 18, color: _cream50)))
                                      : Container(color: Colors.white10, child: const Icon(Icons.image_outlined, size: 18, color: _cream50)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.productTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _cream)),
                                    const SizedBox(height: 5),
                                    Row(
                                      children: [
                                        Expanded(child: Text('Цена в магазине', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _cream70))),
                                        Text(item.productPrice, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _gold)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.shopping_bag_outlined, size: 17, color: _cream50, semanticLabel: 'Товар'),
                            ],
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: onMessage,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: _gold.withValues(alpha: 0.15),
                            border: const Border(top: BorderSide(color: Colors.white12)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.chat_bubble_outline_rounded, size: 14, color: _gold),
                              const SizedBox(width: 5),
                              Text('Написать продавцу', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gold)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1B2333), Color(0xFF0B1019)]),
      ),
      child: const Center(child: Icon(Icons.storefront_rounded, size: 72, color: Colors.white12)),
    );
  }

  Widget _railBtn(IconData icon, {VoidCallback? onTap, Color color = _cream, String? count}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.white.withValues(alpha: 0.12),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 23, color: color)),
          ),
        ),
        if (count != null) ...[
          const SizedBox(height: 4),
          Text(count, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _cream70)),
        ],
      ],
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({required this.item});

  final ShopFeedItem item;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final TextEditingController _ctrl = TextEditingController();
  bool _sending = false;
  bool _loading = true;
  List<Map<String, dynamic>> _replies = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _type => widget.item.isCompany ? 'company' : 'user';

  Future<void> _load() async {
    if (widget.item.id.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    try {
      final rows = await context.read<AppState>().api.fetchStoryReplies(_type, widget.item.id);
      if (!mounted) return;
      setState(() {
        _replies = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _send(AppState state) async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    if (!state.isLoggedIn) {
      Navigator.of(context).pop();
      Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
      return;
    }
    setState(() => _sending = true);
    try {
      final r = await state.api.sendStoryReply(_type, widget.item.id, text);
      if (!mounted) return;
      final raw = r['reply'];
      final reply = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{'user_name': state.user?.name ?? 'Пользователь', 'message': text};
      _ctrl.clear();
      setState(() {
        _replies = [..._replies, reply];
        _sending = false;
      });
      widget.item.repliesCount += 1;
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  String _replyName(Map<String, dynamic> r) =>
      nonEmpty(r['user_name']) ?? nonEmpty(r['author_name']) ?? nonEmpty(r['name']) ?? 'Пользователь';

  String _replyMessage(Map<String, dynamic> r) =>
      nonEmpty(r['message']) ?? nonEmpty(r['body']) ?? nonEmpty(r['text']) ?? '';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 14 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Ответы (${widget.item.repliesCount})', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _cream)),
              ),
              InkWell(
                onTap: () => Navigator.of(context).pop(),
                borderRadius: BorderRadius.circular(16),
                child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 20, color: _cream70)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: _cream70))),
                  )
                : _replies.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: Text('Ответов пока нет', style: TextStyle(fontSize: 13.5, color: _cream50))),
                      )
                    : ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: [
                          for (final r in _replies) _replyRow(_replyName(r), _replyMessage(r)),
                        ],
                      ),
          ),
          const SizedBox(height: 12),
          if (!state.isLoggedIn)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 15, color: _cream50),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(fontSize: 12, color: _cream50),
                        children: [
                          const TextSpan(text: 'Войдите, чтобы отвечать. '),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: GestureDetector(
                              onTap: () {
                                Navigator.of(context).pop();
                                Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
                              },
                              child: const Text('Войти', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gold)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white12)),
                  alignment: Alignment.center,
                  child: TextField(
                    controller: _ctrl,
                    style: const TextStyle(fontSize: 13.5, color: _cream),
                    decoration: const InputDecoration(
                      hintText: 'Ваш ответ…',
                      hintStyle: TextStyle(fontSize: 13.5, color: _cream50),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                    ),
                    onSubmitted: (_) => _send(state),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: _gold,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _sending ? null : () => _send(state),
                  child: const SizedBox(width: 42, height: 42, child: Icon(Icons.send_rounded, size: 18, color: _ink)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text('Оплата и доставка обсуждаются напрямую с продавцом · OkiOk', style: TextStyle(fontSize: 10.5, color: _cream50)),
        ],
      ),
    );
  }

  Widget _replyRow(String name, String message) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFF1B2333), shape: BoxShape.circle),
            child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _gold)),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gold)),
                const SizedBox(height: 2),
                Text(message, style: const TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xD9FFF8E7))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
