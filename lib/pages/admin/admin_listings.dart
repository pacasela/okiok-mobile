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

/// Модерация объявлений (включая товары магазинов).
class AdminListingsPage extends StatefulWidget {
  const AdminListingsPage({super.key});

  @override
  State<AdminListingsPage> createState() => _AdminListingsPageState();
}

class _AdminListingsPageState extends State<AdminListingsPage> {
  final _searchCtrl = TextEditingController();
  final List<Map<String, dynamic>> _items = [];
  String _status = 'all';
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _total = 0;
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
    final api = context.read<AppState>().api;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      if (_loadingMore || _items.length >= _total) return;
      setState(() => _loadingMore = true);
    }
    try {
      final q = _searchCtrl.text.trim();
      final res = await api.fetchAdminListings(
        status: _status == 'all' ? null : _status,
        q: q.isEmpty ? null : q,
        limit: 30,
        offset: reset ? 0 : _items.length,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(ApiClient.asList(res['listings']));
        _total = asInt(res['total'], _items.length);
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

  Future<void> _applyStatus(Map<String, dynamic> l, String status) async {
    final id = '${l['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    String? reason;
    if (status == 'rejected') {
      reason = await adminAskText(
        context,
        title: 'Отклонить объявление',
        message: '«${l['title'] ?? ''}». Продавец увидит причину.',
        hint: 'Причина отклонения',
        confirmLabel: 'Отклонить',
        required: true,
        destructive: true,
      );
      if (reason == null || reason.trim().isEmpty) return;
    }
    if (!mounted) return;
    if (status == 'blocked') {
      final ok = await adminConfirm(
        context,
        title: 'Заблокировать объявление?',
        message: '«${l['title'] ?? ''}» будет скрыто из каталога, продавец получит уведомление.',
        confirmLabel: 'Заблокировать',
        destructive: true,
      );
      if (!ok) return;
    }
    try {
      final updated = await api.updateAdminListing(id, status: status, reason: reason);
      if (!mounted) return;
      setState(() {
        final idx = _items.indexWhere((x) => '${x['id']}' == id);
        if (idx >= 0) {
          _items[idx] = {..._items[idx], ...updated, 'status': status};
          if (_status != 'all' && _status != status && !(_status == 'moderation' && (status == 'pending' || status == 'draft'))) {
            _items.removeAt(idx);
            if (_total > 0) _total--;
          }
        }
      });
      showOkiToast(context, 'Статус: ${adminStatusLabel(status)}');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _toggleFeature(Map<String, dynamic> l) async {
    final id = '${l['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final res = await context.read<AppState>().api.featureAdminListing(id);
      if (!mounted) return;
      setState(() {
        final idx = _items.indexWhere((x) => '${x['id']}' == id);
        if (idx >= 0) _items[idx] = {..._items[idx], ...res};
      });
      showOkiToast(context, asBool(res['is_featured']) ? 'Объявление рекомендовано' : 'Рекомендация снята');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> l) async {
    final id = '${l['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    final ok = await adminConfirm(
      context,
      title: 'Удалить объявление?',
      message: '«${l['title'] ?? ''}» будет удалено без возможности восстановления.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok) return;
    try {
      await api.deleteAdminListing(id);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((x) => '${x['id']}' == id);
        if (_total > 0) _total--;
      });
      showOkiToast(context, 'Объявление удалено');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _openActions(Map<String, dynamic> l) async {
    final status = '${l['status'] ?? ''}';
    final actions = <({String value, String label, IconData icon, bool destructive})>[
      if (!['active', 'boosted'].contains(status)) (value: 'active', label: 'Одобрить и опубликовать', icon: Icons.check_circle_outline_rounded, destructive: false),
      if (!['pending', 'draft'].contains(status)) (value: 'pending', label: 'Вернуть на модерацию', icon: Icons.hourglass_empty_rounded, destructive: false),
      if (status != 'boosted') (value: 'boosted', label: 'Отметить как поднятое', icon: Icons.trending_up_rounded, destructive: false),
      if (status != 'rejected') (value: 'rejected', label: 'Отклонить с причиной', icon: Icons.close_rounded, destructive: true),
      if (status != 'blocked') (value: 'blocked', label: 'Заблокировать', icon: Icons.block_rounded, destructive: true),
      (value: 'feature', label: asBool(l['is_featured']) ? 'Снять рекомендацию' : 'Рекомендовать', icon: Icons.star_outline_rounded, destructive: false),
      (value: 'delete', label: 'Удалить объявление', icon: Icons.delete_outline_rounded, destructive: true),
    ];
    // Убираем дубли значения pending (оставляем один пункт).
    final seen = <String>{};
    final unique = actions.where((a) => seen.add('${a.value}:${a.label}')).toList();
    final picked = await adminActionSheet(
      context,
      title: '${l['title'] ?? 'Объявление'}',
      subtitle: '${adminStatusLabel(status)} · ${adminMoney(l['price'], l['currency'])}',
      actions: unique,
    );
    if (!mounted || picked == null) return;
    if (picked == 'delete') {
      await _delete(l);
    } else if (picked == 'feature') {
      await _toggleFeature(l);
    } else {
      await _applyStatus(l, picked);
    }
  }

  void _openDetails(Map<String, dynamic> l) {
    final img = adminFirstImage(l);
    final description = nonEmpty(l['description']);
    final seller = nonEmpty(l['user_name']) ?? nonEmpty(l['user_id']) ?? '—';
    showAdminSheet(
      context,
      title: '${l['title'] ?? 'Объявление'}',
      subtitle: adminMoney(l['price'], l['currency']),
      children: [
        if (img != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(height: 200, width: double.infinity, child: OkiImage(url: img, icon: Icons.image_outlined)),
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: '${l['status'] ?? ''}'),
            if (asBool(l['is_shop_product']))
              OkiPill(label: 'Товар магазина', background: context.oki.container, foreground: context.oki.muted),
            if (asBool(l['is_featured']))
              OkiPill(label: 'Рекомендуем', background: context.oki.primaryContainer, foreground: context.oki.onContainer),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Продавец', value: seller),
        if (nonEmpty(l['category_name']) != null) AdminDetailRow(label: 'Категория', value: '${l['category_name']}'),
        if (nonEmpty(l['city']) != null) AdminDetailRow(label: 'Город', value: '${l['city']}'),
        if (nonEmpty(l['phone']) != null) AdminDetailRow(label: 'Телефон', value: '${l['phone']}', selectable: true),
        AdminDetailRow(label: 'Создано', value: adminDate(l['created_at'])),
        if (nonEmpty(l['slug']) != null) AdminDetailRow(label: 'Ссылка', value: '/product/${l['slug']}', selectable: true),
        if (nonEmpty(l['story_media_url']) != null) ...[
          const SizedBox(height: 8),
          Text('Медиа шопса', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.oki.muted)),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(height: 170, width: double.infinity, child: OkiImage(url: '${l['story_media_url']}', icon: Icons.image_outlined)),
          ),
        ],
        if (description != null) ...[
          const SizedBox(height: 8),
          Text('Описание', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.oki.muted)),
          const SizedBox(height: 5),
          Text(description, style: TextStyle(fontSize: 13.5, height: 1.45, color: context.oki.text)),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            if (!['active', 'boosted'].contains('${l['status']}'))
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _applyStatus(l, 'active');
                  },
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text('Одобрить'),
                ),
              ),
            if (!['active', 'boosted'].contains('${l['status']}')) const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  _openActions(l);
                },
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('Действия'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 8, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 98)],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8),
        children: [AdminErrorView(message: _error!, onRetry: () => _load(reset: true))],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          OkiEmptyState(
            icon: Icons.sell_outlined,
            title: 'Объявлений нет',
            message: 'В этом фильтре пока ничего нет.',
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 8, OkiMetrics.pagePadding, 28),
      itemCount: _items.length + (_items.length < _total ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (_, i) {
        if (i >= _items.length) {
          return AdminLoadMoreButton(loading: _loadingMore, onPressed: () => _load());
        }
        final l = _items[i];
        final img = adminFirstImage(l);
        final status = '${l['status'] ?? ''}';
        return AdminTile(
          title: '${l['title'] ?? 'Без названия'}',
          subtitle: '${adminMoney(l['price'], l['currency'])} · ${nonEmpty(l['city']) ?? 'город не указан'}\n${nonEmpty(l['user_name']) ?? 'Продавец'}${nonEmpty(l['category_name']) != null ? ' · ${l['category_name']}' : ''}',
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: SizedBox(width: 54, height: 54, child: OkiImage(url: img, icon: Icons.sell_outlined, iconSize: 22)),
          ),
          badges: [
            AdminStatusPill(status: status),
            if (asBool(l['is_shop_product']))
              OkiPill(label: 'Товар магазина', background: context.oki.container, foreground: context.oki.muted),
            if (asBool(l['is_featured']))
              OkiPill(label: 'Рекомендуем', background: context.oki.primaryContainer, foreground: context.oki.onContainer),
          ],
          onTap: () => _openDetails(l),
          trailing: IconButton(
            onPressed: () => _openActions(l),
            tooltip: 'Действия',
            icon: Icon(Icons.more_vert_rounded, size: 20, color: context.oki.muted),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiSubPage(
      title: 'Объявления',
      subtitle: _total > 0 ? 'Всего: $_total' : 'Модерация и управление',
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
              hint: 'Поиск по названию, продавцу…',
              onChanged: _onSearchChanged,
              onSubmitted: (_) {
                _debounce?.cancel();
                _load(reset: true);
              },
            ),
          ),
          AdminFilterRow(
            selected: _status,
            onSelect: (v) {
              if (_status == v) return;
              setState(() => _status = v);
              _load(reset: true);
            },
            options: const [
              ('all', 'Все'),
              ('moderation', 'На модерации'),
              ('active', 'Активные'),
              ('pending', 'Ожидают'),
              ('blocked', 'Заблокированные'),
              ('rejected', 'Отклонённые'),
              ('completed', 'Завершённые'),
              ('draft', 'Черновики'),
              ('boosted', 'Поднятые'),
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
