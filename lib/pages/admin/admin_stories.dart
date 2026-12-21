import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

/// Шопсы (истории пользователей): все шопсы, включая неактивные и
/// просроченные, с модерацией привязанного объявления и удалением.
class AdminStoriesPage extends StatefulWidget {
  const AdminStoriesPage({super.key});

  @override
  State<AdminStoriesPage> createState() => _AdminStoriesPageState();
}

class _AdminStoriesPageState extends State<AdminStoriesPage> {
  static const int _pageSize = 20;

  final _searchCtrl = TextEditingController();
  final List<Map<String, dynamic>> _items = [];
  String _filter = 'all';
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _nextOffset = 0;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    try {
      final q = _searchCtrl.text.trim();
      final res = await context.read<AppState>().api.fetchAdminStories(
            search: q.isEmpty ? null : q,
            limit: _pageSize,
            offset: reset ? 0 : _nextOffset,
          );
      if (!mounted) return;
      final rows = ApiClient.asList(res['stories']);
      setState(() {
        if (reset) _items.clear();
        _items.addAll(rows);
        _hasMore = res['has_more'] == true;
        _nextOffset = asInt(res['next_offset'], _items.length);
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = errorMessage(e);
      });
    }
  }

  bool _isExpired(Map<String, dynamic> s) {
    final raw = nonEmpty(s['expires_at']);
    if (raw == null) return false;
    final dt = DateTime.tryParse(raw);
    return dt != null && dt.isBefore(DateTime.now());
  }

  bool _isLive(Map<String, dynamic> s) => asBool(s['is_active']) && !_isExpired(s);

  List<Map<String, dynamic>> get _visible {
    switch (_filter) {
      case 'live':
        return _items.where(_isLive).toList();
      case 'expired':
        return _items.where((s) => !_isLive(s)).toList();
      case 'with-listing':
        return _items.where((s) => nonEmpty(s['listing_id']) != null).toList();
      default:
        return _items;
    }
  }

  String _titleOf(Map<String, dynamic> s) =>
      nonEmpty(s['caption']) ?? nonEmpty(s['listing_title']) ?? 'Шопс';

  Future<void> _approveListing(Map<String, dynamic> s) async {
    final listingId = '${s['listing_id'] ?? ''}';
    if (listingId.isEmpty) return;
    final api = context.read<AppState>().api;
    final ok = await adminConfirm(
      context,
      title: 'Одобрить объявление?',
      message: '«${s['listing_title'] ?? _titleOf(s)}» будет опубликовано и появится в поиске.',
      confirmLabel: 'Одобрить',
    );
    if (!ok) return;
    try {
      await api.updateAdminListing(listingId, status: 'active');
      if (!mounted) return;
      showOkiToast(context, 'Объявление одобрено');
      _load(reset: true);
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _rejectListing(Map<String, dynamic> s) async {
    final listingId = '${s['listing_id'] ?? ''}';
    if (listingId.isEmpty) return;
    final api = context.read<AppState>().api;
    final reason = await adminAskText(
      context,
      title: 'Отклонить объявление',
      message: 'Владелец увидит причину. Шопс останется, но объявление не опубликуется.',
      hint: 'Например: нечитаемое фото, неверная цена',
      confirmLabel: 'Отклонить',
      required: true,
      destructive: true,
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await api.updateAdminListing(listingId, status: 'rejected', reason: reason.trim());
      if (!mounted) return;
      showOkiToast(context, 'Объявление отклонено');
      _load(reset: true);
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _deleteStory(Map<String, dynamic> s) async {
    final id = '${s['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    final ok = await adminConfirm(
      context,
      title: 'Удалить шопс?',
      message: 'Шопс «${_titleOf(s)}» и связанный товар магазина будут удалены безвозвратно.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok) return;
    try {
      await api.deleteAdminStory(id);
      if (!mounted) return;
      setState(() => _items.removeWhere((x) => '${x['id']}' == id));
      showOkiToast(context, 'Шопс удалён');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  void _openDetails(Map<String, dynamic> s) {
    final c = context.oki;
    final media = nonEmpty(s['media_url']) ?? nonEmpty(s['cover_image']);
    final listingId = nonEmpty(s['listing_id']);
    final listingStatus = nonEmpty(s['listing_status']);
    final live = _isLive(s);
    showAdminSheet(
      context,
      title: _titleOf(s),
      subtitle: nonEmpty(s['user_name']) ?? '',
      children: [
        if (media != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(height: 220, width: double.infinity, child: OkiImage(url: media, icon: Icons.image_outlined)),
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            OkiPill(
              label: live ? 'Активен' : (_isExpired(s) ? 'Истёк' : 'Скрыт'),
              background: live ? c.successBg : c.errorBg,
              foreground: live ? c.success : c.error,
            ),
            if (listingStatus != null) AdminStatusPill(status: listingStatus),
            if (nonEmpty(s['listing_price']) != null)
              OkiPill(label: adminMoney(s['listing_price'], s['listing_currency']), background: c.primaryContainer, foreground: c.onContainer),
          ],
        ),
        const SizedBox(height: 14),
        if (nonEmpty(s['caption']) != null) AdminDetailRow(label: 'Подпись', value: '${s['caption']}'),
        AdminDetailRow(label: 'Владелец', value: nonEmpty(s['user_name']) ?? '—'),
        if (nonEmpty(s['listing_title']) != null) AdminDetailRow(label: 'Объявление', value: '${s['listing_title']}'),
        if (nonEmpty(s['listing_slug']) != null) AdminDetailRow(label: 'Ссылка', value: '/product/${s['listing_slug']}', selectable: true),
        if (nonEmpty(s['listing_city']) != null) AdminDetailRow(label: 'Город', value: '${s['listing_city']}'),
        if (listingId != null) AdminDetailRow(label: 'ID объявления', value: listingId, selectable: true),
        AdminDetailRow(label: 'Создан', value: adminDate(s['created_at'])),
        AdminDetailRow(label: 'Истекает', value: adminDate(s['expires_at'])),
        AdminDetailRow(label: 'ID шопса', value: '${s['id'] ?? ''}', selectable: true),
        if (listingId != null) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              if (!['active', 'boosted'].contains(listingStatus))
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      _approveListing(s);
                    },
                    icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                    label: const Text('Одобрить'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  ),
                ),
              if (!['active', 'boosted'].contains(listingStatus)) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _rejectListing(s);
                  },
                  icon: const Icon(Icons.close_rounded, size: 17),
                  label: const Text('Отклонить'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            _deleteStory(s);
          },
          icon: Icon(Icons.delete_outline_rounded, size: 17, color: c.error),
          label: Text('Удалить шопс', style: TextStyle(color: c.error)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            side: BorderSide(color: c.error.withValues(alpha: 0.5)),
          ),
        ),
        const SizedBox(height: 8),
        AdminWebLinkButton(section: 'stories'),
      ],
    );
  }

  Widget _body() {
    final c = context.oki;
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 100)],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 10),
        children: [AdminErrorView(message: _error!, onRetry: () => _load(reset: true))],
      );
    }
    final visible = _visible;
    if (visible.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          OkiEmptyState(
            icon: Icons.auto_awesome_motion_outlined,
            title: 'Шопсов нет',
            message: 'В этом фильтре пока пусто.',
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 28),
      itemCount: visible.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (_, i) {
        if (i >= visible.length) {
          return AdminLoadMoreButton(loading: _loadingMore, onPressed: () => _load());
        }
        final s = visible[i];
        final title = _titleOf(s);
        final live = _isLive(s);
        final listingStatus = nonEmpty(s['listing_status']);
        final image = nonEmpty(s['cover_image']) ?? nonEmpty(s['media_url']);
        return AdminTile(
          title: title,
          subtitle: [
            if (nonEmpty(s['user_name']) != null) '${s['user_name']}',
            if (nonEmpty(s['listing_title']) != null) '${s['listing_title']}',
          ].join(' · '),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: SizedBox(
              width: 42,
              height: 42,
              child: image != null ? OkiImage(url: image, icon: Icons.image_outlined) : AdminAvatar(text: title),
            ),
          ),
          badges: [
            OkiPill(
              label: live ? 'Активен' : (_isExpired(s) ? 'Истёк' : 'Скрыт'),
              background: live ? c.successBg : c.errorBg,
              foreground: live ? c.success : c.error,
            ),
            if (listingStatus != null) AdminStatusPill(status: listingStatus),
            if (nonEmpty(s['listing_price']) != null)
              OkiPill(label: adminMoney(s['listing_price'], s['listing_currency']), background: c.container, foreground: c.text),
          ],
          footer: Text(
            'Истекает: ${adminDate(s['expires_at'])}',
            style: TextStyle(fontSize: 11.5, color: c.muted),
          ),
          onTap: () => _openDetails(s),
          trailing: IconButton(
            onPressed: () => _openDetails(s),
            tooltip: 'Действия',
            icon: Icon(Icons.more_vert_rounded, size: 20, color: c.muted),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiSubPage(
      title: 'Шопсы',
      subtitle: _items.isNotEmpty ? 'Загружено: ${_items.length}' : 'Истории пользователей',
      actions: [
        IconButton(
          onPressed: () => _load(reset: true),
          tooltip: 'Обновить',
          icon: Icon(Icons.refresh_rounded, size: 21, color: c.muted),
        ),
      ],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 8),
            child: AdminSearchBar(
              controller: _searchCtrl,
              hint: 'Пользователь, товар, подпись…',
              onChanged: _onSearchChanged,
              onSubmitted: (_) {
                _debounce?.cancel();
                _load(reset: true);
              },
            ),
          ),
          AdminFilterRow(
            selected: _filter,
            onSelect: (v) => setState(() => _filter = v),
            options: const [
              ('all', 'Все'),
              ('live', 'Активные'),
              ('expired', 'Истёкшие'),
              ('with-listing', 'С объявлением'),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: RefreshIndicator(
              color: c.primary,
              onRefresh: () => _load(reset: true),
              child: _body(),
            ),
          ),
        ],
      ),
    );
  }
}
