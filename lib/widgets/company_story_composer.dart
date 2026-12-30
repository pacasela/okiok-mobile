import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/image_upload.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'rules_link.dart';

/// Форма публикации шопса магазина (`CompanyStoriesPanel` из
/// `DashboardPage.tsx`): видео + подпись + необязательная привязка к товару.
///
/// Возвращает через `Navigator.pop` ответ сервера
/// `{story, balance, charged, free_remaining}`.
class CompanyStoryComposer extends StatefulWidget {
  const CompanyStoryComposer({
    super.key,
    required this.companyId,
    required this.city,
    this.quota,
  });

  final String companyId;
  final String city;
  final Map<String, dynamic>? quota;

  @override
  State<CompanyStoryComposer> createState() => _CompanyStoryComposerState();
}

class _CompanyStoryComposerState extends State<CompanyStoryComposer> {
  final TextEditingController _caption = TextEditingController();
  List<Map<String, dynamic>> _products = const [];
  bool _productsLoading = true;
  String? _productsError;
  String _listingId = '';
  XFile? _video;
  bool _publishing = false;
  String? _status;

  static const int _maxVideoMb = 50;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProducts());
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    try {
      final rows = await context.read<AppState>().api.fetchCompanyListings(widget.companyId);
      if (!mounted) return;
      setState(() {
        _products = rows.where((l) {
          final status = '${l['status'] ?? 'active'}';
          return status == 'active' || status == 'boosted';
        }).toList();
        _productsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _productsError = errorMessage(e);
        _productsLoading = false;
      });
    }
  }

  Future<void> _pickVideo() async {
    if (_publishing) return;
    XFile? file;
    try {
      file = await pickGalleryVideo();
    } catch (e) {
      if (mounted) showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
      return;
    }
    if (file == null || !mounted) return;
    final size = await file.length();
    if (!mounted) return;
    if (size > _maxVideoMb * 1024 * 1024) {
      showOkiToast(context, 'Видео слишком большое. Максимум $_maxVideoMb МБ', error: true);
      return;
    }
    final name = file.name.toLowerCase();
    final isVideo = (file.mimeType ?? '').startsWith('video/') ||
        name.endsWith('.mp4') ||
        name.endsWith('.webm') ||
        name.endsWith('.mov') ||
        name.endsWith('.m4v') ||
        name.endsWith('.ogv');
    if (!isVideo) {
      showOkiToast(context, 'В шопс можно загрузить только видео', error: true);
      return;
    }
    setState(() => _video = file);
  }

  Future<void> _publish() async {
    if (_publishing) return;
    final video = _video;
    if (video == null) {
      showOkiToast(context, 'Добавьте видео', error: true);
      return;
    }
    final state = context.read<AppState>();
    setState(() {
      _publishing = true;
      _status = 'Загружаем видео…';
    });
    try {
      final url = await uploadPickedFile(state: state, file: video);
      if (!mounted) return;
      setState(() => _status = 'Публикуем шопс…');
      final result = await state.api.createCompanyStory(widget.companyId, {
        'media_url': url,
        'media_type': 'video',
        'caption': _caption.text.trim(),
        if (_listingId.isNotEmpty) 'listing_id': _listingId,
        if (widget.city.isNotEmpty) 'city': widget.city,
      });
      if (!mounted) return;
      if (result['story'] is! Map) throw StateError('Сервер не вернул шопс');
      Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _publishing = false;
        _status = null;
      });
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final quota = widget.quota;
    final freeRemaining = quota == null ? null : (num.tryParse('${quota['free_remaining'] ?? 0}') ?? 0).toInt();
    final freeLimit = quota == null ? null : (num.tryParse('${quota['free_limit'] ?? 0}') ?? 0).toInt();
    final price = quota == null ? 100 : (num.tryParse('${quota['price'] ?? 100}') ?? 100).toInt();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.6))),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(17, 10, 17, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(999)))),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: Text('Новый шопс магазина', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text))),
                    IconButton(onPressed: _publishing ? null : () => Navigator.of(context).pop(), icon: Icon(Icons.close_rounded, color: c.muted)),
                  ],
                ),
                const SizedBox(height: 2),
                const RulesLink(label: 'Правила размещения и видео-шопсов'),
                const SizedBox(height: 8),
                if (freeRemaining != null && freeLimit != null) ...[
                  Text(
                    freeRemaining > 0
                        ? 'Бесплатных шопсов в этом месяце: $freeRemaining из $freeLimit.'
                        : 'Бесплатные шопсы закончились — $price ₽ за публикацию.',
                    style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted),
                  ),
                  const SizedBox(height: 12),
                ],
                OkiLabeledField(
                  label: 'Товар для шопса',
                  optional: true,
                  child: _productsWidget(c),
                ),
                const SizedBox(height: 14),
                OkiLabeledField(
                  label: 'Видео',
                  child: InkWell(
                    onTap: _publishing ? null : _pickVideo,
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: c.low,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: _video == null ? c.outline : c.primary.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        children: [
                          Icon(_video == null ? Icons.video_library_outlined : Icons.movie_creation_outlined, size: 19, color: c.primary),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _video == null ? 'Загрузить видео' : (_video!.name.isNotEmpty ? _video!.name : 'Видео выбрано'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text),
                            ),
                          ),
                          if (_video != null) ...[
                            const SizedBox(width: 8),
                            Text('Заменить', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Только видео (MP4, WebM, MOV, M4V). До $_maxVideoMb МБ. Шопс живёт 24 часа.',
                  style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _caption,
                  enabled: !_publishing,
                  style: TextStyle(fontSize: 14, color: c.text),
                  decoration: const InputDecoration(hintText: 'Подпись к видео (необязательно)'),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _publishing ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        child: const Text('Отмена'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _publishing ? null : _publish,
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_publishing) ...[
                              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                _publishing ? (_status ?? 'Публикация…') : 'Опубликовать',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _productsWidget(OkiColors c) {
    if (_productsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (_productsError != null) {
      return Row(
        children: [
          Expanded(child: Text('Не удалось загрузить товары: $_productsError', style: TextStyle(fontSize: 12, color: c.muted))),
          TextButton(onPressed: () {
            setState(() {
              _productsLoading = true;
              _productsError = null;
            });
            _loadProducts();
          }, child: const Text('Повторить')),
        ],
      );
    }
    if (_products.isEmpty) {
      return Text(
        'Нет активных товаров — шопс можно опубликовать и без привязки к товару.',
        style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 150),
      child: ListView.separated(
        shrinkWrap: true,
        itemCount: _products.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (context, i) {
          final p = _products[i];
          final id = '${p['id'] ?? ''}';
          final active = _listingId == id;
          final image = p['images'] is List && (p['images'] as List).isNotEmpty ? '${(p['images'] as List).first}' : null;
          final price = num.tryParse('${p['price'] ?? 0}') ?? 0;
          return InkWell(
            onTap: _publishing ? null : () => setState(() => _listingId = active ? '' : id),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: active ? c.primaryContainer : c.low,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: active ? c.primary.withValues(alpha: 0.5) : c.outline.withValues(alpha: 0.6)),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: image == null
                          ? Icon(Icons.inventory_2_outlined, size: 16, color: c.muted)
                          : OkiImage(url: image, fallbackColor: c.container, icon: Icons.inventory_2_outlined, iconSize: 15),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${p['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
                        Text(formatPrice(price), style: TextStyle(fontSize: 11.5, color: c.muted)),
                      ],
                    ),
                  ),
                  if (active) Icon(Icons.check_circle_rounded, size: 17, color: c.primary),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
