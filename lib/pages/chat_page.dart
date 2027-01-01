import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  bool _safetyVisible = false;
  bool _loaded = false;
  bool _didInit = false;
  _PickedFile? _attachment;
  String? _firstUnreadId;
  String? _editingId;
  final Set<String> _animatedMessageIds = <String>{};
  bool _savingEdit = false;
  bool _emojiOpen = false;
  bool _recording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onComposeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  /// Перерисовывает строку ввода при наборе текста: кнопка справа меняется
  /// между микрофоном (пустое поле) и отправкой (есть текст или вложение),
  /// как в веб-версии.
  void _onComposeChanged() {
    // Сигнал «печатает…» уходит только при непустом тексте и не чаще раза
    // в 2 секунды на диалог (троттлинг внутри AppState.notifyTyping).
    if (_ctrl.text.trim().isNotEmpty) {
      _state?.notifyTyping(widget.conversationId);
    }
    if (mounted) setState(() {});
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
    var showSafety = false;
    if (!widget.isSupport) {
      // Как в веб-версии: предупреждение о безопасности показываем один раз
      // для пары «пользователь + диалог», затем не отвлекаем.
      try {
        final prefs = await SharedPreferences.getInstance();
        final key = 'okiok_chat_safety_v1:${state.user?.id ?? ''}:${widget.conversationId}';
        showSafety = prefs.getString(key) != '1';
        if (showSafety) await prefs.setString(key, '1');
      } catch (_) {
        showSafety = true;
      }
    }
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
      _safetyVisible = showSafety;
      _loaded = true;
    });
    state.markConversationRead(widget.conversationId);
    _scrollToBottom();
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _ctrl.removeListener(_onComposeChanged);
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
      // Список сообщений перевёрнут (reverse: true): низ ленты — offset 0.
      final target = _scroll.position.minScrollExtent;
      if ((_scroll.position.pixels - target).abs() < 1) return;
      _scroll.animateTo(
        target,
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

  /// Плавное появление нового сообщения (только один раз для каждого id).
  Widget _animatedMessage(String id, Widget child) {
    if (!_animatedMessageIds.add(id)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey('msg-anim-$id'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child),
      ),
      child: child,
    );
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    final attachment = _attachment;
    if ((text.isEmpty && attachment == null) || _sending) return;
    final state = context.read<AppState>();
    HapticFeedback.selectionClick();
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
    _openReportDialog(
      targetType: 'user',
      targetId: targetId,
      title: 'Жалоба на собеседника',
      successText: 'Жалоба отправлена на рассмотрение',
    );
  }

  /// Жалоба на конкретное входящее сообщение (как `ReportButton` в вебе).
  void _reportMessage(ChatMessage msg) {
    if (msg.id.isEmpty) return;
    _openReportDialog(
      targetType: 'message',
      targetId: msg.id,
      title: 'Жалоба на сообщение',
      successText: 'Жалоба на сообщение отправлена',
    );
  }

  void _openReportDialog({
    required String targetType,
    required String targetId,
    required String title,
    required String successText,
  }) {
    const reasons = ['Спам', 'Оскорбление', 'Мошенничество', 'Запрещённый контент', 'Другое'];
    var reason = reasons.first;
    final details = TextEditingController();
    final c = context.oki;
    showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: c.surface,
          title: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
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
      final note = details.text.trim();
      details.dispose();
      if (ok != true || !mounted) return;
      try {
        await _state!.api.createComplaint(
          targetType: targetType,
          targetId: targetId,
          reason: reason,
          details: note.isEmpty ? null : note,
        );
        if (mounted) showOkiToast(context, successText);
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

  /// Галерея изображений (как `ImageLightbox` в вебе): листание всех картинок
  /// диалога, зум щипком и счётчик.
  void _openImages(List<String> urls, {int index = 0}) {
    if (urls.isEmpty) return;
    final initial = index < 0 ? 0 : (index >= urls.length ? urls.length - 1 : index);
    showDialog<void>(
      context: context,
      builder: (_) => _ImageGalleryDialog(urls: urls, initialIndex: initial),
    );
  }

  /// Назад — на реальную предыдущую страницу (pop), а не в объявление.
  /// Если истории нет (переход по прямой ссылке/push), ведём к списку.
  void _goBack() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    nav.pushReplacementNamed(widget.isSupport ? '/support' : '/messages');
  }

  VoidCallback? _openListingAction(Conversation? conv, AppState state) {
    if (widget.isSupport || conv == null) return null;
    final slug = (conv.listingSlug ?? '').trim();
    if (slug.isNotEmpty) {
      return () => Navigator.of(context).pushNamed('/product/$slug');
    }
    final listingId = (conv.listingId ?? '').trim();
    if (listingId.isNotEmpty) {
      for (final l in [...state.listings, ...state.myListings]) {
        if (l.id == listingId && l.slug.isNotEmpty) {
          return () => Navigator.of(context).pushNamed('/product/${l.slug}');
        }
      }
    }
    return null;
  }

  Widget _headerAvatar(OkiColors c, String name, String? imageUrl, VoidCallback? onTap) {
    final hasImage = imageUrl != null && imageUrl.trim().isNotEmpty;
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final avatar = Container(
      key: const ValueKey('chat-header-avatar'),
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      child: hasImage
          ? OkiImage(url: imageUrl.trim(), icon: Icons.image_outlined, iconSize: 18, fallbackColor: c.primaryContainer)
          : Center(
              child: Text(
                letter,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.onContainer),
              ),
            ),
    );
    if (onTap == null) return avatar;
    return GestureDetector(
      key: const ValueKey('chat-header-avatar-link'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: avatar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final conv = widget.conversation ?? state.conversationById(widget.conversationId);
    final messages = state.messagesOf(widget.conversationId);
    final overrideTitle = (widget.titleOverride ?? '').trim();
    final overrideSubtitle = (widget.subtitleOverride ?? '').trim();
    final isSupport = widget.isSupport || (conv?.isSupport ?? false);
    final title = overrideTitle.isNotEmpty
        ? overrideTitle
        : (widget.isSupport ? 'Техподдержка' : (conv?.title ?? 'Собеседник'));
    final listingTitle = !isSupport ? (conv?.listingTitle ?? '').trim() : '';
    final listingPrice = conv?.listingPrice;
    final priceText = listingPrice != null && listingPrice > 0
        ? formatPrice(listingPrice, conv?.listingCurrency ?? 'RUB')
        : '';
    final hasListing = listingTitle.isNotEmpty;
    final listingAction = hasListing ? _openListingAction(conv, state) : null;
    final subject = (conv?.subject ?? '').trim();
    final subtitle = overrideSubtitle.isNotEmpty
        ? overrideSubtitle
        : hasListing
            ? '$listingTitle${priceText.isNotEmpty ? ' · $priceText' : ''}'
            : (subject.isNotEmpty ? subject : (isSupport ? 'Поддержка OkiOk' : 'Личные сообщения'));
    final subtitleLink = hasListing && overrideSubtitle.isEmpty ? listingAction : null;
    final avatarImage = !isSupport && hasListing ? conv?.listingImage : null;
    final avatarAction = hasListing && overrideSubtitle.isEmpty ? listingAction : null;

    return OkiSubPage(
      title: title,
      subtitle: subtitle,
      onSubtitleTap: subtitleLink,
      subtitleAccent: subtitleLink != null,
      leading: _headerAvatar(c, title, avatarImage, avatarAction),
      showBottomNav: false,
      onBack: _goBack,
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
                : messages.isEmpty
                    ? ListView(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                        children: [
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
                          ),
                          if (_safetyVisible && !widget.isSupport) ...[
                            const SizedBox(height: 12),
                            _SafetyNotice(onClose: () => setState(() => _safetyVisible = false)),
                          ],
                        ],
                      )
                    : ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                        itemCount: messages.length + ((_safetyVisible && !widget.isSupport) ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= messages.length) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _SafetyNotice(onClose: () => setState(() => _safetyVisible = false)),
                            );
                          }
                          final m = messages[messages.length - 1 - index];
                          final bubble = _editingId == m.id
                              ? _editBubble(c)
                              : _animatedMessage(
                                  m.id,
                                  _Bubble(
                                    msg: m,
                                    title: title,
                                    onImagesTap: _openImages,
                                    onDocumentTap: _openDocument,
                                    onEdit: m.isMine && !m.isAi && m.text.isNotEmpty
                                        ? () => setState(() {
                                              _editingId = m.id;
                                              _editCtrl.text = m.text;
                                            })
                                        : null,
                                    onDelete: m.isMine ? () => _deleteMessage(m.id) : null,
                                    onReport: !m.isMine && !m.isAi ? () => _reportMessage(m) : null,
                                  ),
                                );
                          if (m.id != _firstUnreadId) return bubble;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [_unreadDivider(c), bubble],
                          );
                        },
                      ),
          ),
          if (state.isTyping(widget.conversationId)) _typingIndicator(c),
          if (widget.showQuickReplies) _quickBar(c, state, conv),
        ],
      ),
    );
  }

  /// Индикатор «печатает…» над строкой ввода: облачко с тремя точками.
  Widget _typingIndicator(OkiColors c) {
    return Container(
      key: const ValueKey('chat-typing-indicator'),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
                bottomRight: Radius.circular(16),
                bottomLeft: Radius.circular(4),
              ),
              border: Border.all(color: c.outline.withValues(alpha: 0.6)),
            ),
            child: const _TypingDots(),
          ),
          const SizedBox(width: 7),
          Text('печатает…', style: TextStyle(fontSize: 11.5, color: c.muted)),
        ],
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
      height: 38,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.4))),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _quick(items[i].$2),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.low,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.outline.withValues(alpha: 0.6)),
            ),
            child: Text(items[i].$1, maxLines: 1, style: TextStyle(fontSize: 11.5, color: c.text)),
          ),
        ),
      ),
    );
  }

  /// Лёгкая иконка без обводки (вложение / эмодзи), как `.ok-compose-btn`
  /// в веб-версии: не спорит с полем ввода и не съедает его ширину.
  Widget _composeGhostButton(
    OkiColors c, {
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? c.low : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 42,
            child: Icon(icon, size: 21, color: active ? c.primary : c.muted, semanticLabel: tooltip),
          ),
        ),
      ),
    );
  }

  /// Основная круглая кнопка справа: отправить / микрофон / стоп записи.
  Widget _composePrimaryButton(
    OkiColors c, {
    required String tooltip,
    required VoidCallback? onTap,
    required Widget child,
    Color? color,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color ?? c.primary,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(width: 42, height: 42, child: Center(child: child)),
        ),
      ),
    );
  }

  Widget _compose(OkiColors c, AppState state) {
    // Как в вебе: при пустом поле справа микрофон, при тексте или вложении —
    // кнопка отправки. Так в строке всегда три кнопки вместо четырёх и поле
    // ввода получает заметно больше места даже на 320px.
    final hasContent = _ctrl.text.trim().isNotEmpty || _attachment != null;
    return Container(
      key: const ValueKey('chat-composer'),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.6))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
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
                  _composeGhostButton(
                    c,
                    icon: Icons.attach_file_rounded,
                    tooltip: 'Прикрепить файл',
                    onTap: _pickAttachment,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      key: const ValueKey('chat-compose-field'),
                      constraints: const BoxConstraints(minHeight: 44, maxHeight: 118),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: c.low,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: c.outline),
                      ),
                      child: TextField(
                        controller: _ctrl,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        style: TextStyle(fontSize: 14.5, color: c.text),
                        decoration: InputDecoration(
                          hintText: 'Введите сообщение…',
                          hintStyle: TextStyle(fontSize: 14, color: c.muted),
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
                  const SizedBox(width: 4),
                  _composeGhostButton(
                    c,
                    icon: Icons.emoji_emotions_outlined,
                    tooltip: 'Эмодзи',
                    active: _emojiOpen,
                    onTap: () => setState(() => _emojiOpen = !_emojiOpen),
                  ),
                  const SizedBox(width: 6),
                  if (_recording)
                    _composePrimaryButton(
                      c,
                      tooltip: 'Остановить запись',
                      color: c.error,
                      onTap: _toggleRecording,
                      child: Icon(Icons.stop_rounded, size: 19, color: c.onPrimary),
                    )
                  else if (hasContent)
                    _composePrimaryButton(
                      c,
                      tooltip: 'Отправить',
                      onTap: _sending ? null : _send,
                      child: _sending
                          ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
                          : Icon(Icons.send_rounded, size: 18, color: c.onPrimary),
                    )
                  else
                    _composePrimaryButton(
                      c,
                      tooltip: 'Записать голосовое',
                      onTap: _toggleRecording,
                      child: Icon(Icons.mic_none_rounded, size: 20, color: c.onPrimary),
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
    required this.onImagesTap,
    required this.onDocumentTap,
    this.onEdit,
    this.onDelete,
    this.onReport,
  });

  final ChatMessage msg;
  final String title;
  final void Function(List<String> urls, {int index}) onImagesTap;
  final ValueChanged<ChatAttachment> onDocumentTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final mine = msg.isMine;
    final bubbleColor = msg.isAi ? c.primary.withValues(alpha: 0.12) : (mine ? c.primary : c.card);
    final textColor = msg.isAi ? c.text : (mine ? c.onPrimary : c.text);
    final timeColor = mine && !msg.isAi ? c.onPrimary.withValues(alpha: 0.72) : c.muted;
    final images = msg.attachments.where((a) => a.isImage).toList();
    final imageUrls = images.map((a) => a.url).toList();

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
                  // Картинки одним блоком: одна — крупно, несколько — сеткой
                  // 2 колонки (как `.ok-bubble-attachments.grid` в вебе), тап
                  // открывает галерею со свайпом.
                  if (images.length == 1) ...[
                    InkWell(
                      onTap: () => onImagesTap(imageUrls, index: 0),
                      borderRadius: BorderRadius.circular(11),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220, maxHeight: 200),
                          child: AspectRatio(
                            aspectRatio: 4 / 3,
                            child: OkiImage(url: images.first.url, icon: Icons.image_outlined, iconSize: 26, fallbackColor: c.container),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                  ] else if (images.length > 1) ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 224),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (var i = 0; i < images.length; i++)
                            InkWell(
                              onTap: () => onImagesTap(imageUrls, index: i),
                              borderRadius: BorderRadius.circular(10),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: 110,
                                  height: 88,
                                  child: OkiImage(url: images[i].url, icon: Icons.image_outlined, iconSize: 24, fallbackColor: c.container),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 5),
                  ],
                  for (final att in msg.attachments.where((a) => !a.isImage)) ...[
                    if (att.isVoice)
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
                      onTap: () => onImagesTap([msg.image!], index: 0),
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
          // Жалоба на входящее сообщение (кроме AI) — как `ReportButton` под
          // пузырём в вебе: маленький флажок, не отвлекающий от переписки.
          if (onReport != null)
            Tooltip(
              message: 'Пожаловаться на сообщение',
              child: InkWell(
                onTap: onReport,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
                  child: Icon(Icons.flag_outlined, size: 14, color: c.muted.withValues(alpha: 0.75), semanticLabel: 'Пожаловаться на сообщение'),
                ),
              ),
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
  bool _sourceReady = false;
  bool _finishing = false;
  Duration _pos = Duration.zero;
  int? _durationSeconds;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _stateSub;

  @override
  void initState() {
    super.initState();
    _durationSeconds = widget.att.durationSeconds;
    _posSub = _player.positionStream.listen((p) {
      if (mounted) setState(() => _pos = p);
    });
    // Длительность может отсутствовать у старых аудио-вложений — берём её
    // из метаданных файла, как только плеер его прочитает.
    _durationSub = _player.durationStream.listen((d) {
      if (d == null || d.inSeconds <= 0) return;
      if (!mounted || _durationSeconds == d.inSeconds) return;
      setState(() => _durationSeconds = d.inSeconds);
    });
    _stateSub = _player.playerStateStream.listen((s) {
      if (!mounted) return;
      if (s.processingState == ProcessingState.completed) {
        _playing = false;
        unawaited(_rewindAfterCompletion());
        return;
      }
      if (_playing != s.playing) setState(() => _playing = s.playing);
    });
  }

  Future<void> _rewindAfterCompletion() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await _player.pause();
      await _player.seek(Duration.zero);
    } catch (_) {
      // плеер мог уже освободиться при закрытии экрана
    } finally {
      _finishing = false;
      if (mounted) {
        setState(() {
          _playing = false;
          _pos = Duration.zero;
        });
      }
    }
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durationSub?.cancel();
    _stateSub?.cancel();
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      return;
    }
    try {
      if (!_sourceReady) {
        final token = context.read<AppState>().api.token;
        final duration = await _player.setAudioSource(
          AudioSource.uri(
            Uri.parse(widget.att.url),
            headers: token != null && token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
          ),
        );
        _sourceReady = true;
        if (duration != null && duration.inSeconds > 0) {
          _durationSeconds = duration.inSeconds;
        }
      } else if (_pos >= Duration(milliseconds: ((_durationSeconds ?? 0) * 1000))) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
    } catch (_) {
      _sourceReady = false;
      if (mounted) showOkiToast(context, 'Не удалось воспроизвести голосовое', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final total = _durationSeconds ?? 0;
    final progress = total > 0 ? (_pos.inMilliseconds / (total * 1000)).clamp(0.0, 1.0) : 0.0;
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

/// Полноэкранная галерея картинок вложения (аналог `ImageLightbox` в вебе):
/// свайп между изображениями, зум щипком, счётчик и закрытие.
class _ImageGalleryDialog extends StatefulWidget {
  const _ImageGalleryDialog({required this.urls, this.initialIndex = 0});

  final List<String> urls;
  final int initialIndex;

  @override
  State<_ImageGalleryDialog> createState() => _ImageGalleryDialogState();
}

class _ImageGalleryDialogState extends State<_ImageGalleryDialog> {
  late final PageController _pages;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.urls.length - 1);
    _pages = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.urls.length > 1;
    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF05070B),
      child: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _pages,
              itemCount: widget.urls.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => InteractiveViewer(
                key: ValueKey('gallery-page-$i'),
                maxScale: 4,
                child: Center(
                  child: OkiImage(
                    url: widget.urls[i],
                    fit: BoxFit.contain,
                    icon: Icons.image_outlined,
                    iconSize: 36,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                    tooltip: 'Закрыть',
                  ),
                  const Spacer(),
                  if (many)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_index + 1} / ${widget.urls.length}',
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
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

/// Три «прыгающие» точки индикатора «печатает…».
class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Builder(
                builder: (_) {
                  final t = (_ctrl.value - i * 0.15) % 1.0;
                  final lift = t < 0.5 ? math.sin(t / 0.5 * math.pi).clamp(0.0, 1.0) : 0.0;
                  return Transform.translate(
                    offset: Offset(0, -3.0 * lift),
                    child: Opacity(
                      opacity: 0.45 + 0.55 * lift,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
