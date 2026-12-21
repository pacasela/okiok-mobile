import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

/// Жалобы: на контент (пользователи, объявления, магазины, сообщения,
/// истории, отзывы) и отдельно жалобы на отзывы.
class AdminComplaintsPage extends StatefulWidget {
  const AdminComplaintsPage({super.key});

  @override
  State<AdminComplaintsPage> createState() => _AdminComplaintsPageState();
}

class _AdminComplaintsPageState extends State<AdminComplaintsPage> {
  final List<Map<String, dynamic>> _items = [];
  String _mode = 'content';
  String _status = 'all';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String _targetTypeLabel(String type) {
    switch (type) {
      case 'user':
        return 'Пользователь';
      case 'listing':
        return 'Объявление';
      case 'product':
        return 'Товар';
      case 'store':
        return 'Магазин';
      case 'message':
        return 'Сообщение';
      case 'story':
        return 'История';
      case 'review':
        return 'Отзыв';
      case 'auction':
        return 'Аукцион';
      case 'conversation':
        return 'Диалог';
      default:
        return type.isEmpty ? 'Контент' : type;
    }
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = context.read<AppState>().api;
      final status = _status == 'all' ? null : _status;
      final rows = _mode == 'content'
          ? await api.fetchAdminComplaints(status: status)
          : await api.fetchAdminReviewComplaints(status: status);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(rows);
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorMessage(e);
      });
    }
  }

  void _replaceItem(String id, Map<String, dynamic> patch) {
    final idx = _items.indexWhere((x) => '${x['id']}' == id);
    if (idx < 0) return;
    final next = {..._items[idx], ...patch};
    if (_status != 'all' && '${next['status'] ?? ''}' != _status) {
      _items.removeAt(idx);
      return;
    }
    _items[idx] = next;
  }

  Future<void> _resolveContent(Map<String, dynamic> c) async {
    final id = '${c['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    final targetType = '${c['target_type'] ?? ''}';
    final hasUser = targetType == 'user' || nonEmpty(c['target_user_id']) != null;
    final hasListing = nonEmpty(c['listing_id']) != null || nonEmpty(c['target_listing_id']) != null;
    final hasReview = nonEmpty(c['review_id']) != null;
    final hasStore = nonEmpty(c['store_id']) != null;
    final hasMessage = nonEmpty(c['message_id']) != null;
    final hasStory = nonEmpty(c['story_id']) != null;

    final actions = <({String value, String label, IconData icon, bool destructive})>[
      (value: 'dismiss', label: 'Отклонить жалобу', icon: Icons.close_rounded, destructive: false),
      if (hasUser) (value: 'warn', label: 'Предупредить пользователя', icon: Icons.warning_amber_rounded, destructive: false),
      if (hasUser) (value: 'ban', label: 'Заблокировать пользователя', icon: Icons.block_rounded, destructive: true),
      if (hasListing) (value: 'block_listing', label: 'Заблокировать объявление', icon: Icons.sell_outlined, destructive: true),
      if (hasReview) (value: 'block_review', label: 'Скрыть отзыв', icon: Icons.star_outline_rounded, destructive: true),
      if (hasStore) (value: 'block_store', label: 'Заблокировать магазин', icon: Icons.storefront_outlined, destructive: true),
      if (hasMessage) (value: 'delete_message', label: 'Удалить сообщение', icon: Icons.delete_outline_rounded, destructive: true),
      if (hasStory) (value: 'hide_story', label: 'Скрыть историю', icon: Icons.hide_image_outlined, destructive: true),
    ];
    final picked = await adminActionSheet(
      context,
      title: 'Обработать жалобу',
      subtitle: '${_targetTypeLabel(targetType)}: ${nonEmpty(c['target_name']) ?? nonEmpty(c['target_listing_title']) ?? '—'}',
      actions: actions,
    );
    if (!mounted || picked == null) return;

    String comment = '';
    if (picked == 'dismiss') {
      final ok = await adminConfirm(
        context,
        title: 'Отклонить жалобу?',
        message: 'Жалоба будет закрыта без применения мер.',
        confirmLabel: 'Отклонить',
      );
      if (!ok) return;
    } else {
      final text = await adminAskText(
        context,
        title: picked == 'warn'
            ? 'Предупреждение пользователю'
            : picked == 'ban'
                ? 'Блокировка пользователя'
                : 'Комментарий модератора',
        hint: 'Причина / комментарий',
        confirmLabel: 'Применить',
        required: picked != 'warn',
        destructive: picked == 'ban' || picked.startsWith('block_') || picked.startsWith('delete_') || picked.startsWith('hide_'),
      );
      if (text == null) return;
      comment = text;
    }

    try {
      final res = await api.resolveAdminComplaint(
            id,
            action: picked,
            moderatorComment: comment,
          );
      if (!mounted) return;
      final updated = res['complaint'] is Map ? ApiClient.asMap(res['complaint']) : <String, dynamic>{};
      setState(() => _replaceItem(id, {
            ...updated,
            'status': 'resolved',
            'moderation_action': picked,
            'moderator_comment': comment,
          }));
      showOkiToast(context, 'Жалоба обработана');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _resolveReview(Map<String, dynamic> c) async {
    final id = '${c['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    final picked = await adminActionSheet(
      context,
      title: 'Решение по жалобе на отзыв',
      subtitle: nonEmpty(c['reason']) ?? nonEmpty(c['review_comment']) ?? '',
      actions: const [
        (value: 'keep', label: 'Оставить отзыв (отклонить жалобу)', icon: Icons.check_circle_outline_rounded, destructive: false),
        (value: 'hide', label: 'Скрыть отзыв', icon: Icons.visibility_off_outlined, destructive: true),
        (value: 'delete', label: 'Удалить отзыв', icon: Icons.delete_outline_rounded, destructive: true),
      ],
    );
    if (!mounted || picked == null) return;

    String reason = '';
    if (picked == 'keep') {
      final ok = await adminConfirm(
        context,
        title: 'Оставить отзыв?',
        message: 'Жалоба будет отклонена, отзыв останется опубликованным.',
        confirmLabel: 'Оставить',
      );
      if (!ok) return;
    } else {
      final text = await adminAskText(
        context,
        title: picked == 'hide' ? 'Скрыть отзыв' : 'Удалить отзыв',
        hint: 'Причина модерации',
        confirmLabel: picked == 'hide' ? 'Скрыть' : 'Удалить',
        required: true,
        destructive: true,
      );
      if (text == null || text.trim().isEmpty) return;
      reason = text.trim();
    }

    try {
      await api.resolveAdminReviewComplaint(
            id,
            decision: picked,
            moderationReason: reason,
          );
      if (!mounted) return;
      final newStatus = picked == 'keep' ? 'dismissed' : (picked == 'hide' ? 'hidden' : 'deleted');
      final reviewStatus = picked == 'keep' ? 'visible' : (picked == 'hide' ? 'hidden' : 'deleted');
      setState(() => _replaceItem(id, {
            'status': newStatus,
            'review_status': reviewStatus,
            'moderation_reason': reason,
          }));
      showOkiToast(context, 'Жалоба на отзыв обработана');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  void _openContentDetails(Map<String, dynamic> c) {
    final col = context.oki;
    final status = '${c['status'] ?? ''}';
    final targetType = '${c['target_type'] ?? ''}';
    final targetName = nonEmpty(c['target_name']) ?? nonEmpty(c['target_listing_title']) ?? '—';
    final action = nonEmpty(c['moderation_action']);
    showAdminSheet(
      context,
      title: 'Жалоба на ${_targetTypeLabel(targetType).toLowerCase()}',
      subtitle: targetName,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: status),
            OkiPill(label: _targetTypeLabel(targetType), background: col.container, foreground: col.text),
            if (action != null) OkiPill(label: 'Действие: $action', background: col.primaryContainer, foreground: col.onContainer),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Цель', value: targetName),
        if (nonEmpty(c['target_listing_title']) != null) AdminDetailRow(label: 'Объявление', value: '${c['target_listing_title']}'),
        if (nonEmpty(c['target_review_text']) != null) AdminDetailRow(label: 'Текст отзыва', value: '${c['target_review_text']}'),
        AdminDetailRow(label: 'Заявитель', value: nonEmpty(c['reporter_name']) ?? nonEmpty(c['reporter_email']) ?? '—'),
        if (nonEmpty(c['reporter_email']) != null) AdminDetailRow(label: 'E-mail', value: '${c['reporter_email']}', selectable: true),
        AdminDetailRow(label: 'Причина', value: nonEmpty(c['reason']) ?? '—'),
        if (nonEmpty(c['comment']) != null) AdminDetailRow(label: 'Комментарий', value: '${c['comment']}'),
        AdminDetailRow(label: 'Создана', value: adminDate(c['created_at'])),
        if (nonEmpty(c['resolved_at']) != null) AdminDetailRow(label: 'Решена', value: adminDate(c['resolved_at'])),
        if (nonEmpty(c['moderator_comment']) != null) AdminDetailRow(label: 'Комментарий модератора', value: '${c['moderator_comment']}'),
        if (status == 'open') ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              _resolveContent(c);
            },
            icon: const Icon(Icons.gavel_rounded, size: 17),
            label: const Text('Обработать жалобу'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          ),
        ],
      ],
    );
  }

  void _openReviewDetails(Map<String, dynamic> c) {
    final col = context.oki;
    final status = '${c['status'] ?? ''}';
    final rating = c['rating'];
    showAdminSheet(
      context,
      title: 'Жалоба на отзыв',
      subtitle: nonEmpty(c['reason']) ?? nonEmpty(c['review_comment']) ?? '',
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: status),
            if (rating != null) OkiPill(label: 'Оценка: $rating ★', background: col.warningBg, foreground: col.warning),
            if (nonEmpty(c['review_status']) != null) AdminStatusPill(status: '${c['review_status']}'),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Заявитель', value: nonEmpty(c['reporter_name']) ?? '—'),
        AdminDetailRow(label: 'Причина', value: nonEmpty(c['reason']) ?? '—'),
        if (nonEmpty(c['comment']) != null) AdminDetailRow(label: 'Комментарий', value: '${c['comment']}'),
        if (nonEmpty(c['review_comment']) != null) AdminDetailRow(label: 'Отзыв', value: '${c['review_comment']}'),
        AdminDetailRow(label: 'Создана', value: adminDate(c['created_at'])),
        if (nonEmpty(c['resolved_at']) != null) AdminDetailRow(label: 'Решена', value: adminDate(c['resolved_at'])),
        if (nonEmpty(c['moderation_reason']) != null) AdminDetailRow(label: 'Причина модерации', value: '${c['moderation_reason']}'),
        if (status == 'open') ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              _resolveReview(c);
            },
            icon: const Icon(Icons.gavel_rounded, size: 17),
            label: const Text('Принять решение'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          ),
        ],
      ],
    );
  }

  Widget _body() {
    final c = context.oki;
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 92)],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 10),
        children: [AdminErrorView(message: _error!, onRetry: _load)],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          OkiEmptyState(
            icon: Icons.flag_outlined,
            title: _mode == 'content' ? 'Жалоб нет' : 'Жалоб на отзывы нет',
            message: 'В этом фильтре пока ничего нет.',
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 28),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (_, i) {
        final item = _items[i];
        final status = '${item['status'] ?? ''}';
        final isOpen = status == 'open';
        if (_mode == 'content') {
          final type = '${item['target_type'] ?? ''}';
          final target = nonEmpty(item['target_name']) ?? nonEmpty(item['target_listing_title']) ?? 'Жалоба на контент';
          final reason = nonEmpty(item['reason']);
          final comment = nonEmpty(item['comment']);
          final subtitle = [
            if (reason != null) reason,
            if (comment != null) comment,
            if (nonEmpty(item['reporter_name']) != null) 'от ${item['reporter_name']}',
          ].join(' · ');
          return AdminTile(
            title: target,
            subtitle: subtitle,
            leading: AdminAvatar(text: target, icon: Icons.flag_outlined),
            badges: [
              AdminStatusPill(status: status),
              OkiPill(label: _targetTypeLabel(type), background: c.container, foreground: c.muted),
              if (nonEmpty(item['moderation_action']) != null)
                OkiPill(label: '${item['moderation_action']}', background: c.primaryContainer, foreground: c.onContainer),
            ],
            footer: Text('Создана: ${adminDate(item['created_at'])}', style: TextStyle(fontSize: 11.5, color: c.muted)),
            onTap: () => _openContentDetails(item),
            trailing: isOpen
                ? IconButton(
                    onPressed: () => _resolveContent(item),
                    tooltip: 'Обработать',
                    icon: Icon(Icons.gavel_rounded, size: 19, color: c.primary),
                  )
                : null,
          );
        }
        final rating = item['rating'];
        final ratingText = rating == null ? '' : ' · $rating ★';
        final reason = nonEmpty(item['reason']);
        final review = nonEmpty(item['review_comment']);
        final subtitle = [
          if (reason != null) reason,
          if (review != null) '«$review»',
          if (nonEmpty(item['reporter_name']) != null) 'от ${item['reporter_name']}',
        ].join(' · ');
        return AdminTile(
          title: 'Жалоба на отзыв$ratingText',
          subtitle: subtitle,
          leading: AdminAvatar(text: '★', icon: Icons.star_outline_rounded),
          badges: [
            AdminStatusPill(status: status),
            if (nonEmpty(item['review_status']) != null) AdminStatusPill(status: '${item['review_status']}'),
          ],
          footer: Text('Создана: ${adminDate(item['created_at'])}', style: TextStyle(fontSize: 11.5, color: c.muted)),
          onTap: () => _openReviewDetails(item),
          trailing: isOpen
              ? IconButton(
                  onPressed: () => _resolveReview(item),
                  tooltip: 'Принять решение',
                  icon: Icon(Icons.gavel_rounded, size: 19, color: c.primary),
                )
              : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final statusOptions = _mode == 'content'
        ? const [('all', 'Все'), ('open', 'Открытые'), ('resolved', 'Решённые')]
        : const [
            ('all', 'Все'),
            ('open', 'Открытые'),
            ('dismissed', 'Отклонены'),
            ('hidden', 'Скрыт отзыв'),
            ('deleted', 'Удалён отзыв'),
          ];
    return OkiSubPage(
      title: 'Жалобы',
      subtitle: _items.isNotEmpty ? 'Найдено: ${_items.length}' : 'Модерация жалоб',
      actions: [
        IconButton(
          onPressed: _load,
          tooltip: 'Обновить',
          icon: Icon(Icons.refresh_rounded, size: 21, color: c.muted),
        ),
      ],
      child: Column(
        children: [
          const SizedBox(height: 10),
          AdminFilterRow(
            selected: _mode,
            onSelect: (v) {
              if (_mode == v) return;
              setState(() {
                _mode = v;
                _status = 'all';
                _items.clear();
              });
              _load();
            },
            options: const [('content', 'Жалобы на контент'), ('reviews', 'Жалобы на отзывы')],
          ),
          const SizedBox(height: 6),
          AdminFilterRow(
            selected: _status,
            onSelect: (v) {
              if (_status == v) return;
              setState(() {
                _status = v;
                _items.clear();
              });
              _load();
            },
            options: statusOptions,
          ),
          const SizedBox(height: 4),
          Expanded(
            child: RefreshIndicator(
              color: c.primary,
              onRefresh: _load,
              child: _body(),
            ),
          ),
        ],
      ),
    );
  }
}
