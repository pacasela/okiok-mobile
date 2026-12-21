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

/// Компании: модерация ожидающих (`onlyPending = true`) или все компании.
class AdminCompaniesPage extends StatefulWidget {
  const AdminCompaniesPage({super.key, this.onlyPending = false});

  final bool onlyPending;

  @override
  State<AdminCompaniesPage> createState() => _AdminCompaniesPageState();
}

class _AdminCompaniesPageState extends State<AdminCompaniesPage> {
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
    if (widget.onlyPending) {
      if (reset) {
        setState(() {
          _loading = true;
          _error = null;
        });
      }
      try {
        final rows = await api.fetchAdminPendingCompanies();
        if (!mounted) return;
        setState(() {
          _items
            ..clear()
            ..addAll(rows);
          _total = _items.length;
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
      return;
    }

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
      final res = await api.fetchAdminCompanies(
        status: _status == 'all' ? null : _status,
        q: q.isEmpty ? null : q,
        limit: 30,
        offset: reset ? 0 : _items.length,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(ApiClient.asList(res['companies']));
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

  void _replaceLocal(String id, Map<String, dynamic> patch) {
    final idx = _items.indexWhere((x) => '${x['id']}' == id);
    if (idx < 0) return;
    final next = {..._items[idx], ...patch};
    if (widget.onlyPending) {
      final status = '${next['status'] ?? ''}';
      if (status != 'pending') {
        _items.removeAt(idx);
        _total = _items.length;
        return;
      }
    } else if (_status != 'all' && '${next['status'] ?? ''}' != _status) {
      _items.removeAt(idx);
      if (_total > 0) _total--;
      return;
    }
    _items[idx] = next;
  }

  Future<void> _patch(Map<String, dynamic> company, Map<String, dynamic> payload, String toast) async {
    final id = '${company['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.updateAdminCompany(id, payload);
      if (!mounted) return;
      setState(() => _replaceLocal(id, {...payload, ...updated}));
      showOkiToast(context, toast);
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _approve(Map<String, dynamic> c) async {
    await _patch(c, {'status': 'active', 'is_active': true}, 'Компания активирована');
  }

  Future<void> _reject(Map<String, dynamic> c) async {
    final ok = await adminConfirm(
      context,
      title: 'Отклонить компанию?',
      message: '«${c['name'] ?? ''}» будет переведена в статус «Отклонено» и отключена.',
      confirmLabel: 'Отклонить',
      destructive: true,
    );
    if (!ok) return;
    await _patch(c, {'status': 'rejected', 'is_active': false}, 'Компания отклонена');
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    final id = '${c['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    final ok = await adminConfirm(
      context,
      title: 'Удалить компанию?',
      message: '«${c['name'] ?? ''}» будет удалена. Объявления и товары компании могут остаться без продавца.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok) return;
    try {
      await api.deleteAdminCompany(id);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((x) => '${x['id']}' == id);
        if (_total > 0) _total--;
      });
      showOkiToast(context, 'Компания удалена');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _openEdit(Map<String, dynamic> company) async {
    final id = '${company['id'] ?? ''}';
    if (id.isEmpty) return;
    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CompanyEditSheet(company: company),
    );
    if (!mounted || saved == null || saved.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.updateAdminCompany(id, saved);
      if (!mounted) return;
      setState(() => _replaceLocal(id, {...saved, ...updated}));
      showOkiToast(context, 'Данные компании сохранены');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _openActions(Map<String, dynamic> c) async {
    final status = '${c['status'] ?? ''}';
    final active = asBool(c['is_active']);
    final rec = asBool(c['is_recommended']);
    final picked = await adminActionSheet(
      context,
      title: '${c['name'] ?? 'Компания'}',
      subtitle: '${adminStatusLabel(status)}${active ? '' : ' · отключена'}',
      actions: [
        if (status != 'active' || !active)
          (value: 'approve', label: 'Одобрить и активировать', icon: Icons.check_circle_outline_rounded, destructive: false),
        if (status != 'rejected')
          (value: 'reject', label: 'Отклонить компанию', icon: Icons.close_rounded, destructive: true),
        if (active)
          (value: 'deactivate', label: 'Отключить (скрыть)', icon: Icons.visibility_off_outlined, destructive: false),
        if (!active) (value: 'activate', label: 'Включить', icon: Icons.visibility_outlined, destructive: false),
        (value: 'recommend', label: rec ? 'Убрать из рекомендуемых' : 'Рекомендовать', icon: Icons.star_outline_rounded, destructive: false),
        (value: 'edit', label: 'Редактировать данные', icon: Icons.edit_outlined, destructive: false),
        (value: 'delete', label: 'Удалить компанию', icon: Icons.delete_outline_rounded, destructive: true),
      ],
    );
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'approve':
        await _approve(c);
      case 'reject':
        await _reject(c);
      case 'deactivate':
        await _patch(c, {'is_active': false}, 'Компания отключена');
      case 'activate':
        await _patch(c, {'is_active': true}, 'Компания включена');
      case 'recommend':
        await _patch(c, {'is_recommended': !rec}, rec ? 'Рекомендация снята' : 'Компания рекомендована');
      case 'edit':
        await _openEdit(c);
      case 'delete':
        await _delete(c);
    }
  }

  void _openDetails(Map<String, dynamic> c) {
    final c0 = context.oki;
    final logo = nonEmpty(c['logo']);
    final verified = asBool(c['is_verified']) || '${c['verification_status'] ?? ''}' == 'approved';
    showAdminSheet(
      context,
      title: '${c['name'] ?? 'Компания'}',
      subtitle: nonEmpty(c['owner_name']) != null ? 'Владелец: ${c['owner_name']}' : null,
      children: [
        if (logo != null) ...[
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(width: 92, height: 92, child: OkiImage(url: logo, icon: Icons.storefront_outlined, iconSize: 34)),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: '${c['status'] ?? ''}'),
            OkiPill(
              label: asBool(c['is_active']) ? 'Активна' : 'Отключена',
              background: asBool(c['is_active']) ? c0.successBg : c0.errorBg,
              foreground: asBool(c['is_active']) ? c0.success : c0.error,
            ),
            if (verified) OkiPill(label: 'Проверена', background: c0.primaryContainer, foreground: c0.onContainer),
            if (asBool(c['is_recommended'])) OkiPill(label: 'Рекомендуем', background: c0.primaryContainer, foreground: c0.onContainer),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Владелец', value: nonEmpty(c['owner_name']) ?? '—'),
        AdminDetailRow(label: 'ИНН', value: nonEmpty(c['inn']) ?? '—', selectable: true),
        AdminDetailRow(label: 'Телефон', value: nonEmpty(c['phone']) ?? '—', selectable: true),
        AdminDetailRow(label: 'E-mail', value: nonEmpty(c['email']) ?? '—', selectable: true),
        AdminDetailRow(label: 'Сайт', value: nonEmpty(c['website']) ?? '—', selectable: true),
        AdminDetailRow(label: 'Адрес', value: nonEmpty(c['address']) ?? '—'),
        AdminDetailRow(label: 'Товаров/услуг', value: '${asInt(c['listings_count'])}'),
        AdminDetailRow(label: 'Создана', value: adminDate(c['created_at'])),
        if (nonEmpty(c['description']) != null) ...[
          const SizedBox(height: 6),
          Text('Описание', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c0.muted)),
          const SizedBox(height: 5),
          Text('${c['description']}', style: TextStyle(fontSize: 13.5, height: 1.45, color: c0.text)),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            if ('${c['status']}' != 'active' || !asBool(c['is_active']))
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _approve(c);
                  },
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text('Одобрить'),
                ),
              ),
            if ('${c['status']}' != 'active' || !asBool(c['is_active'])) const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  _openActions(c);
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
    final c = context.oki;
    var visible = _items;
    if (widget.onlyPending) {
      final q = _searchCtrl.text.trim().toLowerCase();
      if (q.isNotEmpty) {
        visible = _items.where((x) => '${x['name'] ?? ''}'.toLowerCase().contains(q) || '${x['owner_name'] ?? ''}'.toLowerCase().contains(q) || '${x['inn'] ?? ''}'.toLowerCase().contains(q)).toList();
      }
    }
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 8, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 92)],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8),
        children: [AdminErrorView(message: _error!, onRetry: () => _load(reset: true))],
      );
    }
    if (visible.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          OkiEmptyState(
            icon: Icons.storefront_outlined,
            title: widget.onlyPending ? 'Нет компаний на модерации' : 'Компаний нет',
            message: widget.onlyPending ? 'Новые заявки появятся здесь.' : 'В этом фильтре пока ничего нет.',
          ),
        ],
      );
    }
    final loadMore = !widget.onlyPending && _items.length < _total;
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 8, OkiMetrics.pagePadding, 28),
      itemCount: visible.length + (loadMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (_, i) {
        if (i >= visible.length) {
          return AdminLoadMoreButton(loading: _loadingMore, onPressed: () => _load());
        }
        final company = visible[i];
        final logo = nonEmpty(company['logo']);
        final verified = asBool(company['is_verified']) || '${company['verification_status'] ?? ''}' == 'approved';
        final subtitleParts = <String>[
          if (nonEmpty(company['owner_name']) != null) '${company['owner_name']}',
          if (nonEmpty(company['address']) != null) '${company['address']}',
          if (nonEmpty(company['inn']) != null) 'ИНН ${company['inn']}',
        ];
        return AdminTile(
          title: '${company['name'] ?? 'Без названия'}',
          subtitle: subtitleParts.isEmpty ? null : subtitleParts.join(' · '),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 48,
              height: 48,
              child: OkiImage(url: logo, icon: Icons.storefront_outlined, iconSize: 22),
            ),
          ),
          badges: [
            AdminStatusPill(status: '${company['status'] ?? ''}'),
            if (!asBool(company['is_active']))
              OkiPill(label: 'Отключена', background: c.errorBg, foreground: c.error),
            if (verified) OkiPill(label: 'Проверена', background: c.primaryContainer, foreground: c.onContainer),
            if (asBool(company['is_recommended']))
              OkiPill(label: 'Рекомендуем', background: c.primaryContainer, foreground: c.onContainer),
          ],
          onTap: () => _openDetails(company),
          trailing: IconButton(
            onPressed: () => _openActions(company),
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
      title: widget.onlyPending ? 'Модерация компаний' : 'Компании',
      subtitle: widget.onlyPending
          ? (_total > 0 ? 'Ожидают: $_total' : 'Заявки на публикацию')
          : (_total > 0 ? 'Всего: $_total' : 'Управление компаниями'),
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
              hint: 'Поиск по названию, владельцу, ИНН…',
              onChanged: (v) {
                if (widget.onlyPending) {
                  setState(() {});
                } else {
                  _onSearchChanged(v);
                }
              },
              onSubmitted: (_) {
                _debounce?.cancel();
                _load(reset: true);
              },
            ),
          ),
          if (!widget.onlyPending) ...[
            AdminFilterRow(
              selected: _status,
              onSelect: (v) {
                if (_status == v) return;
                setState(() => _status = v);
                _load(reset: true);
              },
              options: const [
                ('all', 'Все'),
                ('pending', 'На модерации'),
                ('active', 'Активные'),
                ('rejected', 'Отклонённые'),
              ],
            ),
            const SizedBox(height: 4),
          ],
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

