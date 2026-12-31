import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/api_client.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Мои подписки на поиск (`GET /saved-searches`): список, уведомления,
/// удаление и повторное применение сохранённых критериев.
class SavedSearchesPage extends StatefulWidget {
  const SavedSearchesPage({super.key});

  @override
  State<SavedSearchesPage> createState() => _SavedSearchesPageState();
}

class _SavedSearchesPageState extends State<SavedSearchesPage> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (!state.isLoggedIn) {
        Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': '/saved-searches'});
        return;
      }
      _load();
    });
  }

  Future<void> _load() async {
    final state = context.read<AppState>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await state.api.fetchSavedSearches();
      if (!mounted) return;
      setState(() => _items = rows);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Не удалось загрузить подписки');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> item, bool value) async {
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) return;
    final index = _items.indexWhere((x) => (x['id'] ?? '').toString() == id);
    if (index < 0) return;
    final previous = _items[index];
    setState(() => _items = [..._items]..[index] = {...previous, 'notify': value});
    try {
      await context.read<AppState>().api.updateSavedSearch(id, notify: value);
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = [..._items]..[index] = previous);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<bool> _confirmDelete(Map<String, dynamic> item) async {
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить подписку?'),
        content: const Text('Уведомления о новых объявлениях по этому поиску больше не будут приходить.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Удалить')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    try {
      await context.read<AppState>().api.deleteSavedSearch(id);
      return true;
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
      return false;
    }
  }

  void _removeLocal(String id) {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _items = _items.where((x) => (x['id'] ?? '').toString() != id).toList());
    showOkiToast(context, 'Подписка удалена');
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = (item['id'] ?? '').toString();
    if (await _confirmDelete(item)) _removeLocal(id);
  }

  void _open(Map<String, dynamic> item) {
    final state = context.read<AppState>();
    final raw = item['params'];
    final params = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final category = state.categoryById(params['categoryId']?.toString());
    Navigator.of(context).pushNamed('/search', arguments: {
      'query': params['q'] ?? '',
      'city': params['city'] ?? '',
      'categorySlug': category?.slug ?? '',
      'minPrice': params['priceMin']?.toString() ?? '',
      'maxPrice': params['priceMax']?.toString() ?? '',
    });
  }

  String _summary(Map<String, dynamic> item, AppState state) {
    final raw = item['params'];
    final p = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final parts = <String>[
      if ((p['q'] ?? '').toString().isNotEmpty) '«${p['q']}»',
      if (p['categoryId'] != null) state.categoryById(p['categoryId'].toString())?.name ?? '',
      if ((p['city'] ?? '').toString().isNotEmpty) (p['city'] ?? '').toString(),
      if (p['priceMin'] != null) 'от ${formatPrice(asDouble(p['priceMin']))}',
      if (p['priceMax'] != null) 'до ${formatPrice(asDouble(p['priceMax']))}',
    ].where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? 'Без условий' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();

    return AppShell(
      activePath: '/search',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Поиск', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                    const SizedBox(height: 4),
                    Text('Мои подписки', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushReplacementNamed('/search'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: c.low,
                  side: BorderSide(color: c.outline.withValues(alpha: 0.6)),
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('К поиску'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
            )
          else if (_error != null)
            OkiEmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Не удалось загрузить',
              message: _error!,
              actionLabel: 'Повторить',
              onAction: _load,
            )
          else if (_items.isEmpty)
            OkiEmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'Подписок пока нет',
              message: 'Сохраните поиск на экране объявлений — и получайте уведомления о новых подходящих товарах.',
              actionLabel: 'Перейти к поиску',
              onAction: () => Navigator.of(context).pushReplacementNamed('/search'),
            )
          else
            for (final item in _items) ...[
              Dismissible(
                key: ValueKey('saved-search-${item['id']}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _confirmDelete(item),
                onDismissed: (_) => _removeLocal((item['id'] ?? '').toString()),
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(
                    color: c.error,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Удалить',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.onPrimary),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.delete_outline_rounded, size: 20, color: c.onPrimary),
                    ],
                  ),
                ),
                child: OkiCard(
                  padding: const EdgeInsets.all(14),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _open(item),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (item['title'] ?? '').toString().isEmpty ? 'Поиск' : item['title'].toString(),
                                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.text),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _summary(item, state),
                                style: TextStyle(fontSize: 12.5, height: 1.4, color: c.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text('Уведомления', style: TextStyle(fontSize: 12.5, color: c.muted)),
                          const SizedBox(width: 4),
                          Switch.adaptive(
                            value: item['notify'] == true,
                            onChanged: (v) => _toggle(item, v),
                            activeTrackColor: c.primary,
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => _delete(item),
                            tooltip: 'Удалить подписку',
                            icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.error),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}
