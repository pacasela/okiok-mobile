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

/// Пользователи: поиск, фильтры по роли/блокировке, роли, блокировка,
/// подтверждения e-mail/телефона.
class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  final _searchCtrl = TextEditingController();
  final List<Map<String, dynamic>> _items = [];
  String _role = 'all';
  String _blocked = 'all';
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
      final res = await api.fetchAdminUsers(
        q: q.isEmpty ? null : q,
        role: _role == 'all' ? null : _role,
        blocked: _blocked == 'all' ? null : _blocked == 'blocked',
        limit: 30,
        offset: reset ? 0 : _items.length,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(ApiClient.asList(res['users']));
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

  void _replaceLocal(String id, Map<String, dynamic> updated) {
    final idx = _items.indexWhere((x) => '${x['id']}' == id);
    if (idx < 0) return;
    final next = {..._items[idx], ...updated};
    final roleOk = _role == 'all' || '${next['role'] ?? ''}' == _role;
    final blockedOk = _blocked == 'all' || (_blocked == 'blocked' ? asBool(next['is_blocked']) : !asBool(next['is_blocked']));
    if (!roleOk || !blockedOk) {
      _items.removeAt(idx);
      if (_total > 0) _total--;
      return;
    }
    _items[idx] = next;
  }

  Future<void> _patch(Map<String, dynamic> u, Map<String, dynamic> payload, String toast) async {
    final id = '${u['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.updateAdminUser(id, payload);
      if (!mounted) return;
      setState(() => _replaceLocal(id, {...payload, ...updated}));
      showOkiToast(context, toast);
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _toggleBlock(Map<String, dynamic> u) async {
    final blocked = asBool(u['is_blocked']);
    final name = '${u['name'] ?? u['email'] ?? 'Пользователь'}';
    if (!blocked) {
      final ok = await adminConfirm(
        context,
        title: 'Заблокировать пользователя?',
        message: '«$name» потеряет доступ ко всем сессиям и не сможет войти.',
        confirmLabel: 'Заблокировать',
        destructive: true,
      );
      if (!ok) return;
    }
    await _patch(u, {'is_blocked': !blocked}, blocked ? 'Пользователь разблокирован' : 'Пользователь заблокирован');
  }

  Future<void> _changeRole(Map<String, dynamic> u) async {
    final current = '${u['role'] ?? 'user'}';
    final picked = await adminActionSheet(
      context,
      title: 'Роль пользователя',
      subtitle: '${u['name'] ?? ''} · ${u['email'] ?? ''}',
      actions: const [
        (value: 'user', label: 'Пользователь', icon: Icons.person_outline_rounded, destructive: false),
        (value: 'business', label: 'Бизнес', icon: Icons.storefront_outlined, destructive: false),
        (value: 'operator', label: 'Оператор поддержки', icon: Icons.support_agent_rounded, destructive: false),
        (value: 'admin', label: 'Администратор', icon: Icons.admin_panel_settings_outlined, destructive: false),
      ],
    );
    if (!mounted || picked == null || picked == current) return;
    await _patch(u, {'role': picked}, 'Роль: ${adminStatusLabel(picked)}');
  }

  Future<void> _openActions(Map<String, dynamic> u) async {
    final blocked = asBool(u['is_blocked']);
    final verified = asBool(u['verified']);
    final phoneVerified = asBool(u['phone_verified']);
    final id = '${u['id'] ?? ''}';
    final picked = await adminActionSheet(
      context,
      title: '${u['name'] ?? u['email'] ?? 'Пользователь'}',
      subtitle: 'Роль: ${adminStatusLabel('${u['role']}')}${blocked ? ' · заблокирован' : ''}',
      actions: [
        (value: 'role', label: 'Сменить роль', icon: Icons.badge_outlined, destructive: false),
        (value: 'block', label: blocked ? 'Разблокировать' : 'Заблокировать', icon: blocked ? Icons.lock_open_rounded : Icons.block_rounded, destructive: !blocked),
        (value: 'verify', label: verified ? 'Снять подтверждение e-mail' : 'Подтвердить e-mail', icon: Icons.mark_email_read_outlined, destructive: false),
        (value: 'phone', label: phoneVerified ? 'Снять подтверждение телефона' : 'Подтвердить телефон', icon: Icons.phone_android_rounded, destructive: false),
      ],
    );
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'role':
        await _changeRole(u);
      case 'block':
        await _toggleBlock(u);
      case 'verify':
        await _patch(u, {'verified': !verified}, verified ? 'Подтверждение e-mail снято' : 'E-mail подтверждён');
      case 'phone':
        await _patch(u, {'phone_verified': !phoneVerified}, phoneVerified ? 'Подтверждение телефона снято' : 'Телефон подтверждён');
      default:
        if (id.isEmpty) return;
    }
  }

  void _openDetails(Map<String, dynamic> u) {
    final c = context.oki;
    final blocked = asBool(u['is_blocked']);
    final verified = asBool(u['verified']);
    final phoneVerified = asBool(u['phone_verified']);
    final name = '${u['name'] ?? u['email'] ?? 'Пользователь'}';
    showAdminSheet(
      context,
      title: name,
      subtitle: '${u['email'] ?? ''}',
      children: [
        Row(
          children: [
            AdminAvatar(text: name),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OkiPill(label: adminStatusLabel('${u['role']}'), background: c.primaryContainer, foreground: c.onContainer),
                  OkiPill(
                    label: blocked ? 'Заблокирован' : 'Активен',
                    background: blocked ? c.errorBg : c.successBg,
                    foreground: blocked ? c.error : c.success,
                  ),
                  if (verified) OkiPill(label: 'E-mail подтверждён', background: c.successBg, foreground: c.success),
                  if (phoneVerified) OkiPill(label: 'Телефон подтверждён', background: c.successBg, foreground: c.success),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AdminDetailRow(label: 'ID', value: '${u['id'] ?? ''}', selectable: true),
        AdminDetailRow(label: 'E-mail', value: '${u['email'] ?? '—'}', selectable: true),
        AdminDetailRow(label: 'Телефон', value: '${u['phone'] ?? '—'}', selectable: true),
        if (nonEmpty(u['business_name']) != null) AdminDetailRow(label: 'Бизнес', value: '${u['business_name']}'),
        AdminDetailRow(label: 'Баланс', value: adminMoney(u['balance'])),
        AdminDetailRow(label: 'В холде', value: adminMoney(u['held_amount'])),
        AdminDetailRow(label: 'Рейтинг', value: asDouble(u['rating']).toStringAsFixed(1)),
        AdminDetailRow(label: 'Создан', value: adminDate(u['created_at'])),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  _toggleBlock(u);
                },
                icon: Icon(blocked ? Icons.lock_open_rounded : Icons.block_rounded, size: 17),
                label: Text(blocked ? 'Разблокировать' : 'Заблокировать'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  _openActions(u);
                },
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('Действия'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _body() {
    final c = context.oki;
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 8, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 76)],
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
            icon: Icons.people_outline_rounded,
            title: 'Пользователей нет',
            message: 'По этому запросу ничего не найдено.',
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
        final u = _items[i];
        final name = '${u['name'] ?? u['email'] ?? 'Пользователь'}';
        final blocked = asBool(u['is_blocked']);
        final verified = asBool(u['verified']);
        final subtitleParts = <String>[
          if (nonEmpty(u['email']) != null) '${u['email']}',
          if (nonEmpty(u['phone']) != null) '${u['phone']}',
          if (nonEmpty(u['business_name']) != null) '${u['business_name']}',
        ];
        return AdminTile(
          title: name,
          subtitle: subtitleParts.join(' · '),
          leading: AdminAvatar(text: name, icon: nonEmpty(u['business_name']) != null ? Icons.storefront_outlined : null),
          badges: [
            OkiPill(label: adminStatusLabel('${u['role']}'), background: c.primaryContainer, foreground: c.onContainer),
            if (blocked) OkiPill(label: 'Заблокирован', background: c.errorBg, foreground: c.error),
            if (verified) OkiPill(label: 'E-mail ✓', background: c.successBg, foreground: c.success),
            OkiPill(label: adminMoney(u['balance']), background: c.container, foreground: c.muted),
          ],
          footer: Text(
            'Создан: ${adminDate(u['created_at'])}',
            style: TextStyle(fontSize: 11.5, color: c.muted),
          ),
          onTap: () => _openDetails(u),
          trailing: IconButton(
            onPressed: () => _openActions(u),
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
      title: 'Пользователи',
      subtitle: _total > 0 ? 'Всего: $_total' : 'Управление доступом',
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
              hint: 'Имя, e-mail, телефон, бизнес…',
              onChanged: _onSearchChanged,
              onSubmitted: (_) {
                _debounce?.cancel();
                _load(reset: true);
              },
            ),
          ),
          AdminFilterRow(
            selected: _role,
            onSelect: (v) {
              if (_role == v) return;
              setState(() => _role = v);
              _load(reset: true);
            },
            options: const [
              ('all', 'Все'),
              ('user', 'Пользователи'),
              ('business', 'Бизнес'),
              ('operator', 'Операторы'),
              ('admin', 'Админы'),
            ],
          ),
          const SizedBox(height: 6),
          AdminFilterRow(
            selected: _blocked,
            onSelect: (v) {
              if (_blocked == v) return;
              setState(() => _blocked = v);
              _load(reset: true);
            },
            options: const [
              ('all', 'Любой статус'),
              ('active', 'Активные'),
              ('blocked', 'Заблокированные'),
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
