import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Список диалогов — перенос `MessagesPage.tsx` (мобильная колонка):
/// заголовок, техподдержка, вкладки «Продажа / Покупка», поиск и список чатов.
class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key, this.initialTab = 'selling'});

  /// `selling` | `support` (маршруты `/support` и `/messages?tab=support`).
  final String initialTab;

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  late String _tab = widget.initialTab == 'support' ? 'support' : 'selling';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (!state.isLoggedIn) {
        Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': '/messages'});
        return;
      }
      state.ensureConversations();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _open(Conversation c) {
    final state = context.read<AppState>();
    if (c.unreadCount > 0) state.markConversationRead(c.id);
    Navigator.of(context).pushNamed('/messages/${c.id}', arguments: {'conversation': c});
  }

  Future<void> _openSupport(AppState state) async {
    final support = state.conversations.where((c) => c.isSupport).toList();
    if (support.isNotEmpty) {
      _open(support.first);
      return;
    }
    if (!state.isLoggedIn) {
      await Navigator.of(context).pushNamed('/signin', arguments: {'next': '/support'});
      return;
    }
    final subject = TextEditingController();
    final body = TextEditingController();
    final c = context.oki;
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Обращение в поддержку', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: subject,
              style: TextStyle(fontSize: 14, color: c.text),
              decoration: const InputDecoration(hintText: 'Тема обращения'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: body,
              minLines: 3,
              maxLines: 6,
              style: TextStyle(fontSize: 14, height: 1.4, color: c.text),
              decoration: const InputDecoration(hintText: 'Опишите проблему или вопрос'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Отправить')),
        ],
      ),
    );
    final subjectText = subject.text.trim();
    final bodyText = body.text.trim();
    subject.dispose();
    body.dispose();
    if (send != true || !mounted) return;
    if (subjectText.isEmpty || bodyText.isEmpty) {
      showOkiToast(context, 'Заполните тему и сообщение', error: true);
      return;
    }
    try {
      final r = await state.api.createSupportTicket(subject: subjectText, body: bodyText);
      await state.reloadConversations();
      if (!mounted) return;
      final conv = r['conversation'];
      final id = conv is Map ? '${conv['id'] ?? ''}' : '';
      if (id.isNotEmpty) {
        Navigator.of(context).pushNamed('/messages/$id');
      } else {
        showOkiToast(context, 'Обращение отправлено');
      }
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    if (!state.isLoggedIn) {
      return const SizedBox.shrink();
    }
    final all = state.conversations;
    final personal = all.where((x) => !x.isSupport).toList()
      ..sort((a, b) => (b.updatedAt ?? '').compareTo(a.updatedAt ?? ''));
    final support = all.where((x) => x.isSupport).toList()
      ..sort((a, b) => (b.updatedAt ?? '').compareTo(a.updatedAt ?? ''));
    final uid = state.user?.id;
    // Продажа — я продавец в диалоге, Покупка — я покупатель
    // (как `selling`/`buying` в MessagesPage.tsx). Если сервер не вернул
    // роли участников, показываем все диалоги во вкладке «Продажа».
    final hasRoles = personal.any((c) => c.sellerId != null || c.buyerId != null);
    final selling = !hasRoles ? personal : personal.where((c) => c.sellerId != null && c.sellerId == uid).toList();
    final buying = !hasRoles ? <Conversation>[] : personal.where((c) => c.buyerId != null && c.buyerId == uid && c.sellerId != uid).toList();
    final q = _searchCtrl.text.trim().toLowerCase();
    final supportMode = _tab == 'support';
    final source = supportMode ? support : (_tab == 'buying' ? buying : selling);
    final list = source.where((x) {
      if (q.isEmpty) return true;
      return x.title.toLowerCase().contains(q) ||
          (x.listingTitle ?? '').toLowerCase().contains(q) ||
          x.preview.toLowerCase().contains(q);
    }).toList();

    return AppShell(
      activePath: '/messages',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 16, OkiMetrics.pagePadding, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Связь с покупателями', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                      const SizedBox(height: 3),
                      Text('Сообщения', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.1, color: c.text)),
                    ],
                  ),
                ),
                OkiCircleIconButton(
                  icon: Icons.support_agent_rounded,
                  onTap: () => _openSupport(state),
                  tooltip: 'Техподдержка',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding),
            child: supportMode
                ? Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(12)),
                    child: Text('Обращения в поддержку', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                  )
                : _Tabs(
                    tab: _tab,
                    counts: {
                      'selling': selling.where((x) => !x.isSupport).length,
                      'buying': buying.length,
                    },
                    onChanged: (v) => setState(() => _tab = v),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 8),
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.outline.withValues(alpha: 0.6))),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 18, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(fontSize: 13.5, color: c.text),
                      decoration: InputDecoration(
                        hintText: _tab == 'selling' ? 'Поиск по объявлениям' : 'Поиск по диалогам',
                        hintStyle: TextStyle(fontSize: 13, color: c.muted),
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (q.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                      child: Icon(Icons.close_rounded, size: 17, color: c.muted),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: !state.conversationsLoaded
                ? ListView.separated(
                    padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 4, OkiMetrics.pagePadding, 20),
                    itemCount: 5,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, __) => const Skeleton(height: 64, radius: 14),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 2, OkiMetrics.pagePadding, 24),
                    children: [
                      // Техподдержка
                      if (!supportMode) ...[
                        _ConvTile(
                          title: 'Техподдержка',
                          subtitle: support.isNotEmpty ? support.first.preview : 'Задать вопрос',
                          icon: Icons.support_agent_rounded,
                          unread: support.isNotEmpty ? support.first.unreadCount : 0,
                          time: support.isNotEmpty ? _shortTime(support.first.updatedAt) : '',
                          onTap: () => _openSupport(state),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (list.isEmpty)
                        OkiEmptyState(
                          icon: Icons.chat_bubble_outline_rounded,
                          title: q.isNotEmpty ? 'Ничего не найдено' : 'Нет диалогов',
                          message: q.isNotEmpty
                              ? 'Попробуйте изменить запрос.'
                              : supportMode
                                  ? 'Здесь появятся ваши обращения в поддержку.'
                                  : _tab == 'selling'
                                      ? 'Здесь появятся чаты по вашим объявлениям.'
                                      : 'Здесь появятся чаты по вашим покупкам.',
                          actionLabel: supportMode && q.isEmpty ? 'Написать в поддержку' : null,
                          onAction: supportMode && q.isEmpty ? () => _openSupport(state) : null,
                        )
                      else ..._buildPersonal(state, list),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildPersonal(AppState state, List<Conversation> list) {
    return [
      for (var i = 0; i < list.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        _ConvTile(
          title: list[i].title,
          subtitle: (list[i].listingTitle ?? '').isNotEmpty ? list[i].listingTitle! : list[i].preview,
          imageUrl: list[i].listingImage,
          avatarUrl: list[i].avatar,
          unread: list[i].unreadCount,
          time: _shortTime(list[i].updatedAt),
          onTap: () => _open(list[i]),
        ),
      ],
    ];
  }

  String _shortTime(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.counts, required this.onChanged});

  final String tab;
  final Map<String, int> counts;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    Widget tabBtn(String id, String label) {
      final active = tab == id;
      return Expanded(
        child: Material(
          color: active ? c.card : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          elevation: active && !c.isDark ? 1 : 0,
          shadowColor: Colors.black.withValues(alpha: 0.1),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () => onChanged(id),
            child: Container(
              height: 38,
              alignment: Alignment.center,
              child: Text.rich(
                TextSpan(
                  text: label,
                  style: TextStyle(fontSize: 13.5, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? c.text : c.muted),
                  children: [
                    if ((counts[id] ?? 0) > 0)
                      TextSpan(
                        text: '  ${counts[id]}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.muted.withValues(alpha: 0.75)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          tabBtn('selling', 'Продажа'),
          tabBtn('buying', 'Покупка'),
        ],
      ),
    );
  }
}

class _ConvTile extends StatelessWidget {
  const _ConvTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.imageUrl,
    this.avatarUrl,
    this.icon,
    this.unread = 0,
    this.time = '',
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? imageUrl;
  final String? avatarUrl;
  final IconData? icon;
  final int unread;
  final String time;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiCard(
      padding: const EdgeInsets.all(11),
      radius: 16,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(color: c.circle, shape: BoxShape.circle),
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
            child: icon != null
                ? Icon(icon, size: 22, color: c.primary)
                : (imageUrl != null && imageUrl!.isNotEmpty)
                    ? OkiImage(url: imageUrl, icon: Icons.chat_bubble_outline_rounded, iconSize: 20)
                    : (avatarUrl != null && avatarUrl!.isNotEmpty)
                        ? OkiImage(url: avatarUrl, icon: Icons.person_outline_rounded, iconSize: 20)
                        : Text(initialsOf(title), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.primary)),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.text),
                      ),
                    ),
                    if (time.isNotEmpty)
                      Text(time, style: TextStyle(fontSize: 11, color: c.muted)),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: unread > 0 ? c.text : c.muted, fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.w400),
                      ),
                    ),
                    if (unread > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        constraints: const BoxConstraints(minWidth: 20),
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          unread > 99 ? '99+' : '$unread',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.onPrimary, height: 1),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
