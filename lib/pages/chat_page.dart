import 'dart:async';
import 'dart:io' as io;

import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

import '../core/chat_quick_replies.dart';
import '../core/emoji.dart';
import '../core/formatters.dart';
import '../core/image_upload.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Отдельная переписка — перенос `ChatPage.tsx` (мобильная вёрстка).
/// Работает напрямую с `/api/conversations/*`: приватные вложения по Bearer,
/// WS-события, AI-помощник, голосовые, быстрые ответы и отметки прочтения.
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
  final String? titleOverride;
  final String? subtitleOverride;
  final bool showQuickReplies;
  final VoidCallback? onSent;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _PickedFile {
  const _PickedFile(this.bytes, this.name, {this.mimeType, this.durationSeconds});

  final List<int> bytes;
  final String name;
  final String? mimeType;
  final int? durationSeconds;
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _ctrl = TextEditingController();
  final TextEditingController _editCtrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final AudioRecorder _recorder = AudioRecorder();

  AppState? _state;
  bool _sending = false;
  bool _safetyVisible = true;
  bool _loaded = false;
  bool _didInit = false;
  _PickedFile? _attachment;
  String? _firstUnreadId;
  String? _editingId;
  bool _savingEdit = false;
  bool _emojiOpen = false;
  bool _recording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    if (_didInit || !mounted) return;
    _didInit = true;
    final state = context.read<AppState>();
    _state = state;
    if (!state.isLoggedIn) {
      if (mounted) Navigator.of(context).pushReplacementNamed('/signin');
      return;
    }
    state.setActiveConversation(widget.conversationId);
    await state.loadConversation(widget.conversationId);
    await state.loadMessages(widget.conversationId);
    if (widget.isSupport) unawaited(state.loadQuickMessages());
    if (!mounted) return;
    // Разделитель «Непрочитанные сообщения» считаем ДО отметки прочтения.
    final uid = state.user?.id;
    final messages = state.messagesOf(widget.conversationId);
    final firstUnread = messages.where((m) => !m.isMine && (m.readAt == null) && (uid == null || m.id.isNotEmpty)).firstOrNull;
    setState(() {
      _firstUnreadId = firstUnread?.id;
      _loaded = true;
    });
    state.markConversationRead(widget.conversationId);
    _scrollToBottom();
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    unawaited(_recorder.dispose());
    _ctrl.dispose();
    _editCtrl.dispose();
    _scroll.dispose();
    _state?.setActiveConversation(null);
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
      final file = await FilePicker.pickFile();
      if (file == null || !mounted) return;
      final path = file.path;
      if (path == null || path.isEmpty) {
        showOkiToast(context, 'Не удалось прочитать выбранный файл', error: true);
        return;
      }
      final bytes = await io.File(path).readAsBytes();
      setState(() {
        _attachment = _PickedFile(bytes, file.name, mimeType: mimeTypeForFile(file.name));
      });
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, 'Не удалось выбрать файл: ${errorMessage(e)}', error: true);
    }
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      _recordTimer?.cancel();
      final path = await _recorder.stop();
      if (!mounted) return;
      setState(() => _recording = false);
      final seconds = _recordSeconds;
      _recordSeconds = 0;
      if (path == null || seconds < 1) return;
      final bytes = await io.File(path).readAsBytes();
      if (!mounted) return;
      setState(() {
        _attachment = _PickedFile(bytes, 'voice-$seconds.m4a', mimeType: 'audio/mp4', durationSeconds: seconds);
      });
      return;
    }
    if (_sending) return;
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) showOkiToast(context, 'Разрешите запись аудио', error: true);
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/okiok-voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100),
        path: path,
      );
      if (!mounted) return;
      _recordSeconds = 0;
      setState(() => _recording = true);
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recordSeconds++);
      });
    } catch (e) {
      if (mounted) showOkiToast(context, 'Не удалось начать запись: ${errorMessage(e)}', error: true);
    }
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    final attachment = _attachment;
    if ((text.isEmpty && attachment == null) || _sending) return;
    final state = context.read<AppState>();
    setState(() => _sending = true);
    try {
      await state.sendMessage(
        widget.conversationId,
        text,
        fileBytes: attachment?.bytes,
        fileName: attachment?.name,
        fileMime: attachment?.mimeType,
        durationSeconds: attachment?.durationSeconds,
      );
      if (!mounted) return;
      _ctrl.clear();
      setState(() {
        _attachment = null;
        _sending = false;
        _emojiOpen = false;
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

  Future<void> _saveEdit(String id) async {
    final text = _editCtrl.text.trim();
    if (text.isEmpty || _savingEdit) return;
    setState(() => _savingEdit = true);
    try {
      await context.read<AppState>().editMessage(widget.conversationId, id, text);
      if (!mounted) return;
      setState(() {
        _editingId = null;
        _savingEdit = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingEdit = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _deleteMessage(String id) async {
    final c = context.oki;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить сообщение?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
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
    if (ok != true || !mounted) return;
    try {
      await context.read<AppState>().deleteMessage(widget.conversationId, id);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    }
  }

  void _reportPartner(Conversation conv) {
    final targetId = conv.otherUserId ?? (conv.sellerId == _state?.user?.id ? conv.buyerId : conv.sellerId);
    if (targetId == null || targetId.isEmpty) {
      showOkiToast(context, 'Не удалось определить собеседника', error: true);
      return;
    }
    const reasons = ['Спам', 'Оскорбление', 'Мошенничество', 'Запрещённый контент', 'Другое'];
    var reason = reasons.first;
    final details = TextEditingController();
    final c = context.oki;
    showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: c.surface,
          title: Text('Жалоба на собеседника', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
    ).then((ok) async {
      details.dispose();
      if (ok != true || !mounted) return;
      try {
        await _state!.api.createComplaint(
          targetType: 'user',
          targetId: targetId,
          reason: reason,
          details: details.text.trim().isEmpty ? null : details.text.trim(),
        );
        if (mounted) showOkiToast(context, 'Жалоба отправлена на рассмотрение');
      } catch (e) {
        if (mounted) showOkiToast(context, errorMessage(e), error: true);
      }
    });
  }

  /// Сохранение вложения на устройство и открытие системным просмотрщиком.
  Future<void> _openDocument(ChatAttachment att) async {
    final state = context.read<AppState>();
    try {
      final bytes = await state.api.fetchBytes(att.filePath);
      final dir = await getTemporaryDirectory();
      final name = att.fileName.replaceAll(RegExp(r'[^\w.\- ]'), '_');
      final file = io.File('${dir.path}/okiok-$name');
      await file.writeAsBytes(bytes);
      final opened = await launcher.launchUrl(
        Uri.file(file.path),
        mode: launcher.LaunchMode.externalApplication,
      );
      if (!opened && mounted) showOkiToast(context, 'Не удалось открыть файл', error: true);
    } catch (e) {
      if (mounted) showOkiToast(context, 'Не удалось открыть файл: ${errorMessage(e)}', error: true);
    }
  }

  void _openImage(String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: const Color(0xFF05070B),
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 4,
                child: Center(
                  child: OkiImage(url: url, fit: BoxFit.contain, icon: Icons.image_outlined, iconSize: 36),
                ),
              ),
            ),
            Positioned(
              top: 16,
              right: 12,
              child: IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _goBack(Conversation? conv) {
    final nav = Navigator.of(context);
    if (!widget.isSupport && conv?.listingSlug != null && conv!.listingSlug!.isNotEmpty) {
      nav.pushReplacementNamed('/product/${conv.listingSlug}');
      return;
    }
    if (nav.canPop()) {
      nav.pop();
    } else {
      nav.pushReplacementNamed(widget.isSupport ? '/support' : '/messages');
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
      onBack: () => _goBack(conv),
      actions: [
        if (!widget.isSupport && conv != null)
          IconButton(
            onPressed: () => _reportPartner(conv),
            icon: Icon(Icons.flag_outlined, size: 20, color: c.muted),
            tooltip: 'Пожаловаться на собеседника',
          ),
      ],
      bottomBar: _compose(c, state),
      child: Column(
        children: [
          if ((conv?.listingTitle ?? '').isNotEmpty && !(conv?.isSupport ?? false))
            _listingBar(c, conv!, state),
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
                        for (final m in messages) ...[
                          if (m.id == _firstUnreadId) _unreadDivider(c),
                          if (_editingId == m.id)
                            _editBubble(c)
                          else
                            _Bubble(
                              msg: m,
                              title: title,
                              onImageTap: _openImage,
                              onDocumentTap: _openDocument,
                              onEdit: m.isMine && !m.isAi && m.text.isNotEmpty
                                  ? () => setState(() {
                                        _editingId = m.id;
                                        _editCtrl.text = m.text;
                                      })
                                  : null,
                              onDelete: m.isMine ? () => _deleteMessage(m.id) : null,
                            ),
                        ],
                    ],
                  ),
          ),
          if (widget.showQuickReplies) _quickBar(c, state, conv),
        ],
      ),
    );
  }

  Widget _listingBar(OkiColors c, Conversation conv, AppState state) {
    final price = conv.listingPrice != null && conv.listingPrice! > 0
        ? formatPrice(conv.listingPrice, conv.listingCurrency)
        : '';
    void open() {
      final slug = conv.listingSlug;
      if (slug != null && slug.isNotEmpty) {
        Navigator.of(context).pushNamed('/product/$slug');
        return;
      }
      final l = state.listings.where((x) => x.id == conv.listingId).toList();
      if (l.isNotEmpty) Navigator.of(context).pushNamed('/product/${l.first.slug}');
    }

    return InkWell(
      onTap: open,
      child: Container(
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    conv.listingTitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
                  ),
                  if (price.isNotEmpty)
                    Text(price, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.primary)),
                ],
              ),
            ),
            Text('Открыть', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.primary)),
          ],
        ),
      ),
    );
  }

  Widget _unreadDivider(OkiColors c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(child: Divider(height: 1, color: c.error.withValues(alpha: 0.35))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'Непрочитанные сообщения',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.error),
              ),
            ),
            Expanded(child: Divider(height: 1, color: c.error.withValues(alpha: 0.35))),
          ],
        ),
      );

  Widget _editBubble(OkiColors c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          decoration: BoxDecoration(
            color: c.low,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.outline),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _editCtrl,
                  autofocus: true,
                  maxLength: 5000,
                  maxLines: 3,
                  minLines: 1,
                  style: TextStyle(fontSize: 14, color: c.text),
                  decoration: const InputDecoration(counterText: '', border: InputBorder.none, isDense: true),
                  onSubmitted: (_) => _saveEdit(_editingId ?? ''),
                ),
              ),
              IconButton(
                onPressed: _savingEdit ? null : () => _saveEdit(_editingId ?? ''),
                icon: Icon(Icons.check_rounded, color: c.primary),
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                onPressed: () => setState(() => _editingId = null),
                icon: Icon(Icons.close_rounded, color: c.muted),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      );

  Widget _quickBar(OkiColors c, AppState state, Conversation? conv) {
    final List<(String, String)> items;
    if (widget.isSupport) {
      items = state.quickMessages.take(3).map((q) => ('${q['title'] ?? ''}', '${q['text'] ?? ''}')).where((x) => x.$2.isNotEmpty).toList();
    } else {
      final isSeller = conv != null && conv.sellerId == state.user?.id;
      items = quickRepliesFor(conv?.categoryName, isSeller: isSeller)
          .map((text) => (text, text))
          .toList();
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.4))),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _quick(items[i].$2),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.low,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.outline.withValues(alpha: 0.6)),
            ),
            child: Text(items[i].$1, maxLines: 1, style: TextStyle(fontSize: 12, color: c.text)),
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
              if (_emojiOpen) ...[
                ChatEmojiPicker(
                  onPick: (emoji) => insertEmojiAtCursor(_ctrl, emoji),
                  onClose: () => setState(() => _emojiOpen = false),
                ),
                const SizedBox(height: 8),
              ],
              if (_recording)
                Container(
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: c.warningBg, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Icon(Icons.mic_rounded, size: 17, color: c.error),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Запись голосового… ${formatDuration(_recordSeconds)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.warning))),
                      InkWell(
                        onTap: () {
                          _recordSeconds = 0;
                          unawaited(_recorder.stop());
                          setState(() => _recording = false);
                        },
                        child: Text('Отмена', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.warning)),
                      ),
                    ],
                  ),
                ),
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
                        Icon(
                          _attachment!.durationSeconds != null ? Icons.mic_rounded : Icons.attach_file_rounded,
                          size: 17,
                          color: c.primary,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _attachment!.durationSeconds != null
                                ? 'Голосовое ${formatDuration(_attachment!.durationSeconds!)}'
                                : _attachment!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
                          ),
                        ),
                        if (_attachment!.durationSeconds == null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(formatFileSize(_attachment!.bytes.length), style: TextStyle(fontSize: 11, color: c.muted)),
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
                  const SizedBox(width: 4),
                  OkiCircleIconButton(
                    icon: _recording ? Icons.stop_rounded : Icons.mic_none_rounded,
                    filled: false,
                    size: 40,
                    onTap: _toggleRecording,
                  ),
                  const SizedBox(width: 4),
                  OkiCircleIconButton(
                    icon: Icons.emoji_emotions_outlined,
                    filled: false,
                    size: 40,
                    onTap: () => setState(() => _emojiOpen = !_emojiOpen),
                  ),
                  const SizedBox(width: 5),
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
                        child: _sending
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
                            : Icon(Icons.send_rounded, size: 18, color: c.onPrimary),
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
  const _Bubble({
    required this.msg,
    required this.title,
    required this.onImageTap,
    required this.onDocumentTap,
    this.onEdit,
    this.onDelete,
  });

  final ChatMessage msg;
  final String title;
  final ValueChanged<String> onImageTap;
  final ValueChanged<ChatAttachment> onDocumentTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final mine = msg.isMine;
    final bubbleColor = msg.isAi ? c.primary.withValues(alpha: 0.12) : (mine ? c.primary : c.card);
    final textColor = msg.isAi ? c.text : (mine ? c.onPrimary : c.text);
    final timeColor = mine && !msg.isAi ? c.onPrimary.withValues(alpha: 0.72) : c.muted;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.80),
            child: Container(
              padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(17),
                  topRight: const Radius.circular(17),
                  bottomLeft: Radius.circular(mine ? 17 : 5),
                  bottomRight: Radius.circular(mine ? 5 : 17),
                ),
                border: mine && !msg.isAi ? null : Border.all(color: c.outline.withValues(alpha: 0.55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        msg.isAi ? (msg.senderName ?? 'AI-помощник') : (msg.senderName ?? title),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.primary),
                      ),
                    ),
                  if (msg.isAi)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: OkiPill(
                        label: 'AI-помощник',
                        icon: Icons.smart_toy_outlined,
                        background: c.primary.withValues(alpha: 0.18),
                        foreground: c.primary,
                        fontSize: 10,
                      ),
                    ),
                  for (final att in msg.attachments) ...[
                    if (att.isImage) ...[
                      InkWell(
                        onTap: () => onImageTap(att.url),
                        borderRadius: BorderRadius.circular(11),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220, maxHeight: 200),
                            child: AspectRatio(
                              aspectRatio: 4 / 3,
                              child: OkiImage(url: att.url, icon: Icons.image_outlined, iconSize: 26, fallbackColor: c.container),
                            ),
                          ),
                        ),
                      ),
                      if (msg.text.isNotEmpty) const SizedBox(height: 6),
                    ] else if (att.isVoice)
                      _VoicePlayer(att: att, mine: mine && !msg.isAi)
                    else
                      InkWell(
                        onTap: () => onDocumentTap(att),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 5),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: mine && !msg.isAi ? Colors.white.withValues(alpha: 0.12) : c.low,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: mine && !msg.isAi ? Colors.white.withValues(alpha: 0.18) : c.outline.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.insert_drive_file_outlined, size: 19, color: mine && !msg.isAi ? c.onPrimary : c.primary),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 190),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      att.fileName.isEmpty ? 'Файл' : att.fileName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textColor),
                                    ),
                                    if (att.size > 0)
                                      Text(formatFileSize(att.size), style: TextStyle(fontSize: 10.5, color: timeColor)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                  if (msg.image != null && msg.image!.isNotEmpty && msg.attachments.isEmpty) ...[
                    InkWell(
                      onTap: () => onImageTap(msg.image!),
                      borderRadius: BorderRadius.circular(11),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220, maxHeight: 180),
                          child: AspectRatio(
                            aspectRatio: 4 / 3,
                            child: OkiImage(url: msg.image, icon: Icons.image_outlined, iconSize: 26, fallbackColor: c.container),
                          ),
                        ),
                      ),
                    ),
                    if (msg.text.isNotEmpty) const SizedBox(height: 6),
                  ],
                  if (msg.text.isNotEmpty)
                    Text(msg.text, style: TextStyle(fontSize: 14, height: 1.4, color: textColor)),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                    children: [
                      Text(formatChatTime(msg.createdAt), style: TextStyle(fontSize: 10, color: timeColor)),
                      if (mine) ...[
                        const SizedBox(width: 4),
                        Icon(
                          msg.hasReadReceipt ? Icons.done_all_rounded : Icons.check_rounded,
                          size: 13,
                          color: msg.hasReadReceipt ? c.primary.withValues(alpha: 0.95) : timeColor,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (onEdit != null || onDelete != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
              children: [
                if (onEdit != null)
                  InkWell(
                    onTap: onEdit,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
                      child: Text('Изменить', style: TextStyle(fontSize: 10.5, color: c.muted)),
                    ),
                  ),
                if (onDelete != null)
                  InkWell(
                    onTap: onDelete,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 2, 2, 0),
                      child: Text('Удалить', style: TextStyle(fontSize: 10.5, color: c.error)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Проигрыватель голосового сообщения с длительностью и прогрессом.
class _VoicePlayer extends StatefulWidget {
  const _VoicePlayer({required this.att, required this.mine});

  final ChatAttachment att;
  final bool mine;

  @override
  State<_VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<_VoicePlayer> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  Duration _pos = Duration.zero;
  StreamSubscription<Duration>? _posSub;

  @override
  void initState() {
    super.initState();
    _posSub = _player.positionStream.listen((p) {
      if (mounted) setState(() => _pos = p);
    });
    _player.playerStateStream.listen((s) {
      if (!mounted) return;
      setState(() => _playing = s.playing);
      if (s.processingState == ProcessingState.completed) {
        unawaited(_player.seek(Duration.zero));
      }
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      return;
    }
    try {
      final token = context.read<AppState>().api.token;
      await _player.setAudioSource(
        AudioSource.uri(Uri.parse(widget.att.url), headers: token != null && token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null),
      );
      await _player.play();
    } catch (_) {
      if (mounted) showOkiToast(context, 'Не удалось воспроизвести голосовое', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final total = widget.att.durationSeconds ?? 0;
    final progress = total > 0 ? (_pos.inSeconds / total).clamp(0.0, 1.0) : 0.0;
    final fg = widget.mine ? c.onPrimary : c.text;
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: widget.mine ? Colors.white.withValues(alpha: 0.12) : c.low,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: _toggle,
            customBorder: const CircleBorder(),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: widget.mine ? c.onPrimary : c.primary, shape: BoxShape.circle),
              child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18, color: widget.mine ? c.primary : c.onPrimary),
            ),
          ),
          const SizedBox(width: 9),
          SizedBox(
            width: 130,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    backgroundColor: fg.withValues(alpha: 0.2),
                    valueColor: AlwaysStoppedAnimation<Color>(fg),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _playing ? '${formatDuration(_pos.inSeconds)} / ${formatDuration(total)}' : formatDuration(total),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
