import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/api_client.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';

const _ink900 = Color(0xFF111722);
const _cream = Color(0xFFFFF8E7);
const _cream70 = Color(0xB3FFF8E7);
const _cream50 = Color(0x80FFF8E7);
const _gold = Color(0xFFE8B84B);

/// Наборы эмодзи для пикера (без внешних зависимостей).
const List<(String, String, List<String>)> _emojiGroups = [
  (
    'smile',
    '😀',
    [
      '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '🙂', '🙃', '😉', '😊', '😇', '🥰', '😍', '🤩',
      '😘', '😗', '😚', '😙', '🥲', '😋', '😛', '😜', '🤪', '😝', '🤑', '🤗', '🤭', '🤫', '🤔', '🤐',
      '🤨', '😐', '😑', '😶', '😏', '😒', '🙄', '😬', '🤥', '😌', '😔', '😪', '🤤', '😴', '😷', '🤒',
      '🤕', '🤢', '🤮', '🥵', '🥶', '😵', '🤯', '🤠', '🥳', '🥸', '😎', '🤓', '🧐', '😕', '😟', '🙁',
      '😮', '😯', '😲', '😳', '🥺', '😦', '😧', '😨', '😰', '😥', '😢', '😭', '😱', '😖', '😣', '😞',
      '😓', '😩', '😫', '🥱', '😤', '😡', '😠', '🤬', '😈', '👿', '💀', '💩', '🤡', '👻', '👽', '🤖',
    ],
  ),
  (
    'gesture',
    '👍',
    [
      '👍', '👎', '👌', '🤌', '✌️', '🤞', '🤟', '🤘', '🤙', '👈', '👉', '👆', '👇', '☝️', '👋', '🤚',
      '🖐️', '✋', '🖖', '👏', '🙌', '🤲', '🤝', '🙏', '💪', '🦾', '✍️', '💅', '🤳', '💋', '👀', '👁️',
      '🧠', '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔', '❣️', '💕', '💞', '💓', '💗',
      '💖', '💘', '💝', '💯', '🔥', '✨', '⭐', '🌟', '💫', '⚡', '💥', '💢', '💤', '💨', '🎉', '🎊',
      '🎁', '🏆', '🥇', '🎯', '✅', '❌', '⚠️', '❓', '❗', '💬', '💭',
    ],
  ),
  (
    'shopping',
    '🛍️',
    [
      '🛍️', '🛒', '💳', '💵', '💸', '💰', '🪙', '🏷️', '📦', '🚚', '🛵', '🚗', '🏪', '🏬', '🏠', '🏢',
      '🔑', '🔧', '🔨', '🪛', '🔩', '⚙️', '🧰', '🧲', '🔌', '💡', '🔋', '📱', '💻', '⌚', '🎧', '📷',
      '🎮', '👕', '👖', '👗', '👔', '👠', '👟', '🧥', '👜', '🎒', '💄', '💍', '🧴', '🧸', '🪑', '🛋️',
      '🛏️', '🚿', '🪞', '🖼️', '🕯️', '🍀', '🌸', '🌹', '🌻', '🌞', '🌙', '⏰', '📅',
    ],
  ),
  (
    'food',
    '🍕',
    [
      '🍕', '🍔', '🍟', '🌭', '🥪', '🌮', '🌯', '🥗', '🍿', '🥐', '🥖', '🍞', '🧇', '🥞', '🍳', '🥓',
      '🍗', '🍖', '🍣', '🍱', '🍜', '🍝', '🍤', '🍚', '🍩', '🍪', '🎂', '🍰', '🧁', '🍫', '🍬', '🍭',
      '🍮', '🍦', '🍧', '☕', '🍵', '🧋', '🥤', '🧃', '🍺', '🍷', '🥂', '🍾',
    ],
  ),
];

/// Шторка комментариев шопса (`ShopCommentsSheet.tsx`).
///
/// Ветки «комментарий → ответы» (вложенность 1 уровень), ответ на ответ,
/// редактирование и удаление своих сообщений, жалоба на чужой комментарий,
/// эмодзи-пикер и переключатель «От имени компании» для владельца/модератора
/// магазинного шопса.
class ShopCommentsSheet extends StatefulWidget {
  const ShopCommentsSheet({
    super.key,
    required this.storyId,
    required this.isCompanyStory,
    required this.ownerName,
    this.ownerAvatar,
    this.canCommentAsCompany = false,
    this.initialCount = 0,
    this.onCountChange,
  });

