import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import '../chat_page.dart';
import 'admin_common.dart';

/// Обращения в поддержку: очередь тикетов, статусы, приоритеты и чат.
class AdminSupportPage extends StatefulWidget {
  const AdminSupportPage({super.key});

  @override
  State<AdminSupportPage> createState() => _AdminSupportPageState();
}

class _AdminSupportPageState extends State<AdminSupportPage> {
  final List<Map<String, dynamic>> _items = [];
  String _status = 'open';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows = await context.read<AppState>().api.fetchAdminSupportTickets(
            status: _status == 'all' ? null : _status,
          );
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

  String _subject(Map<String, dynamic> t) {
    final subject = (t['subject'] ?? '').toString().trim();
    if (subject.isNotEmpty) return subject;
    final first = (t['first_message'] ?? '').toString().trim();
    if (first.isNotEmpty) return first.length > 60 ? '${first.substring(0, 60)}…' : first;
    return 'Обращение в поддержку';
  }

  String _buyerName(Map<String, dynamic> t) {
    final other = t['other_participant'];
    if (other is Map) {
      final name = nonEmpty(other['name']) ?? nonEmpty(other['email']);
      if (name != null) return name;
    }
    return nonEmpty(t['buyer_name']) ?? nonEmpty(t['buyer_email']) ?? 'Пользователь';
  }

  String _buyerEmail(Map<String, dynamic> t) {
    final other = t['other_participant'];
    if (other is Map) {
      final email = nonEmpty(other['email']);
      if (email != null) return email;
    }
    return nonEmpty(t['buyer_email']) ?? '';
  }

  String _ticketStatus(Map<String, dynamic> t) {
    final s = (t['ticket_status'] ?? '').toString().trim();
    return s.isEmpty ? 'open' : s;
  }

  String _priority(Map<String, dynamic> t) {
    final p = (t['ticket_priority'] ?? '').toString().trim();
    return p.isEmpty ? 'normal' : p;
  }

  void _replaceLocal(String id, Map<String, dynamic> patch) {
    final idx = _items.indexWhere((x) => '${x['id']}' == id);
    if (idx < 0) return;
    final next = {..._items[idx], ...patch};
    if (_status != 'all' && _ticketStatus(next) != _status) {
      _items.removeAt(idx);
      return;
    }
    _items[idx] = next;
  }

  Future<void> _setStatus(Map<String, dynamic> t, String status) async {
    final id = '${t['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.setSupportTicketStatus(id, status);
      if (!mounted) return;
      setState(() => _replaceLocal(id, {...updated, 'ticket_status': status}));
      showOkiToast(context, 'Статус обращения: ${adminStatusLabel(status)}');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _setPriority(Map<String, dynamic> t, String priority) async {
    final id = '${t['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.setSupportTicketPriority(id, priority);
      if (!mounted) return;
      setState(() => _replaceLocal(id, {...updated, 'ticket_priority': priority}));
      showOkiToast(context, 'Приоритет: ${adminStatusLabel(priority)}');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _openChat(Map<String, dynamic> t) async {
    final id = '${t['id'] ?? ''}';
    if (id.isEmpty) return;
    final conv = Conversation.fromJson({
      ...t,
      'title': _subject(t),
      'is_support': true,
      'other_name': _buyerName(t),
    });
    final buyer = _buyerName(t);
    final email = _buyerEmail(t);
    final subtitle = email.isNotEmpty && email != buyer ? '$buyer · $email' : buyer;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatPage(
          conversationId: id,
          conversation: conv,
          isSupport: true,
          titleOverride: _subject(t),
          subtitleOverride: subtitle,
          showQuickReplies: false,
          onSent: () {
            if (mounted) _load();
          },
        ),
      ),
    );
    if (mounted) _load();
  }

