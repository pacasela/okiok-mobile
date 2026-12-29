import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Автоответы чат-бота (`App.tsx` → `/auto-replies`, порт `AutoRepliesPage.tsx`):
/// список правил «триггер → ответ», добавление, включение/выключение, удаление.
class AutoRepliesPage extends StatefulWidget {
  const AutoRepliesPage({super.key});

  @override
  State<AutoRepliesPage> createState() => _AutoRepliesPageState();
}

class _AutoRepliesPageState extends State<AutoRepliesPage> {
  final _triggerCtrl = TextEditingController();
  final _responseCtrl = TextEditingController();
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  bool _saving = false;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!context.read<AppState>().isLoggedIn) {
        Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': '/auto-replies'});
        return;
      }
      _load();
    });
  }

  @override
  void dispose() {
    _triggerCtrl.dispose();
    _responseCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await context.read<AppState>().api.fetchAutoReplies();
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _add() async {
    final trigger = _triggerCtrl.text.trim();
    final response = _responseCtrl.text.trim();
    if (trigger.isEmpty || response.isEmpty) {
      showOkiToast(context, 'Заполните триггер и ответ', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final created = await context.read<AppState>().api.createAutoReply(trigger: trigger, response: response);
      if (!mounted) return;
      setState(() {
        if (created['id'] != null) _items = [..._items, created];
        _triggerCtrl.clear();
        _responseCtrl.clear();
        _saving = false;
      });
      showOkiToast(context, 'Автоответ добавлен');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _toggle(Map<String, dynamic> item) async {
    final id = '${item['id']}';
    if (id.isEmpty || _busyId != null) return;
    final active = item['is_active'] == true;
    setState(() => _busyId = id);
    try {
      final updated = await context.read<AppState>().api.updateAutoReply(id, {'is_active': !active});
      if (!mounted) return;
      setState(() {
        _items = [for (final x in _items) '${x['id']}' == id ? {...x, ...updated} : x];
        _busyId = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = null);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = '${item['id']}';
    if (id.isEmpty || _busyId != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить автоответ?'),
        content: Text('Правило «${item['trigger'] ?? ''}» будет удалено.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busyId = id);
    try {
      await context.read<AppState>().api.deleteAutoReply(id);
      if (!mounted) return;
      setState(() {
        _items = _items.where((x) => '${x['id']}' != id).toList();
        _busyId = null;
      });
      showOkiToast(context, 'Удалено');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = null);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return AppShell(
      activePath: '/dashboard',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Чат-бот', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                    const SizedBox(height: 4),
                    Text('Автоответы', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushReplacementNamed('/dashboard'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('В кабинет'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Настройте автоматические ответы на типовые вопросы покупателей. Когда сообщение содержит ваш триггер, продавец получит готовый ответ.',
            style: TextStyle(fontSize: 13, height: 1.45, color: c.muted),
          ),
          const SizedBox(height: 16),
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Новое правило', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
                const SizedBox(height: 12),
                OkiLabeledField(
                  label: 'Триггер (ключевое слово)',
                  child: TextField(
                    controller: _triggerCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(hintText: 'Например: доставка, оплата, размер'),
                  ),
                ),
                const SizedBox(height: 12),
                OkiLabeledField(
                  label: 'Ответ',
                  child: TextField(
                    controller: _responseCtrl,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(hintText: 'Текст автоматического ответа…'),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _saving ? null : _add,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  icon: _saving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.add_rounded, size: 18),
                  label: Text(_saving ? 'Сохраняем…' : 'Добавить'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_loading)
            for (var i = 0; i < 3; i++) ...[
              const Skeleton(height: 82, radius: 18),
              const SizedBox(height: 10),
            ]
          else if (_items.isEmpty)
            OkiEmptyState(
              icon: Icons.message_outlined,
              title: 'Пока нет автоответов',
              message: 'Добавьте первое правило в форме выше.',
            )
          else
            for (final item in _items) ...[
              OkiCard(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconButton(
                      onPressed: _busyId == null ? () => _toggle(item) : null,
                      tooltip: item['is_active'] == true ? 'Выключить' : 'Включить',
                      icon: Icon(
                        item['is_active'] == true ? Icons.toggle_on_rounded : Icons.toggle_off_rounded,
                        size: 30,
                        color: item['is_active'] == true ? c.success : c.muted,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text),
                              children: [
                                TextSpan(text: 'Триггер: ', style: TextStyle(color: c.primary)),
                                TextSpan(text: '${item['trigger'] ?? ''}'),
                              ],
                            ),
                          ),
                          if (('${item['response'] ?? ''}').trim().isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(
                              '${item['response']}',
                              style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _busyId == null ? () => _delete(item) : null,
                      tooltip: 'Удалить автоответ',
                      icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}