  final String storyId;
  final bool isCompanyStory;
  final String ownerName;
  final String? ownerAvatar;
  final bool canCommentAsCompany;
  final int initialCount;
  final ValueChanged<int>? onCountChange;

  @override
  State<ShopCommentsSheet> createState() => _ShopCommentsSheetState();
}

class _ShopCommentsSheetState extends State<ShopCommentsSheet> {
  final TextEditingController _ctrl = TextEditingController();
  final TextEditingController _editCtrl = TextEditingController();

  List<Map<String, dynamic>> _replies = [];
  bool _loading = true;
  String? _loadError;
  bool _sending = false;
  String? _editingId;
  bool _savingEdit = false;
  String? _deletingId;
  String? _replyToId;
  String? _replyToName;
  bool _replyToCompany = false;
  bool _asCompany = false;
  String? _emojiFor; // 'main' | 'edit' | id комментария
  int _emojiGroup = 0;
  late int _count;

  String get _type => widget.isCompanyStory ? 'company' : 'user';

  bool get _canRepresentCompany => widget.isCompanyStory && widget.canCommentAsCompany;

  @override
  void initState() {
    super.initState();
    _count = widget.initialCount;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  void _setCount(int value) {
    final next = math.max(0, value);
    if (next == _count) return;
    setState(() => _count = next);
    widget.onCountChange?.call(next);
  }

  Future<void> _load() async {
    if (widget.storyId.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final rows = await context.read<AppState>().api.fetchStoryReplies(_type, widget.storyId);
      if (!mounted) return;
      setState(() {
        _replies = rows;
        _count = math.max(_count, rows.length);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = errorMessage(e);
        _loading = false;
      });
    }
  }

  int _timeOf(Map<String, dynamic> r) =>
      DateTime.tryParse('${r['created_at'] ?? ''}')?.millisecondsSinceEpoch ?? 0;

  String _nameOf(Map<String, dynamic> r, {bool forceCompany = false}) {
    final isCompany = forceCompany || r['company_id'] != null;
    if (isCompany) return nonEmpty(r['company_name']) ?? 'Магазин';
    return nonEmpty(r['user_name']) ?? nonEmpty(r['author_name']) ?? 'Пользователь';
  }

  String? _avatarOf(Map<String, dynamic> r) =>
      r['company_id'] != null ? nonEmpty(r['company_logo']) : nonEmpty(r['avatar']);

  List<Map<String, dynamic>> get _roots {
    final list = _replies.where((r) => r['parent_id'] == null).toList()..sort((a, b) => _timeOf(a).compareTo(_timeOf(b)));
    return list;
  }

  List<Map<String, dynamic>> _childrenOf(String rootId) =>
      (_replies.where((r) => '${r['parent_id'] ?? ''}' == rootId).toList()..sort((a, b) => _timeOf(a).compareTo(_timeOf(b))));

  void _insertEmoji(TextEditingController ctrl, String emoji) {
    final selection = ctrl.selection;
    final base = selection.isValid ? selection : TextSelection.collapsed(offset: ctrl.text.length);
    final next = ctrl.text.replaceRange(base.start, base.end, emoji);
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: (base.start + emoji.length).clamp(0, next.length)),
    );
  }

  void _startReply(Map<String, dynamic> r) {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      Navigator.of(context).pop();
      Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
      return;
    }
    // Вложенность 1 уровень: отвечаем в корень ветки, но подпись и
    // уведомление адресуем автору комментария, на который нажали.
    setState(() {
      _replyToId = '${r['parent_id'] ?? r['id']}';
      _replyToName = _nameOf(r);
      _replyToCompany = r['company_id'] != null;
      _editingId = null;
      _emojiFor = null;
    });
  }

  void _startEdit(Map<String, dynamic> r) {
    setState(() {
      _editingId = '${r['id']}';
      _editCtrl.text = '${r['message'] ?? ''}';
      _replyToId = null;
      _replyToName = null;
      _emojiFor = null;
    });
  }

  Future<void> _send() async {
    final state = context.read<AppState>();
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    if (!state.isLoggedIn) {
      Navigator.of(context).pop();
      Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await state.api.sendStoryReply(
        _type,
        widget.storyId,
        text,
        parentId: _replyToId,
        asCompany: _asCompany && _canRepresentCompany,
      );
      if (!mounted) return;
      final raw = res['reply'];
      if (raw is! Map) throw ApiException('Сервер не вернул комментарий');
      final created = Map<String, dynamic>.from(raw);
      _ctrl.clear();
      setState(() {
        _replies = [..._replies, created];
        _replyToId = null;
        _replyToName = null;
        _replyToCompany = false;
        _sending = false;
      });
      _setCount(_count + 1);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _saveEdit() async {
    final id = _editingId;
    final text = _editCtrl.text.trim();
    if (id == null || text.isEmpty || _savingEdit) return;
    setState(() => _savingEdit = true);
    try {
      final updated = await context.read<AppState>().api.updateStoryReply(_type, widget.storyId, id, text);
      if (!mounted) return;
      setState(() {
        _replies = _replies.map((r) => '${r['id']}' == id ? {...r, ...updated} : r).toList();
        _editingId = null;
        _savingEdit = false;
        _emojiFor = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingEdit = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final id = '${r['id'] ?? ''}';
    if (id.isEmpty || _deletingId != null) return;
    final kids = _childrenOf(id).length;
    final c = context.oki;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить комментарий?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
        content: Text(
          kids > 0 ? 'Ответы на него ($kids) тоже будут удалены.' : 'Комментарий будет удалён навсегда.',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: c.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: c.error, foregroundColor: Colors.white),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingId = id);
    try {
      final deleted = await context.read<AppState>().api.deleteStoryReply(_type, widget.storyId, id);
      if (!mounted) return;
      setState(() {
        _replies = _replies.where((x) => '${x['id']}' != id && '${x['parent_id'] ?? ''}' != id).toList();
        if (_editingId == id) _editingId = null;
        if (_replyToId == id) {
          _replyToId = null;
          _replyToName = null;
        }
        _deletingId = null;
      });
      _setCount(_count - deleted);
      showOkiToast(context, 'Комментарий удалён');
    } catch (e) {
      if (!mounted) return;
      setState(() => _deletingId = null);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _report(Map<String, dynamic> r) async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      showOkiToast(context, 'Войдите, чтобы отправить жалобу', error: true);
      return;
    }
    const reasons = ['Спам', 'Оскорбление', 'Мошенничество', 'Запрещённый контент', 'Другое'];
    var reason = reasons.first;
    final details = TextEditingController();
    final c = context.oki;
    final submit = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: c.surface,
          title: Text('Жалоба на комментарий', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Модератор проверит комментарий.', style: TextStyle(fontSize: 13, height: 1.45, color: c.muted)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in reasons)
                      ChoiceChip(
                        label: Text(item, style: const TextStyle(fontSize: 12)),
                        selected: reason == item,
                        onSelected: (_) => setDialog(() => reason = item),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: details,
                  maxLines: 3,
                  maxLength: 1000,
                  style: TextStyle(fontSize: 13.5, color: c.text),
                  decoration: const InputDecoration(hintText: 'Что именно нарушает правила? (необязательно)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Отправить')),
          ],
        ),
      ),
    );
    final detailsText = details.text.trim();
    details.dispose();
    if (submit != true || !mounted) return;
    try {
      await state.api.createComplaint(
        targetType: 'story_reply',
        targetId: '${r['id']}',
        reason: reason,
        details: detailsText.isEmpty ? null : detailsText,
      );
      if (!mounted) return;
      showOkiToast(context, 'Жалоба отправлена на рассмотрение');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final userId = state.user?.id ?? '';
    final roots = _roots;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 8, 14, 10 + MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999))),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _cream),
                      children: [
                        const TextSpan(text: 'Комментарии '),
                        TextSpan(text: '$_count', style: const TextStyle(fontWeight: FontWeight.w500, color: _cream50)),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  borderRadius: BorderRadius.circular(16),
                  child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 20, color: _cream70)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Flexible(
              child: _body(c, userId, roots),
            ),
            const SizedBox(height: 8),
            if (!state.isLoggedIn)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).pushNamed('/signin', arguments: {'next': '/shops'});
                  },
                  style: FilledButton.styleFrom(backgroundColor: Colors.white10, foregroundColor: _cream),
                  child: const Text('Войдите, чтобы комментировать'),
                ),
              )
            else
              _input(c, state, userId),
          ],
        ),
      ),
    );
  }

  Widget _body(OkiColors c, String userId, List<Map<String, dynamic>> roots) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: _cream70))),
      );
    }
    if (_loadError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            const Icon(Icons.error_outline_rounded, size: 28, color: _cream50),
            const SizedBox(height: 8),
            Text(_loadError!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.45, color: _cream50)),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('Повторить')),
          ],
        ),
      );
    }
    if (roots.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Text('Пока нет комментариев', style: TextStyle(fontSize: 13.5, color: _cream50)),
            SizedBox(height: 4),
            Text('Спросите продавца о товаре — он ответит здесь', style: TextStyle(fontSize: 11.5, color: _cream50)),
          ],
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: roots.length,
      itemBuilder: (context, index) {
        final root = roots[index];
        final kids = _childrenOf('${root['id']}');
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _replyRow(root, userId, nested: false),
              if (kids.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(left: 16, top: 8),
                  padding: const EdgeInsets.only(left: 10),
                  decoration: const BoxDecoration(border: Border(left: BorderSide(color: Colors.white12, width: 2))),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final kid in kids)
                        Padding(padding: const EdgeInsets.only(bottom: 10), child: _replyRow(kid, userId, nested: true)),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _replyRow(Map<String, dynamic> r, String userId, {required bool nested}) {
    final id = '${r['id'] ?? ''}';
    final mine = userId.isNotEmpty && '${r['user_id'] ?? ''}' == userId;
    final asShop = r['company_id'] != null;
    final name = _nameOf(r);
    final avatar = _avatarOf(r);
    final editing = _editingId == id;
    final size = nested ? 28.0 : 32.0;

    Widget avatarBox() {
      final content = avatar == null || avatar.isEmpty
          ? Center(child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: TextStyle(fontSize: nested ? 11 : 12, fontWeight: FontWeight.w700, color: _gold)))
          : OkiImage(url: avatar, fallbackColor: _ink900, icon: Icons.person_rounded, iconSize: 14);
      return ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: ColoredBox(color: _ink900, child: content),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        avatarBox(),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _cream70)),
                  if (asShop)
                    OkiPill(label: 'Магазин', icon: Icons.storefront_rounded, background: _gold.withValues(alpha: 0.16), foreground: _gold, fontSize: 9)
                  else if (mine)
                    OkiPill(label: 'Вы', background: _gold.withValues(alpha: 0.16), foreground: _gold, fontSize: 9),
                  if (nested && nonEmpty(r['reply_to_name']) != null)
                    Text('в ответ ${r['reply_to_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: _cream50)),
                ],
              ),
              const SizedBox(height: 3),
              if (editing) _editRow() else ...[
                Text('${r['message'] ?? ''}', style: const TextStyle(fontSize: 13.5, height: 1.4, color: Color(0xD9FFF8E7))),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 10,
                  runSpacing: 2,
                  children: [
                    if (userId.isNotEmpty)
                      _action(Icons.reply_rounded, 'Ответить', () => _startReply(r), key: ValueKey('comment-reply-$id')),
                    if (mine) ...[
                      _action(Icons.edit_outlined, 'Изменить', () => _startEdit(r), key: ValueKey('comment-edit-$id')),
                      _action(
                        Icons.delete_outline_rounded,
                        _deletingId == id ? 'Удаляем…' : 'Удалить',
                        _deletingId == id ? null : () => _delete(r),
                        key: ValueKey('comment-delete-$id'),
                      ),
                    ],
                    if (userId.isNotEmpty && !mine)
                      _action(Icons.flag_outlined, 'Пожаловаться', () => _report(r), key: ValueKey('comment-report-$id')),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _action(IconData icon, String label, VoidCallback? onTap, {Key? key}) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: _cream50),
            const SizedBox(width: 3),
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: _cream50)),
          ],
        ),
      ),
    );
  }

  Widget _editRow() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_emojiFor == 'edit') _emojiPicker((emoji) => _insertEmoji(_editCtrl, emoji)),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _editCtrl,
                autofocus: true,
                maxLength: 2000,
                maxLines: 3,
                minLines: 1,
                style: const TextStyle(fontSize: 13.5, color: _cream),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Изменить комментарий…',
                  hintStyle: const TextStyle(fontSize: 13.5, color: _cream50),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                onSubmitted: (_) => _saveEdit(),
              ),
            ),
            IconButton(
              onPressed: () => setState(() => _emojiFor = _emojiFor == 'edit' ? null : 'edit'),
              icon: const Icon(Icons.sentiment_satisfied_alt_rounded, size: 18, color: _cream70),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              onPressed: _savingEdit ? null : _saveEdit,
              icon: _savingEdit
                  ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: _gold))
                  : const Icon(Icons.check_rounded, size: 19, color: _gold),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              onPressed: () => setState(() {
                _editingId = null;
                _emojiFor = null;
              }),
              icon: const Icon(Icons.close_rounded, size: 18, color: _cream50),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ],
    );
  }

  Widget _input(OkiColors c, AppState state, String userId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_replyToId != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(999)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Ответ ${_replyToCompany ? 'магазину' : 'пользователю'} $_replyToName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: _cream70),
                  ),
                ),
                InkWell(
                  onTap: () => setState(() {
                    _replyToId = null;
                    _replyToName = null;
                    _replyToCompany = false;
                  }),
                  borderRadius: BorderRadius.circular(999),
                  child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.close_rounded, size: 13, color: _cream50)),
                ),
              ],
            ),
          ),
        if (_canRepresentCompany)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                key: const ValueKey('comment-as-company'),
                onTap: () => setState(() => _asCompany = !_asCompany),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: _asCompany ? _gold.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _asCompany ? _gold.withValues(alpha: 0.6) : Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: widget.ownerAvatar != null && widget.ownerAvatar!.isNotEmpty
                              ? OkiImage(url: widget.ownerAvatar, fallbackColor: _ink900, icon: Icons.storefront_rounded, iconSize: 10)
                              : const Icon(Icons.storefront_rounded, size: 11, color: _gold),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text('От имени компании', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _asCompany ? _gold : _cream70)),
                      const SizedBox(width: 6),
                      Container(
                        width: 24,
                        height: 14,
                        padding: const EdgeInsets.all(2),
                        alignment: _asCompany ? Alignment.centerRight : Alignment.centerLeft,
                        decoration: BoxDecoration(color: _asCompany ? _gold : Colors.white24, borderRadius: BorderRadius.circular(999)),
                        child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: _ink900, shape: BoxShape.circle)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_emojiFor == 'main') _emojiPicker((emoji) => _insertEmoji(_ctrl, emoji)),
        Row(
          children: [
            ClipOval(
              child: SizedBox(
                width: 32,
                height: 32,
                child: _asCompany && widget.ownerAvatar != null && widget.ownerAvatar!.isNotEmpty
                    ? OkiImage(url: widget.ownerAvatar, fallbackColor: _gold.withValues(alpha: 0.2), icon: Icons.storefront_rounded, iconSize: 14)
                    : ColoredBox(
                        color: _gold.withValues(alpha: 0.2),
                        child: Center(
                          child: Text(
                            (state.user?.name ?? 'Я').isEmpty ? 'Я' : (state.user?.name ?? 'Я')[0].toUpperCase(),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gold),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _asCompany ? _gold.withValues(alpha: 0.5) : Colors.white12),
                ),
                child: TextField(
                  controller: _ctrl,
                  maxLength: 2000,
                  style: const TextStyle(fontSize: 13.5, color: _cream),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: _asCompany
                        ? 'Ответить от имени компании…'
                        : _replyToName != null
                            ? 'Ответить $_replyToName…'
                            : 'Добавить комментарий…',
                    hintStyle: const TextStyle(fontSize: 13.5, color: _cream50),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    isDense: true,
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
            ),
            const SizedBox(width: 2),
            IconButton(
              key: const ValueKey('comment-emoji'),
              onPressed: () => setState(() => _emojiFor = _emojiFor == 'main' ? null : 'main'),
              icon: Icon(Icons.sentiment_satisfied_alt_rounded, size: 19, color: _emojiFor == 'main' ? _gold : _cream70),
              visualDensity: VisualDensity.compact,
            ),
            Material(
              color: _gold,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _sending ? null : _send,
                child: SizedBox(
                  width: 38,
                  height: 38,
                  child: _sending
                      ? const Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2, color: _ink900))
                      : const Icon(Icons.send_rounded, size: 17, color: _ink900),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _emojiPicker(ValueChanged<String> onPick) {
    final group = _emojiGroups[_emojiGroup];
    return Container(
      key: const ValueKey('emoji-picker'),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1019),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (var i = 0; i < _emojiGroups.length; i++)
                InkWell(
                  onTap: () => setState(() => _emojiGroup = i),
                  child: Container(
                    margin: const EdgeInsets.all(3),
                    width: 36,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _emojiGroup == i ? Colors.white.withValues(alpha: 0.12) : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_emojiGroups[i].$2, style: const TextStyle(fontSize: 15)),
                  ),
                ),
              const Spacer(),
              IconButton(
                onPressed: () => setState(() => _emojiFor = null),
                icon: const Icon(Icons.close_rounded, size: 15, color: _cream50),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          SizedBox(
            height: 150,
            child: GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8, mainAxisExtent: 34),
              itemCount: group.$3.length,
              itemBuilder: (context, i) {
                final emoji = group.$3[i];
                return InkWell(
                  onTap: () => onPick(emoji),
                  borderRadius: BorderRadius.circular(8),
                  child: Center(child: Text(emoji, style: const TextStyle(fontSize: 20))),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
