import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../core/formatters.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

/// Поддомены магазинов: очередь заявок, история решений, поиск,
/// детали заявки, одобрение и отклонение с причиной.
class AdminDomainsPage extends StatefulWidget {
  const AdminDomainsPage({super.key});

  @override
  State<AdminDomainsPage> createState() => _AdminDomainsPageState();
}

class _AdminDomainsPageState extends State<AdminDomainsPage> {
  static const int _pageSize = 20;

  final _searchCtrl = TextEditingController();
  final List<Map<String, dynamic>> _items = [];
  String _tab = 'pending';
  String _historyStatus = 'all';
  int _page = 1;
  int _total = 0;
  int _pages = 0;
  bool _loading = true;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      setState(() {
        _page = 1;
        _items.clear();
      });
      _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = _searchCtrl.text.trim();
      final api = context.read<AppState>().api;
      final res = _tab == 'pending'
          ? await api.fetchAdminDomainsPending(page: _page, limit: _pageSize, q: q.isEmpty ? null : q)
          : await api.fetchAdminDomainsHistory(
              page: _page,
              limit: _pageSize,
              status: _historyStatus == 'all' ? null : _historyStatus,
              q: q.isEmpty ? null : q,
            );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(ApiClient.asList(res['requests']));
        _total = asInt(res['total'], _items.length);
        _pages = asInt(res['pages']);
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

  void _setTab(String tab) {
    if (_tab == tab) return;
    setState(() {
      _tab = tab;
      _page = 1;
      _items.clear();
    });
    _load();
  }

  void _setPage(int page) {
    if (page < 1 || (_pages > 0 && page > _pages)) return;
    setState(() {
      _page = page;
      _items.clear();
    });
    _load();
  }

  String _domain(Map<String, dynamic> r) {
    final sub = nonEmpty(r['subdomain']) ?? nonEmpty(r['name']) ?? '';
    return sub.isEmpty ? 'Поддомен' : AppConfig.shopDomain(sub);
  }

  String _mode(dynamic mode) => '${mode ?? ''}' == 'buy' ? 'Покупка' : 'Аренда';

