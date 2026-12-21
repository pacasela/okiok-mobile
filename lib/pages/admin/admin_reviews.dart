import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

/// Отзывы: просмотр отзывов о пользователях, компаниях и товарах.
/// В веб-панели отзывы только просматриваются (скрытие идёт через жалобы).
class AdminReviewsPage extends StatefulWidget {
  const AdminReviewsPage({super.key});

  @override
  State<AdminReviewsPage> createState() => _AdminReviewsPageState();
}

class _AdminReviewsPageState extends State<AdminReviewsPage> {
  static const int _pageSize = 30;

  final List<Map<String, dynamic>> _items = [];
  String _type = 'all';
  String _status = 'all';
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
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
      final rows = await context.read<AppState>().api.fetchAdminReviews(
            type: _type == 'all' ? null : _type,
            status: _status == 'all' ? null : _status,
            limit: _pageSize,
            offset: reset ? 0 : _items.length,
          );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(rows);
        _hasMore = rows.length >= _pageSize;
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

  String _targetLabel(Map<String, dynamic> r) {
    if (nonEmpty(r['company_id']) != null) return nonEmpty(r['company_name']) ?? 'Компания';
    if (nonEmpty(r['listing_id']) != null) return nonEmpty(r['listing_title']) ?? 'Товар';
    if (nonEmpty(r['target_user_id']) != null) return 'Пользователь';
    return 'Отзыв';
  }

  IconData _targetIcon(Map<String, dynamic> r) {
    if (nonEmpty(r['company_id']) != null) return Icons.storefront_outlined;
    if (nonEmpty(r['listing_id']) != null) return Icons.sell_outlined;
    return Icons.person_outline_rounded;
  }

  String _stars(dynamic rating) {
    final n = asInt(rating).clamp(0, 5).toInt();
    return '${'★' * n}${'☆' * (5 - n)}';
  }

  void _openDetails(Map<String, dynamic> r) {
    final c = context.oki;
    final rating = asInt(r['rating']);
    final comment = nonEmpty(r['comment']);
    final title = nonEmpty(r['title']);
    showAdminSheet(
      context,
      title: title ?? _targetLabel(r),
      subtitle: '${r['reviewer_name'] ?? 'Автор неизвестен'} · ${_stars(rating)}',
      children: [
        Row(
          children: [
            OkiPill(
              label: '$rating ★',
              background: c.warningBg,
              foreground: c.warning,
            ),
            const SizedBox(width: 6),
            AdminStatusPill(status: '${r['status'] ?? ''}'),
            const SizedBox(width: 6),
            OkiPill(label: _targetLabel(r), background: c.container, foreground: c.text),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Автор', value: nonEmpty(r['reviewer_name']) ?? '—'),
        AdminDetailRow(label: 'Кому', value: _targetLabel(r)),
        if (nonEmpty(r['company_name']) != null) AdminDetailRow(label: 'Компания', value: '${r['company_name']}'),
        if (nonEmpty(r['listing_title']) != null) AdminDetailRow(label: 'Товар', value: '${r['listing_title']}'),
        AdminDetailRow(label: 'Создан', value: adminDate(r['created_at'])),
        AdminDetailRow(label: 'ID', value: '${r['id'] ?? ''}', selectable: true),
        if (comment != null) ...[
          const SizedBox(height: 8),
          Text('Текст отзыва', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.muted)),
          const SizedBox(height: 5),
          Text(comment, style: TextStyle(fontSize: 13.5, height: 1.45, color: c.text)),
        ],
        const SizedBox(height: 16),
        AdminWebLinkButton(section: 'reviews'),
      ],
    );
  }

  Widget _body() {
    final c = context.oki;
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 88)],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 10),
        children: [AdminErrorView(message: _error!, onRetry: () => _load(reset: true))],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          OkiEmptyState(
            icon: Icons.reviews_outlined,
            title: 'Отзывов нет',
            message: 'В этом фильтре пока пусто.',
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 28),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (_, i) {
        if (i >= _items.length) {
          return AdminLoadMoreButton(loading: _loadingMore, onPressed: () => _load());
        }
        final r = _items[i];
        final rating = asInt(r['rating']);
        final comment = nonEmpty(r['comment']);
        final title = nonEmpty(r['title']) ?? _targetLabel(r);
        final subtitle = [
          if (nonEmpty(r['reviewer_name']) != null) '${r['reviewer_name']}',
          if (comment != null) comment,
        ].join(' · ');
        return AdminTile(
          title: title,
          subtitle: subtitle,
          leading: AdminAvatar(text: title, icon: _targetIcon(r)),
          badges: [
            OkiPill(label: '$rating ★', background: c.warningBg, foreground: c.warning),
            AdminStatusPill(status: '${r['status'] ?? ''}'),
            OkiPill(label: _targetLabel(r), background: c.container, foreground: c.muted),
          ],
          footer: Text('Создан: ${adminDate(r['created_at'])}', style: TextStyle(fontSize: 11.5, color: c.muted)),
          onTap: () => _openDetails(r),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiSubPage(
      title: 'Отзывы',
      subtitle: _items.isNotEmpty ? 'Загружено: ${_items.length}' : 'Отзывы пользователей',
      actions: [
        IconButton(
          onPressed: () => _load(reset: true),
          tooltip: 'Обновить',
          icon: Icon(Icons.refresh_rounded, size: 21, color: c.muted),
        ),
      ],
      child: Column(
        children: [
          const SizedBox(height: 10),
          AdminFilterRow(
            selected: _type,
            onSelect: (v) {
              if (_type == v) return;
              setState(() => _type = v);
              _load(reset: true);
            },
            options: const [
              ('all', 'Все'),
              ('user', 'Пользователи'),
              ('company', 'Компании'),
              ('listing', 'Товары'),
            ],
          ),
          const SizedBox(height: 6),
          AdminFilterRow(
            selected: _status,
            onSelect: (v) {
              if (_status == v) return;
              setState(() => _status = v);
              _load(reset: true);
            },
            options: const [
              ('all', 'Любой статус'),
              ('visible', 'Опубликованные'),
              ('hidden', 'Скрытые'),
              ('deleted', 'Удалённые'),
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