/// Форма редактирования компании в нижней шторке.
class _CompanyEditSheet extends StatefulWidget {
  const _CompanyEditSheet({required this.company});

  final Map<String, dynamic> company;

  @override
  State<_CompanyEditSheet> createState() => _CompanyEditSheetState();
}

class _CompanyEditSheetState extends State<_CompanyEditSheet> {
  late final _name = TextEditingController(text: '${widget.company['name'] ?? ''}');
  late final _inn = TextEditingController(text: '${widget.company['inn'] ?? ''}');
  late final _phone = TextEditingController(text: '${widget.company['phone'] ?? ''}');
  late final _email = TextEditingController(text: '${widget.company['email'] ?? ''}');
  late final _website = TextEditingController(text: '${widget.company['website'] ?? ''}');
  late final _address = TextEditingController(text: '${widget.company['address'] ?? ''}');
  late final _description = TextEditingController(text: '${widget.company['description'] ?? ''}');

  @override
  void dispose() {
    for (final c in [_name, _inn, _phone, _email, _website, _address, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    Widget field(String label, TextEditingController ctrl, {int maxLines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OkiLabeledField(
            label: label,
            optional: true,
            child: TextField(
              controller: ctrl,
              minLines: 1,
              maxLines: maxLines,
              style: TextStyle(fontSize: 14, color: c.text),
              decoration: const InputDecoration(isDense: true),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 10, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Редактировать компанию', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded, color: c.muted),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                    child: Column(
                      children: [
                        field('Название', _name),
                        field('ИНН / ОГРН', _inn),
                        field('Телефон', _phone),
                        field('E-mail', _email),
                        field('Сайт', _website),
                        field('Адрес', _address),
                        field('Описание', _description, maxLines: 4),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                    onPressed: () {
                      final name = _name.text.trim();
                      if (name.isEmpty) {
                        showOkiToast(context, 'Название не может быть пустым', error: true);
                        return;
                      }
                      Navigator.of(context).pop(<String, dynamic>{
                        'name': name,
                        'inn': _inn.text.trim(),
                        'phone': _phone.text.trim(),
                        'email': _email.text.trim(),
                        'website': _website.text.trim(),
                        'address': _address.text.trim(),
                        'description': _description.text.trim(),
                      });
                    },
                    child: const Text('Сохранить'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
