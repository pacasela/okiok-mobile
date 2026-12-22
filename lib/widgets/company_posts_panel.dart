import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/image_upload.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Посты магазина (`CompanyPostsPanel` из `DashboardPage.tsx`):
/// создание, редактирование, закрепление и удаление публикаций.
class CompanyPostsPanel extends StatefulWidget {
  const CompanyPostsPanel({super.key, required this.companyId, this.canManage = true});

  final String companyId;
  final bool canManage;

  @override
  State<CompanyPostsPanel> createState() => _CompanyPostsPanelState();
}

class _CompanyPostsPanelState extends State<CompanyPostsPanel> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _content = TextEditingController();

  List<Map<String, dynamic>> _posts = const [];
  List<String> _images = const [];
  bool _loading = true;
  String? _error;
  String? _editingId;
  String? _busyId;
  bool _saving = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final posts = await context.read<AppState>().api.fetchCompanyPosts(widget.companyId);
      if (!mounted) return;
      setState(() {
        _posts = posts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  void _resetForm() {
    setState(() {
      _editingId = null;
      _title.clear();
      _content.clear();
      _images = const [];
    });
  }

  void _startEdit(Map<String, dynamic> post) {
    final media = post['media_urls'];
    setState(() {
      _editingId = '${post['id'] ?? ''}';
      _title.text = '${post['title'] ?? ''}';
      _content.text = '${post['content'] ?? ''}';
      _images = media is List ? media.map((e) => '$e').toList() : const [];
    });
  }

  Future<void> _pickImages() async {
    if (_uploading) return;
    final state = context.read<AppState>();
    List<XFile> files = const [];
    try {
      files = await pickGalleryImages(limit: 4);
    } catch (e) {
      if (mounted) showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
      return;
    }
    if (files.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      final urls = <String>[];
      for (final file in files) {
        urls.add(await uploadPickedFile(state: state, file: file));
      }
      if (!mounted) return;
      setState(() {
        _images = [..._images, ...urls].take(8).toList();
        _uploading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploading = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _save() async {
    final content = _content.text.trim();
    if (content.isEmpty) {
      showOkiToast(context, 'Введите текст поста', error: true);
      return;
    }
    if (_saving) return;
    final api = context.read<AppState>().api;
    setState(() => _saving = true);
    final payload = <String, dynamic>{
      'title': _title.text.trim().isEmpty ? 'Пост' : _title.text.trim(),
      'content': content,
      'media_urls': _images,
    };
    try {
      if (_editingId != null) {
        final updated = await api.updateCompanyPost(widget.companyId, _editingId!, payload);
        if (!mounted) return;
        setState(() {
          _posts = _posts.map((p) => '${p['id']}' == _editingId ? {...p, ...updated} : p).toList();
          _saving = false;
        });
        showOkiToast(context, 'Пост обновлён');
      } else {
        final created = await api.createCompanyPost(widget.companyId, payload);
        if (!mounted) return;
        setState(() {
          _posts = [created, ..._posts];
          _saving = false;
        });
        showOkiToast(context, 'Пост создан');
      }
      _resetForm();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _togglePin(Map<String, dynamic> post) async {
    final id = '${post['id'] ?? ''}';
    if (id.isEmpty || _busyId != null) return;
    setState(() => _busyId = id);
    try {
      final updated = await context.read<AppState>().api.toggleCompanyPostPin(widget.companyId, id);
      if (!mounted) return;
      setState(() {
        _posts = _posts.map((p) => '${p['id']}' == id ? {...p, ...updated} : p).toList();
        _posts.sort((a, b) {
          final pinA = a['is_pinned'] == true ? 1 : 0;
          final pinB = b['is_pinned'] == true ? 1 : 0;
          if (pinA != pinB) return pinB.compareTo(pinA);
          return '${b['created_at'] ?? ''}'.compareTo('${a['created_at'] ?? ''}');
        });
        _busyId = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = null);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> post) async {
    final id = '${post['id'] ?? ''}';
    if (id.isEmpty) return;
    final c = context.oki;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить пост?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
        content: Text('Пост будет удалён навсегда.', style: TextStyle(fontSize: 13.5, color: c.muted)),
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
    try {
      await context.read<AppState>().api.deleteCompanyPost(widget.companyId, id);
      if (!mounted) return;
      setState(() {
        _posts = _posts.where((p) => '${p['id']}' != id).toList();
        if (_editingId == id) _resetForm();
      });
      showOkiToast(context, 'Пост удалён');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    if (_loading) {
      return OkiCard(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Column(
            children: [
              const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)),
              const SizedBox(height: 10),
              Text('Загружаем посты…', style: TextStyle(fontSize: 12.5, color: c.muted)),
            ],
          ),
        ),
      );
    }
    if (_error != null) {
      return OkiCard(
        padding: const EdgeInsets.all(16),
        color: c.errorBg,
        borderColor: c.error.withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Не удалось загрузить посты', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.error)),
            const SizedBox(height: 6),
            Text(_error!, style: TextStyle(fontSize: 12.5, height: 1.45, color: c.text)),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 16), label: const Text('Повторить')),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.canManage) ...[
          OkiCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _editingId != null ? 'Редактировать пост' : 'Новый пост',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text),
                ),
                const SizedBox(height: 2),
                Text('Публикации видны покупателям на странице магазина.', style: TextStyle(fontSize: 12, color: c.muted)),
                const SizedBox(height: 12),
                OkiLabeledField(
                  label: 'Заголовок',
                  optional: true,
                  child: TextField(
                    key: const ValueKey('post-title'),
                    controller: _title,
                    enabled: !_saving,
                    maxLength: 120,
                    style: TextStyle(fontSize: 14, color: c.text),
                    decoration: const InputDecoration(hintText: 'Заголовок поста', counterText: ''),
                  ),
                ),
                const SizedBox(height: 10),
                OkiLabeledField(
                  label: 'Текст',
                  child: TextField(
                    key: const ValueKey('post-content'),
                    controller: _content,
                    enabled: !_saving,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 4000,
                    style: TextStyle(fontSize: 14, color: c.text),
                    decoration: const InputDecoration(hintText: 'Текст публикации…'),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Изображения', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (var i = 0; i < _images.length; i++)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(width: 56, height: 56, child: OkiImage(url: _images[i], fallbackColor: c.low, icon: Icons.image_outlined, iconSize: 18)),
                          ),
                          Positioned(
                            right: -4,
                            top: -4,
                            child: InkWell(
                              onTap: _saving ? null : () => setState(() => _images = [..._images]..removeAt(i)),
                              child: Container(
                                width: 19,
                                height: 19,
                                decoration: BoxDecoration(color: c.error, shape: BoxShape.circle, border: Border.all(color: c.surface, width: 1.5)),
                                child: const Icon(Icons.close_rounded, size: 11, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    InkWell(
                      onTap: _uploading || _saving ? null : _pickImages,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.outline)),
                        child: _uploading
                            ? const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                            : Icon(Icons.add_photo_alternate_outlined, size: 20, color: c.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_editingId != null) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving ? null : _resetForm,
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                          child: const Text('Отмена'),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        key: const ValueKey('post-save'),
                        onPressed: _saving || _uploading ? null : _save,
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                        icon: _saving
                            ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.send_rounded, size: 15),
                        label: Text(_saving ? 'Сохраняем…' : (_editingId != null ? 'Обновить' : 'Опубликовать')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Публикации (${_posts.length})', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
              const SizedBox(height: 2),
              Text('Закреплённые посты показываются первыми.', style: TextStyle(fontSize: 12, color: c.muted)),
              const SizedBox(height: 10),
              if (_posts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Column(
                    children: [
                      Icon(Icons.article_outlined, size: 30, color: c.muted),
                      const SizedBox(height: 7),
                      Text('Пока нет публикаций', style: TextStyle(fontSize: 13, color: c.muted)),
                    ],
                  ),
                )
              else
                for (var i = 0; i < _posts.length; i++) ...[
                  if (i > 0) Divider(height: 16, color: c.outline.withValues(alpha: 0.5)),
                  _postRow(c, _posts[i]),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _postRow(OkiColors c, Map<String, dynamic> post) {
    final id = '${post['id'] ?? ''}';
    final media = post['media_urls'];
    final thumb = media is List && media.isNotEmpty ? '${media.first}' : null;
    final pinned = post['is_pinned'] == true;
    return Column(
      key: ValueKey('post-row-$id'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (thumb != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 46, height: 46, child: OkiImage(url: thumb, fallbackColor: c.low, icon: Icons.image_outlined, iconSize: 16)),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (pinned) ...[Icon(Icons.push_pin_rounded, size: 13, color: c.warning), const SizedBox(width: 4)],
                      Expanded(
                        child: Text(
                          '${post['title'] ?? 'Пост'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${post['content'] ?? ''}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, height: 1.4, color: c.muted),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.visibility_outlined, size: 11, color: c.muted),
                      const SizedBox(width: 3),
                      Text('${post['views'] ?? 0}', style: TextStyle(fontSize: 11, color: c.muted)),
                      const SizedBox(width: 8),
                      Text(formatDate(post['created_at']), style: TextStyle(fontSize: 11, color: c.muted)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (widget.canManage)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Wrap(
              spacing: 2,
              children: [
                _action(c, pinned ? Icons.push_pin : Icons.push_pin_outlined, pinned ? 'Открепить' : 'Закрепить', _busyId == id ? null : () => _togglePin(post)),
                _action(c, Icons.edit_outlined, 'Редактировать', () => _startEdit(post)),
                _action(c, Icons.delete_outline_rounded, 'Удалить', () => _delete(post), danger: true),
              ],
            ),
          ),
      ],
    );
  }

  Widget _action(OkiColors c, IconData icon, String label, VoidCallback? onTap, {bool danger = false}) {
    final color = danger ? c.error : c.muted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 3),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: color)),
          ],
        ),
      ),
    );
  }
}