  Future<void> _openDetails(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    Map<String, dynamic>? data;
    String? failure;
    try {
      data = await context.read<AppState>().api.fetchAdminDomainDetail(id);
    } catch (e) {
      failure = errorMessage(e);
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (data == null) {
      showOkiToast(context, failure ?? 'Не удалось загрузить заявку', error: true);
      return;
    }
    final request = data['request'] is Map ? Map<String, dynamic>.from(data['request'] as Map) : item;
    final company = data['company'] is Map ? Map<String, dynamic>.from(data['company'] as Map) : <String, dynamic>{};
    final order = data['order'] is Map ? Map<String, dynamic>.from(data['order'] as Map) : <String, dynamic>{};
    final domain = data['domain'] is Map ? Map<String, dynamic>.from(data['domain'] as Map) : <String, dynamic>{};

    final c = context.oki;
    final status = '${request['status'] ?? item['status'] ?? ''}';
    final subdomain = nonEmpty(request['subdomain']) ?? nonEmpty(item['subdomain']) ?? '';
    final title = subdomain.isEmpty ? 'Заявка на поддомен' : AppConfig.shopDomain(subdomain);
    final rejectReason = nonEmpty(request['reject_reason']);
    final orderPrice = request['order_price'] ?? order['price'];

    showAdminSheet(
      context,
      title: title,
      subtitle: nonEmpty(company['name']) ?? nonEmpty(request['company_name']) ?? '',
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: status),
            OkiPill(label: _mode(request['mode']), background: c.container, foreground: c.text),
            if (nonEmpty(domain['subdomain']) != null)
              OkiPill(label: 'Активен: ${AppConfig.shopDomain('${domain['subdomain'] ?? ''}')}', background: c.successBg, foreground: c.success),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'Компания', value: nonEmpty(company['name']) ?? nonEmpty(request['company_name']) ?? '—'),
        AdminDetailRow(label: 'Владелец', value: nonEmpty(company['owner_name']) ?? nonEmpty(request['owner_name']) ?? '—'),
        if (nonEmpty(company['owner_email']) != null) AdminDetailRow(label: 'E-mail', value: '${company['owner_email']}', selectable: true),
        AdminDetailRow(label: 'Режим', value: _mode(request['mode'])),
        AdminDetailRow(label: 'Подана', value: adminDate(request['submitted_at'] ?? request['created_at'])),
        if (nonEmpty(request['reviewed_at']) != null) AdminDetailRow(label: 'Рассмотрена', value: adminDate(request['reviewed_at'])),
        if (nonEmpty(request['reviewed_by_name']) != null) AdminDetailRow(label: 'Проверил', value: '${request['reviewed_by_name']}'),
        if (orderPrice != null) AdminDetailRow(label: 'Стоимость', value: adminMoney(orderPrice)),
        if ((nonEmpty(order['service_name']) ?? nonEmpty(request['service_name'])) != null)
          AdminDetailRow(label: 'Услуга', value: nonEmpty(order['service_name']) ?? '${request['service_name']}'),
        if (nonEmpty(request['expires_at']) != null) AdminDetailRow(label: 'Действует до', value: adminDate(request['expires_at'])),
        AdminDetailRow(label: 'ID заявки', value: id, selectable: true),
        if (rejectReason != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.errorBg, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Причина отклонения', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.error)),
                const SizedBox(height: 4),
                Text(rejectReason, style: TextStyle(fontSize: 13, height: 1.4, color: c.text)),
              ],
            ),
          ),
        ],
        if (status == 'pending') ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _approve(id, title);
                  },
                  icon: const Icon(Icons.link_rounded, size: 17),
                  label: const Text('Одобрить'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _reject(id, title);
                  },
                  icon: Icon(Icons.close_rounded, size: 17, color: c.error),
                  label: Text('Отклонить', style: TextStyle(color: c.error)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    side: BorderSide(color: c.error.withValues(alpha: 0.5)),
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        AdminWebLinkButton(section: 'domains'),
      ],
    );
  }

  Future<void> _approve(String id, String title) async {
    final api = context.read<AppState>().api;
    final ok = await adminConfirm(
      context,
      title: 'Одобрить заявку?',
      message: 'Адрес $title будет подключён к магазину.',
      confirmLabel: 'Одобрить',
    );
    if (!ok) return;
    try {
      final res = await api.approveAdminDomain(id);
      if (!mounted) return;
      final tls = res['tls'] is Map ? Map<String, dynamic>.from(res['tls'] as Map) : null;
      if (tls != null && tls['ok'] == false) {
        showOkiToast(context, 'Заявка одобрена. SSL-сертификат выпускается — адрес заработает в течение пары минут');
      } else {
        showOkiToast(context, 'Адрес подключён');
      }
      _load();
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _reject(String id, String title) async {
    final api = context.read<AppState>().api;
    final reason = await adminAskText(
      context,
      title: 'Отклонить заявку',
      message: 'Заявка «$title». Владелец увидит причину и сможет отправить заявку повторно.',
      hint: 'Например: имя занято брендом другой компании',
      confirmLabel: 'Отклонить',
      required: true,
      destructive: true,
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await api.rejectAdminDomain(id, reason.trim());
      if (!mounted) return;
      showOkiToast(context, 'Заявка отклонена');
      _load();
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Widget _body() {
    final c = context.oki;
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 24),
        children: const [AdminSkeletonList(count: 4, height: 94)],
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
            icon: Icons.language_rounded,
            title: _tab == 'pending' ? 'Новых заявок нет' : 'История пуста',
            message: _tab == 'pending' ? 'Заявки на поддомены появятся здесь.' : 'Решения по заявкам будут здесь.',
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 10, OkiMetrics.pagePadding, 28),
      children: [
        for (final item in _items) ...[
          AdminTile(
            title: _domain(item),
            subtitle: [
              if (nonEmpty(item['company_name']) != null) '${item['company_name']}',
              if (nonEmpty(item['owner_name']) != null) '${item['owner_name']}',
              if (nonEmpty(item['owner_email']) != null) '${item['owner_email']}',
            ].join(' · '),
            leading: AdminAvatar(text: _domain(item), icon: Icons.language_rounded),
            badges: [
              AdminStatusPill(status: '${item['status'] ?? ''}'),
              OkiPill(label: _mode(item['mode']), background: c.container, foreground: c.text),
              if (item['order_price'] != null)
                OkiPill(label: adminMoney(item['order_price']), background: c.primaryContainer, foreground: c.onContainer),
            ],
            footer: Text(
              'Подана: ${adminDate(item['submitted_at'] ?? item['created_at'])}',
              style: TextStyle(fontSize: 11.5, color: c.muted),
            ),
            onTap: () => _openDetails(item),
          ),
          const SizedBox(height: 9),
        ],
        if (_pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _page > 1 ? () => _setPage(_page - 1) : null,
                    child: const Text('Назад'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text('$_page / $_pages', style: TextStyle(fontSize: 12.5, color: c.muted)),
                ),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _page < _pages ? () => _setPage(_page + 1) : null,
                    child: const Text('Далее'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiSubPage(
      title: 'Домены магазинов',
      subtitle: _total > 0
          ? 'Заявок: $_total'
          : (AppConfig.rootDomain.isEmpty ? 'Поддомены магазинов' : 'Поддомены ${AppConfig.rootDomain}'),
      actions: [
        IconButton(
          onPressed: _load,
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
              hint: 'Поддомен, компания или владелец',
              onChanged: _onSearchChanged,
              onSubmitted: (_) {
                _debounce?.cancel();
                setState(() {
                  _page = 1;
                  _items.clear();
                });
                _load();
              },
            ),
          ),
          AdminFilterRow(
            selected: _tab,
            onSelect: _setTab,
            options: const [('pending', 'Очередь'), ('history', 'История')],
          ),
          if (_tab == 'history') ...[
            const SizedBox(height: 6),
            AdminFilterRow(
              selected: _historyStatus,
              onSelect: (v) {
                if (_historyStatus == v) return;
                setState(() {
                  _historyStatus = v;
                  _page = 1;
                  _items.clear();
                });
                _load();
              },
              options: const [('all', 'Все'), ('approved', 'Одобрены'), ('rejected', 'Отклонены')],
            ),
          ],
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