  void _openDetails(Map<String, dynamic> t) {
    final c = context.oki;
    final id = '${t['id'] ?? ''}';
    final buyer = _buyerName(t);
    final email = _buyerEmail(t);
    final created = adminDate(t['created_at'] ?? t['submitted_at']);
    final updated = adminDate(t['last_message_at'] ?? t['updated_at']);
    showAdminSheet(
      context,
      title: _subject(t),
      subtitle: buyer,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: _ticketStatus(t)),
            OkiPill(
              label: 'Приоритет: ${adminStatusLabel(_priority(t))}',
              background: c.container,
              foreground: c.text,
            ),
            if (nonEmpty(t['ticket_category']) != null)
              OkiPill(label: '${t['ticket_category']}', background: c.primaryContainer, foreground: c.onContainer),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Заявитель', value: buyer),
        if (email.isNotEmpty) AdminDetailRow(label: 'E-mail', value: email, selectable: true),
        AdminDetailRow(label: 'ID обращения', value: id, selectable: true),
        if (nonEmpty(t['operator_name']) != null) AdminDetailRow(label: 'Оператор', value: '${t['operator_name']}'),
        if (created.isNotEmpty) AdminDetailRow(label: 'Создано', value: created),
        if (updated.isNotEmpty) AdminDetailRow(label: 'Обновлено', value: updated),
        if (nonEmpty(t['first_message']) != null) ...[
          const SizedBox(height: 6),
          Text('Первое сообщение', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.muted)),
          const SizedBox(height: 5),
          Text('${t['first_message']}', style: TextStyle(fontSize: 13.5, height: 1.45, color: c.text)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            _openChat(t);
          },
          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
          label: const Text('Открыть переписку'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            _openActions(t);
          },
          icon: const Icon(Icons.tune_rounded, size: 17),
          label: const Text('Статус и приоритет'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
        ),
      ],
    );
  }

  Future<void> _openActions(Map<String, dynamic> t) async {
    final status = _ticketStatus(t);
    final priority = _priority(t);
    final picked = await adminActionSheet(
      context,
      title: _subject(t),
      subtitle: '${_buyerName(t)} · ${adminStatusLabel(status)} · ${adminStatusLabel(priority)}',
      actions: [
        (value: 'chat', label: 'Открыть переписку', icon: Icons.chat_bubble_outline_rounded, destructive: false),
        if (status != 'open') (value: 'status:open', label: 'Статус: Открыт', icon: Icons.mark_chat_unread_outlined, destructive: false),
        if (status != 'answered') (value: 'status:answered', label: 'Статус: Отвечен', icon: Icons.mark_email_read_outlined, destructive: false),
        if (status != 'closed') (value: 'status:closed', label: 'Статус: Закрыт', icon: Icons.check_circle_outline_rounded, destructive: false),
        if (priority != 'low') (value: 'priority:low', label: 'Приоритет: Низкий', icon: Icons.low_priority_rounded, destructive: false),
        if (priority != 'normal') (value: 'priority:normal', label: 'Приоритет: Обычный', icon: Icons.drag_handle_rounded, destructive: false),
        if (priority != 'high') (value: 'priority:high', label: 'Приоритет: Высокий', icon: Icons.keyboard_double_arrow_up_rounded, destructive: false),
        if (priority != 'urgent') (value: 'priority:urgent', label: 'Приоритет: Срочный', icon: Icons.priority_high_rounded, destructive: true),
        (value: 'details', label: 'Детали обращения', icon: Icons.info_outline_rounded, destructive: false),
      ],
    );
    if (!mounted || picked == null) return;
    if (picked == 'chat') {
      await _openChat(t);
    } else if (picked == 'details') {
      _openDetails(t);
    } else if (picked.startsWith('status:')) {
      await _setStatus(t, picked.substring(7));
    } else if (picked.startsWith('priority:')) {
      await _setPriority(t, picked.substring(9));
    }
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
        children: [AdminErrorView(message: _error!, onRetry: _load)],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          OkiEmptyState(
            icon: Icons.support_agent_rounded,
            title: 'Обращений нет',
            message: _status == 'open' ? 'Новые обращения появятся здесь.' : 'В этом фильтре пока пусто.',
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
        final t = _items[i];
        final id = '${t['id'] ?? ''}';
        final buyer = _buyerName(t);
        final email = _buyerEmail(t);
        final status = _ticketStatus(t);
        final priority = _priority(t);
        final last = nonEmpty(t['last_message']) ?? nonEmpty(t['first_message']);
        final when = formatDate(t['last_message_at'] ?? t['created_at']);
        final unread = asInt(t['unread_count']);
        final subtitleParts = <String>[
          if (email.isNotEmpty) email,
          if (last != null) last,
        ];
        return AdminTile(
          title: _subject(t),
          subtitle: subtitleParts.join(' · '),
          leading: AdminAvatar(text: buyer, icon: Icons.support_agent_rounded),
          badges: [
            AdminStatusPill(status: status),
            OkiPill(
              label: adminStatusLabel(priority),
              background: priority == 'urgent' || priority == 'high' ? c.errorBg : c.container,
              foreground: priority == 'urgent' || priority == 'high' ? c.error : c.muted,
            ),
            if (unread > 0) OkiPill(label: 'Новых: $unread', background: c.warningBg, foreground: c.warning),
            if (nonEmpty(t['operator_name']) != null)
              OkiPill(label: '${t['operator_name']}', background: c.primaryContainer, foreground: c.onContainer),
          ],
          footer: Text(
            '${when.isEmpty ? '' : '$when · '}ID ${id.length > 8 ? id.substring(0, 8) : id}',
            style: TextStyle(fontSize: 11.5, color: c.muted),
          ),
          onTap: () => _openChat(t),
          trailing: IconButton(
            onPressed: () => _openActions(t),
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
      title: 'Поддержка',
      subtitle: _items.isNotEmpty ? 'Обращений: ${_items.length}' : 'Очередь обращений',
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
            selected: _status,
            onSelect: (v) {
              if (_status == v) return;
              setState(() {
                _status = v;
                _items.clear();
              });
              _load();
            },
            options: const [
              ('open', 'Открытые'),
              ('answered', 'Отвеченные'),
              ('closed', 'Закрытые'),
              ('all', 'Все'),
            ],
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
