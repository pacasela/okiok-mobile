import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/image_upload.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Отдельная переписка — перенос `ChatPage.tsx` (мобильная вёрстка):
/// шапка с собеседником, контекст объявления, история пузырями,
/// предупреждение о безопасности и поле ввода с отправкой.
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.conversationId,
    this.conversation,
    this.isSupport = false,
    this.titleOverride,
    this.subtitleOverride,
    this.showQuickReplies = true,
    this.onSent,
  });

  final String conversationId;
  final Conversation? conversation;
  final bool isSupport;

  /// Свой заголовок/подзаголовок (например, тема обращения в админке).
  final String? titleOverride;
  final String? subtitleOverride;

  /// Показывать быстрые ответы покупателя (в админке не нужны).
  final bool showQuickReplies;

  /// Вызывается после успешной отправки сообщения (для обновления списка).
  final VoidCallback? onSent;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _sending = false;
  bool _safetyVisible = true;
  bool _loaded = false;
  bool _didInit = false;
  XFile? _attachment;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    if (_didInit) return;
    _didInit = true;
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      Navigator.of(context).pushReplacementNamed('/signin');
      return;
    }
    // Отмечаем прочитанным именно этот диалог (раньше условие смотрело на
    // общий счётчик и могло отметить чужой непрочитанный или пропустить свой).
    state.markConversationRead(widget.conversationId);
    await state.loadMessages(widget.conversationId);
    if (!mounted) return;
    setState(() => _loaded = true);
    _scrollToBottom();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _pickAttachment() async {
    try {
      final f = await pickGalleryImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
      if (f != null && mounted) setState(() => _attachment = f);
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
    }
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    final attachment = _attachment;
    if ((text.isEmpty && attachment == null) || _sending) return;
    final state = context.read<AppState>();
    setState(() => _sending = true);
    try {
      List<int>? bytes;
      String? name;
      String? mime;
      if (attachment != null) {
        bytes = await attachment.readAsBytes();
        name = attachment.name.isNotEmpty ? attachment.name : 'image.jpg';
        mime = mimeTypeForFile(name);
      }
      await state.sendMessage(
            widget.conversationId,
            text,
            fileBytes: bytes,
            fileName: name,
            fileMime: mime,
          );
      if (!mounted) return;
      _ctrl.clear();
      setState(() {
        _attachment = null;
        _sending = false;
      });
      widget.onSent?.call();
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _quick(String text) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await context.read<AppState>().sendMessage(widget.conversationId, text);
      if (!mounted) return;
      setState(() => _sending = false);
      widget.onSent?.call();
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final conv = widget.conversation ?? state.conversationById(widget.conversationId);
    final messages = state.messagesOf(widget.conversationId);
    final title = (widget.titleOverride ?? '').trim().isNotEmpty
        ? widget.titleOverride!.trim()
        : (widget.isSupport ? 'Техподдержка' : (conv?.title ?? 'Собеседник'));
    final subtitle = (widget.subtitleOverride ?? '').trim().isNotEmpty
        ? widget.subtitleOverride!.trim()
        : (conv?.listingTitle ?? (conv?.isSupport ?? widget.isSupport ? 'Поддержка OkiOk' : 'Личные сообщения'));

    return OkiSubPage(
      title: title,
      subtitle: subtitle,
      showBottomNav: false,
      bottomBar: _compose(c, state),
      child: Column(
        children: [
          if ((conv?.listingTitle ?? '').isNotEmpty && !(conv?.isSupport ?? false))
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(17, 9, 17, 9),
              decoration: BoxDecoration(
                color: c.low,
                border: Border(bottom: BorderSide(color: c.outline.withValues(alpha: 0.5))),
              ),
              child: Row(
                children: [
                  Icon(Icons.sell_outlined, size: 14, color: c.primary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      conv!.listingTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
                    ),
                  ),
                  if (conv.listingId != null)
                    InkWell(
                      onTap: () {
                        final l = state.listings.where((x) => x.id == conv.listingId).toList();
                        if (l.isNotEmpty) Navigator.of(context).pushNamed('/product/${l.first.slug}');
                      },
                      child: Text('Открыть', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.primary)),
                    ),
                ],
              ),
            ),
          Expanded(
            child: !_loaded
                ? ListView(
                    padding: const EdgeInsets.all(17),
                    children: const [
                      Skeleton(height: 42, width: 220, radius: 16),
                      SizedBox(height: 8),
                      Align(alignment: Alignment.centerRight, child: Skeleton(height: 42, width: 180, radius: 16)),
                      SizedBox(height: 8),
                      Skeleton(height: 42, width: 240, radius: 16),
                    ],
                  )
                : ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                    children: [
                      if (_safetyVisible && !widget.isSupport) ...[
                        _SafetyNotice(onClose: () => setState(() => _safetyVisible = false)),
                        const SizedBox(height: 12),
                      ],
                      if (messages.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 30),
                          child: Center(
                            child: Text(
                              widget.isSupport
                                  ? (widget.showQuickReplies
                                      ? 'Опишите вашу проблему — мы ответим в ближайшее время.'
                                      : 'Сообщений в обращении пока нет')
                                  : 'Начните диалог',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13.5, color: c.muted),
                            ),
                          ),
                        )
                      else
                        for (final m in messages) _Bubble(msg: m, title: title),
                    ],
                  ),
          ),
          if (widget.isSupport && widget.showQuickReplies && conv != null) _quickBar(c),
        ],
      ),
    );
  }

  Widget _quickBar(OkiColors c) {
    const quick = ['Как поднять объявление?', 'Как вернуть деньги?', 'Проблема с оплатой'];
    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.4))),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        itemCount: quick.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _quick(quick[i]),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.outline.withValues(alpha: 0.6))),
            child: Text(quick[i], style: TextStyle(fontSize: 12, color: c.text)),
          ),
        ),
      ),
    );
  }

  Widget _compose(OkiColors c, AppState state) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.6))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_attachment != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: c.low,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.outline.withValues(alpha: 0.55)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.image_outlined, size: 17, color: c.primary),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _attachment!.name.isNotEmpty ? _attachment!.name : 'Изображение',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
                          ),
                        ),
                        InkWell(
                          onTap: _sending ? null : () => setState(() => _attachment = null),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(Icons.close_rounded, size: 16, color: c.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  OkiCircleIconButton(
                    icon: Icons.attach_file_rounded,
                    filled: false,
                    size: 40,
                    onTap: _pickAttachment,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 42, maxHeight: 118),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: c.low,
                        borderRadius: BorderRadius.circular(21),
                        border: Border.all(color: c.outline.withValues(alpha: 0.55)),
                      ),
                      child: TextField(
                        controller: _ctrl,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        style: TextStyle(fontSize: 14, color: c.text),
                        decoration: InputDecoration(
                          hintText: 'Введите сообщение…',
                          hintStyle: TextStyle(fontSize: 13.5, color: c.muted),
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Material(
                    color: c.primary,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _sending ? null : _send,
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: Icon(Icons.send_rounded, size: 18, color: c.onPrimary),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SafetyNotice extends StatelessWidget {
  const _SafetyNotice({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
      decoration: BoxDecoration(color: c.warningBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.warning.withValues(alpha: 0.25))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.verified_user_outlined, size: 18, color: c.warning),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Безопасность сделки', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.warning)),
                const SizedBox(height: 3),
                Text(
                  'Не переходите по ссылкам и не переводите деньги вне OkiOk. Проверяйте продавца и объявление. При подозрении на мошенничество нажмите «Пожаловаться».',
                  style: TextStyle(fontSize: 12, height: 1.45, color: c.warning),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(Icons.close_rounded, size: 16, color: c.warning),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg, required this.title});
  final ChatMessage msg;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final mine = msg.isMine;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
            child: Container(
              padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
              decoration: BoxDecoration(
                color: mine ? c.primary : c.card,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(17),
                  topRight: const Radius.circular(17),
                  bottomLeft: Radius.circular(mine ? 17 : 5),
                  bottomRight: Radius.circular(mine ? 5 : 17),
                ),
                border: mine ? null : Border.all(color: c.outline.withValues(alpha: 0.55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.primary)),
                    ),
                  if (msg.image != null && msg.image!.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220, maxHeight: 180),
                        child: AspectRatio(
                          aspectRatio: 4 / 3,
                          child: OkiImage(url: msg.image, icon: Icons.image_outlined, iconSize: 26, fallbackColor: c.container),
                        ),
                      ),
                    ),
                    if (msg.text.isNotEmpty) const SizedBox(height: 6),
                  ],
                  if (msg.text.isNotEmpty)
                    Text(
                      msg.text,
                      style: TextStyle(fontSize: 14, height: 1.4, color: mine ? c.onPrimary : c.text),
                    ),
                  const SizedBox(height: 3),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Text(
                      formatDateTime(msg.createdAt),
                      style: TextStyle(fontSize: 10, color: mine ? c.onPrimary.withValues(alpha: 0.72) : c.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
