import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

/// Верификация компаний: очередь заявок и история решений, просмотр
/// документов, одобрение и отклонение с причиной.
class AdminVerificationPage extends StatefulWidget {
  const AdminVerificationPage({super.key});

  @override
  State<AdminVerificationPage> createState() => _AdminVerificationPageState();
}

class _AdminVerificationPageState extends State<AdminVerificationPage> {
  static const int _pageSize = 20;

  final List<Map<String, dynamic>> _items = [];
  String _tab = 'pending';
  String _historyStatus = 'all';
  int _page = 1;
  int _total = 0;
  int _pages = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<AppState>().api;
      final res = _tab == 'pending'
          ? await api.fetchAdminVerificationPending(page: _page, limit: _pageSize)
          : await api.fetchAdminVerificationHistory(
              page: _page,
              limit: _pageSize,
              status: _historyStatus == 'all' ? null : _historyStatus,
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

  Future<void> _openDetails(Map<String, dynamic> item) async {
    final companyId = '${item['company_id'] ?? ''}';
    if (companyId.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    Map<String, dynamic>? data;
    String? failure;
    try {
      data = await context.read<AppState>().api.fetchAdminVerificationDetail(companyId);
    } catch (e) {
      failure = errorMessage(e);
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (data == null) {
      showOkiToast(context, failure ?? 'Не удалось загрузить заявку', error: true);
      return;
    }
    final company = data['company'] is Map ? Map<String, dynamic>.from(data['company'] as Map) : <String, dynamic>{};
    final requests = (data['requests'] is List ? data['requests'] as List : const [])
        .whereType<Map>()
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
    Map<String, dynamic> request = requests.firstWhere(
      (r) => '${r['status']}' == 'pending',
      orElse: () => requests.isNotEmpty ? requests.first : <String, dynamic>{},
    );
    if (request.isEmpty) request = item;

    final c = context.oki;
    final status = '${request['status'] ?? item['status'] ?? ''}';
    final companyName = nonEmpty(company['name']) ?? nonEmpty(request['company_name']) ?? 'Компания';
    final documents = (request['documents'] is List ? request['documents'] as List : const [])
        .map((d) => d.toString())
        .where((d) => d.trim().isNotEmpty)
        .toList();
    final reason = nonEmpty(request['reason']) ?? nonEmpty(request['rejection_reason']) ?? nonEmpty(request['reject_reason']);

    showAdminSheet(
      context,
      title: companyName,
      subtitle: nonEmpty(request['owner_name']) ?? nonEmpty(company['owner_name']) ?? nonEmpty(request['owner_email']) ?? '',
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AdminStatusPill(status: status),
            OkiPill(
              label: 'Документов: ${documents.length}',
              background: c.container,
              foreground: c.text,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AdminDetailRow(label: 'ИНН', value: '${request['inn'] ?? company['inn'] ?? '—'}', selectable: true),
        AdminDetailRow(label: 'ОГРН', value: '${request['ogrn'] ?? company['ogrn'] ?? '—'}', selectable: true),
        AdminDetailRow(label: 'КПП', value: '${request['kpp'] ?? '—'}', selectable: true),
        AdminDetailRow(label: 'Сайт', value: '${request['website'] ?? company['website'] ?? '—'}', selectable: true),
        AdminDetailRow(label: 'Юр. адрес', value: '${request['legal_address'] ?? company['address'] ?? '—'}'),
        AdminDetailRow(label: 'Контакт', value: '${request['contact_person'] ?? '—'}'),
        AdminDetailRow(label: 'Владелец', value: nonEmpty(company['owner_name']) ?? nonEmpty(request['owner_name']) ?? '—'),
        if (nonEmpty(company['owner_email']) != null) AdminDetailRow(label: 'E-mail', value: '${company['owner_email']}', selectable: true),
        AdminDetailRow(label: 'Статус компании', value: '${company['status'] ?? request['company_status'] ?? '—'}'),
        AdminDetailRow(label: 'Подана', value: adminDate(request['submitted_at'] ?? request['created_at'])),
        if (nonEmpty(request['reviewed_at']) != null) AdminDetailRow(label: 'Рассмотрена', value: adminDate(request['reviewed_at'])),
        if (nonEmpty(request['reviewed_by_name']) != null) AdminDetailRow(label: 'Проверил', value: '${request['reviewed_by_name']}'),
        if (documents.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Документы', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.muted)),
          const SizedBox(height: 6),
          for (var i = 0; i < documents.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OutlinedButton.icon(
                onPressed: () => _openDocument(documents[i]),
                icon: const Icon(Icons.description_outlined, size: 17),
                label: Text('Документ ${i + 1}', overflow: TextOverflow.ellipsis),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
              ),
            ),
        ] else ...[
          const SizedBox(height: 4),
          Text('Документы не приложены', style: TextStyle(fontSize: 12.5, color: c.muted)),
        ],
        if (reason != null) ...[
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
                Text(reason, style: TextStyle(fontSize: 13, height: 1.4, color: c.text)),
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
                    _approve(companyId, companyName);
                  },
                  icon: const Icon(Icons.verified_outlined, size: 17),
                  label: const Text('Одобрить'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _reject(companyId, companyName);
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
        AdminWebLinkButton(section: 'verification'),
      ],
    );
  }

  Future<void> _openDocument(String raw) async {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      showOkiToast(context, 'Некорректная ссылка на документ', error: true);
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) showOkiToast(context, 'Не удалось открыть документ', error: true);
    } catch (_) {
      if (mounted) showOkiToast(context, 'Не удалось открыть документ', error: true);
    }
  }

  Future<void> _approve(String companyId, String companyName) async {
    final api = context.read<AppState>().api;
    final ok = await adminConfirm(
      context,
      title: 'Одобрить верификацию?',
      message: '«$companyName» получит статус проверенной компании.',
      confirmLabel: 'Одобрить',
    );
    if (!ok) return;
    try {
      await api.approveAdminVerification(companyId);
      if (!mounted) return;
      showOkiToast(context, 'Компания верифицирована');
      _load();
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _reject(String companyId, String companyName) async {
    final api = context.read<AppState>().api;
    final reason = await adminAskText(
      context,
      title: 'Отклонить верификацию',
      message: 'Компания «$companyName». Владелец увидит причину и сможет отправить заявку повторно.',
      hint: 'Например: не совпадают реквизиты, нечитаемый документ',
      confirmLabel: 'Отклонить',
      required: true,
      destructive: true,
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await api.rejectAdminVerification(companyId, reason.trim());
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
            icon: Icons.verified_outlined,
            title: _tab == 'pending' ? 'Новых заявок нет' : 'История пуста',
            message: _tab == 'pending'
                ? 'Компании на проверке появятся здесь.'
                : 'Решения по заявкам будут здесь.',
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
            title: nonEmpty(item['company_name']) ?? 'Компания',
            subtitle: [
              if (nonEmpty(item['owner_name']) != null) '${item['owner_name']}',
              if (nonEmpty(item['owner_email']) != null) '${item['owner_email']}',
            ].join(' · '),
            leading: AdminAvatar(
              text: nonEmpty(item['company_name']) ?? 'Компания',
              icon: Icons.storefront_outlined,
            ),
            badges: [
              AdminStatusPill(status: '${item['status'] ?? ''}'),
              if (asBool(item['has_fast_track'])) OkiPill(label: 'Быстрая проверка', background: c.primaryContainer, foreground: c.onContainer),
              if (nonEmpty(item['inn']) != null) OkiPill(label: 'ИНН ${item['inn']}', background: c.container, foreground: c.muted),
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
      title: 'Проверка компаний',
      subtitle: _total > 0 ? 'Заявок: $_total' : 'Верификация',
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
