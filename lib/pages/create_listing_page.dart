import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/app_config.dart';
import '../core/image_upload.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/rules_link.dart';

/// Описание шага визарда подачи объявления (`FALLBACK_STEPS` из `CreateListingPage.tsx`).
class _WizardStep {
  const _WizardStep(this.id, this.label, this.short, this.hint, this.icon);

  final String id;
  final String label;
  final String short;
  final String hint;
  final IconData icon;
}

const _steps = <_WizardStep>[
  _WizardStep('content', 'Название и описание', 'Описание', 'Расскажите о товаре так, чтобы его было легко найти.', Icons.description_outlined),
  _WizardStep('category', 'Категория', 'Раздел', 'ИИ предложит раздел по тексту, но выбрать можно любой.', Icons.grid_view_rounded),
  _WizardStep('photos', 'Фотографии', 'Фото', 'Добавьте фотографии и, при желании, видео.', Icons.camera_alt_outlined),
  _WizardStep('details', 'Характеристики и цена', 'Цена', 'Заполните параметры категории и укажите стоимость.', Icons.sell_outlined),
  _WizardStep('contacts', 'Город и контакты', 'Контакты', 'Покупатели увидят ваш город и способ связи.', Icons.location_on_outlined),
  _WizardStep('review', 'Проверка', 'Публикация', 'Проверьте объявление перед отправкой на модерацию.', Icons.visibility_outlined),
];

const _categoryLevelLabels = ['Раздел', 'Подраздел', 'Марка / тип', 'Уточнение', 'Дополнительно'];

const _currencySymbols = <String, String>{'RUB': '₽', 'USD': r'$', 'EUR': '€'};

const _currencyOptions = <(String, String)>[
  ('RUB', '₽ Рубль'),
  ('USD', r'$ Доллар'),
  ('EUR', '€ Евро'),
];

const _conditionOptions = <(String, String)>[
  ('', 'Не указано'),
  ('new', 'Новое'),
  ('used', 'Б/у'),
];

const _videoHosts = [
  'youtube.com', 'www.youtube.com', 'm.youtube.com', 'youtu.be',
  'vk.com', 'vk.ru', 'm.vk.com', 'rutube.ru', 'ok.ru', 't.me',
];

final _uploadsVideoPath = RegExp(r'^/uploads/[A-Za-z0-9._/-]+\.(mp4|webm|mov|m4v)$', caseSensitive: false);

bool _isValidVideoUrl(String raw) {
  final u = raw.trim();
  if (u.isEmpty) return true;
  if (RegExp(r'^/uploads/[A-Za-z0-9._-]+\.(mp4|webm|mov|m4v)$', caseSensitive: false).hasMatch(u)) return true;
  final uri = Uri.tryParse(u);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.userInfo.isNotEmpty) return false;
  final host = uri.host.toLowerCase();
  // uploadFile() возвращает абсолютный URL нашего сервера (/uploads/...mp4) —
  // это то же загруженное видео, разрешаем наравне с относительным путём.
  final apiHost = AppConfig.apiUri?.host.toLowerCase();
  final siteHost = AppConfig.siteHost;
  final ownHost =
      (siteHost.isNotEmpty && (host == siteHost || host == 'www.$siteHost')) ||
      (apiHost != null && apiHost.isNotEmpty && host == apiHost);
  if (ownHost && _uploadsVideoPath.hasMatch(uri.path)) {
    return true;
  }
  if (_videoHosts.contains(host)) return true;
  return host.endsWith('.youtube.com') ||
      host.endsWith('.vk.com') ||
      host.endsWith('.vk.ru') ||
      host.endsWith('.rutube.ru') ||
      host.endsWith('.ok.ru');
}

/// Подача объявления (и редактирование `/edit/:id`) — перенос `CreateListingPage.tsx`:
/// 6 шагов (категория → фото → описание → цена → контакты → проверка),
/// мобильный прогресс, валидация полей и публикация через `AppState`.
class CreateListingPage extends StatefulWidget {
  const CreateListingPage({super.key, this.editId});

  final String? editId;

  @override
  State<CreateListingPage> createState() => _CreateListingPageState();
}

class _CreateListingPageState extends State<CreateListingPage> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _oldPrice = TextEditingController();
  final _district = TextEditingController();
  final _phone = TextEditingController();
  final _videoUrl = TextEditingController();

  String _currency = 'RUB';
  String _condition = '';
  String _city = '';
  List<String> _images = [];
  List<Category> _categoryChain = [];
  bool _hidePhone = false;
  Map<String, String> _errors = {};
  bool _saving = false;
  bool _uploadingPhotos = false;
  int _photosUploading = 0;
  int _photosTotal = 0;
  bool _videoUploading = false;
  bool _schemaLoading = false;
  String? _schemaCategoryId;
  List<Map<String, dynamic>> _attributes = [];
  final Map<String, String> _attrValues = {};
  /// Отображаемые названия выбранных элементов справочников (id -> name).
  final Map<String, String> _attrDisplay = {};
  final Map<String, TextEditingController> _attrControllers = {};
  final Map<String, String> _attrErrors = {};
  int _step = 0;
  int _maxReached = 0;
  bool _hydrated = false;
  String? _resolvedEditId;
  Listing? _editing;
  bool _aiGenerating = false;
  bool _aiSuggesting = false;
  List<Map<String, dynamic>> _aiCategorySuggestions = const [];
  Map<String, String>? _pendingAttrs;
  Map<String, String>? _pendingAttrDisplay;
  bool _draftReady = false;
  bool _allowPop = false;
  Timer? _draftTimer;

  bool get _isEdit => widget.editId != null;

  @override
  void initState() {
    super.initState();
    for (final ctrl in [_title, _description, _price, _oldPrice, _district, _phone, _videoUrl]) {
      ctrl.addListener(_onDraftFieldChanged);
    }
  }

  void _onDraftFieldChanged() => _scheduleDraftSave();

  void _scheduleDraftSave() {
    if (_isEdit || !_draftReady || !mounted) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) unawaited(_saveDraftRemote());
    });
  }

  Map<String, dynamic> _draftPayload() {
    final cat = _selectedCategory();
    return <String, dynamic>{
      'title': _title.text,
      'description': _description.text,
      'price': _price.text,
      'old_price': _oldPrice.text,
      'currency': _currency,
      'condition': _condition,
      'city': _city,
      'district': _district.text,
      'phone': _phone.text,
      'video_url': _videoUrl.text,
      'images': _images,
      'hide_phone': _hidePhone,
      'category_path': [for (final c in _categoryChain) {'id': c.id, 'slug': c.slug, 'name': c.name}],
      if (cat != null) 'category_id': cat.id,
      if (cat != null) 'category_slug': cat.slug,
      'attr_values': Map<String, String>.of(_attrValues),
      'attr_display': Map<String, String>.of(_attrDisplay),
      'step': _step,
    };
  }

  Future<void> _saveDraftRemote() async {
    if (_isEdit || !mounted) return;
    final state = context.read<AppState>();
    if (!state.isLoggedIn) return;
    try {
      await state.api.saveListingDraft(payload: _draftPayload(), step: _steps[_step].id);
    } catch (_) {
      // Автосохранение не должно мешать заполнению формы.
    }
  }

  Future<void> _restoreDraft(AppState state) async {
    if (!state.isLoggedIn) return;
    try {
      final draft = await state.api.fetchListingDraft();
      if (!mounted || draft == null) return;
      final raw = draft['payload'];
      if (raw is! Map) return;
      final p = Map<String, dynamic>.from(raw);
      final chain = <Category>[];
      final rawPath = p['category_path'];
      if (rawPath is List) {
        for (final item in rawPath) {
          if (item is! Map) continue;
          final slug = '${item['slug'] ?? ''}';
          final id = '${item['id'] ?? ''}';
          final found = (slug.isNotEmpty ? state.categoryBySlug(slug) : null) ??
              (id.isNotEmpty ? state.categoryById(id) : null);
          if (found != null) chain.add(found);
        }
      }
      final attrsRaw = p['attr_values'];
      final displayRaw = p['attr_display'];
      final rawImages = p['images'];
      setState(() {
        _title.text = '${p['title'] ?? ''}';
        _description.text = '${p['description'] ?? ''}';
        _price.text = '${p['price'] ?? ''}';
        _oldPrice.text = '${p['old_price'] ?? ''}';
        _district.text = '${p['district'] ?? ''}';
        _phone.text = '${p['phone'] ?? ''}';
        _videoUrl.text = '${p['video_url'] ?? ''}';
        _currency = _currencySymbols.containsKey('${p['currency']}') ? '${p['currency']}' : 'RUB';
        _condition = (p['condition'] == 'new' || p['condition'] == 'used') ? '${p['condition']}' : '';
        final draftCity = '${p['city'] ?? ''}'.trim();
        _city = draftCity.isNotEmpty ? draftCity : state.city;
        _hidePhone = p['hide_phone'] == true;
        _images = rawImages is List
            ? rawImages.map((e) => '$e').where((e) => e.isNotEmpty).toList()
            : <String>[];
        _categoryChain = chain;
        if (attrsRaw is Map) {
          _pendingAttrs = attrsRaw.map((k, v) => MapEntry('$k', '$v'));
        }
        if (displayRaw is Map) {
          _pendingAttrDisplay = displayRaw.map((k, v) => MapEntry('$k', '$v'));
        }
        final step = int.tryParse('${p['step']}') ?? 0;
        _step = step.clamp(0, _steps.length - 1);
        _maxReached = _step;
      });
      if (mounted) showOkiToast(context, 'Восстановлен сохранённый черновик');
    } catch (_) {
      // Черновик необязателен — продолжаем с пустой формы.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hydrated) return;
    _hydrated = true;
    final state = context.read<AppState>();
    _city = state.city;
    final editId = widget.editId;
    if (editId != null) {
      Listing? found;
      for (final l in state.listings) {
        if (l.id == editId || l.slug == editId) {
          found = l;
          break;
        }
      }
      _editing = found;
      _resolvedEditId = found?.id ?? editId;
      if (found != null) {
        _title.text = found.title;
        _description.text = found.description;
        final p = found.price;
        _price.text = p == p.roundToDouble() ? p.toInt().toString() : p.toString();
        final op = found.oldPrice;
        if (op != null) _oldPrice.text = op == op.roundToDouble() ? op.toInt().toString() : op.toString();
        _currency = _currencySymbols.containsKey(found.currency) ? found.currency : 'RUB';
        _condition = (found.condition == 'new' || found.condition == 'used') ? found.condition : '';
        if (found.city.isNotEmpty) _city = found.city;
        _district.text = found.district ?? '';
        _phone.text = found.phone ?? '';
        _hidePhone = found.hidePhone;
        _images = List<String>.of(found.images);
        _categoryChain = _chainFor(state, found.categoryId, found.categorySlug);
      }
    }
    // Нельзя вызывать setState во время фазы построения (didChangeDependencies) —
    // загрузка схемы и восстановление черновика стартуют после первого кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (!_isEdit) await _restoreDraft(state);
      if (!mounted) return;
      _draftReady = true;
      await _loadSchema(_selectedCategory());
    });
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _title.dispose();
    _description.dispose();
    _price.dispose();
    _oldPrice.dispose();
    _district.dispose();
    _phone.dispose();
    _videoUrl.dispose();
    for (final ctrl in _attrControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  /// Загружает схему характеристик категории (`GET /classification/categories/:id/schema`).
  Future<void> _loadSchema(Category? cat) async {
    if (cat == null) return;
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) return;
    if (_schemaCategoryId == cat.id && (_schemaLoading || _attributes.isNotEmpty)) return;
    setState(() {
      _schemaCategoryId = cat.id;
      _schemaLoading = true;
      _attributes = [];
      _attrValues.clear();
      _attrDisplay.clear();
      _attrErrors.clear();
      for (final ctrl in _attrControllers.values) {
        ctrl.dispose();
      }
      _attrControllers.clear();
    });
    try {
      final data = await state.api.fetchCategorySchema(cat.id, includeArchived: _isEdit);
      if (!mounted || _schemaCategoryId != cat.id) return;
      final list = <Map<String, dynamic>>[];
      final rawAttrs = data['attributes'];
      if (rawAttrs is List) {
        for (final a in rawAttrs) {
          if (a is! Map) continue;
          final m = Map<String, dynamic>.from(a);
          if (m['is_archived'] == true || m['show_in_form'] == false) continue;
          final key = '${m['key'] ?? ''}';
          if (key.isEmpty) continue;
          list.add(m);
        }
      }
      final pendingAttrs = _pendingAttrs;
      final pendingDisplay = _pendingAttrDisplay;
      _pendingAttrs = null;
      _pendingAttrDisplay = null;
      setState(() {
        _schemaLoading = false;
        _attributes = list;
        if (pendingAttrs != null && pendingAttrs.isNotEmpty) {
          _attrValues
            ..clear()
            ..addAll(pendingAttrs);
        }
        if (pendingDisplay != null && pendingDisplay.isNotEmpty) {
          _attrDisplay
            ..clear()
            ..addAll(pendingDisplay);
        }
      });
    } catch (_) {
      if (!mounted || _schemaCategoryId != cat.id) return;
      setState(() {
        _schemaLoading = false;
        _attributes = [];
      });
    }
  }

  // ─────────────────────────────── Данные ───────────────────────────────

  List<Category> _chainFor(AppState state, String? id, String? slug) {
    bool matches(Category c) =>
        (id != null && id.isNotEmpty && c.id == id) ||
        (slug != null && slug.isNotEmpty && c.slug == slug);
    List<Category>? walk(Category node, List<Category> path) {
      final next = [...path, node];
      if (matches(node)) return next;
      for (final child in node.children) {
        final found = walk(child, next);
        if (found != null) return found;
      }
      return null;
    }
    for (final root in state.rootCategories) {
      final found = walk(root, const []);
      if (found != null) return found;
    }
    return const [];
  }

  Category? _selectedCategory() => _categoryChain.isEmpty ? null : _categoryChain.last;

  /// «Сгенерировать текст с ИИ»: заполняет название и описание.
  Future<void> _generateWithAi() async {
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Войдите, чтобы использовать ИИ', error: true);
      return;
    }
    setState(() => _aiGenerating = true);
    try {
      final res = await state.api.generateListingText(
        title: _title.text.trim(),
        description: _description.text.trim(),
        categoryName: _selectedCategory()?.name,
      );
      final nextTitle = (res['title'] ?? '').toString().trim();
      final nextDescription = (res['description'] ?? '').toString().trim();
      if (nextTitle.isNotEmpty) _title.text = nextTitle;
      if (nextDescription.isNotEmpty) _description.text = nextDescription;
      if (mounted) showOkiToast(context, 'Текст объявления готов');
    } on ApiException catch (e) {
      if (mounted) showOkiToast(context, e.message, error: true);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _aiGenerating = false);
    }
  }

  /// «ИИ рекомендует категорию» по уже введённым названию и описанию.
  Future<void> _suggestWithAi() async {
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Войдите, чтобы использовать ИИ', error: true);
      return;
    }
    setState(() => _aiSuggesting = true);
    try {
      final suggestions = await state.api.suggestCategory(
        title: _title.text.trim(),
        description: _description.text.trim(),
      );
      if (!mounted) return;
      setState(() => _aiCategorySuggestions = suggestions);
      if (suggestions.isEmpty) {
        showOkiToast(context, 'Не удалось подобрать категорию — выберите вручную', error: true);
      }
    } on ApiException catch (e) {
      if (mounted) showOkiToast(context, e.message, error: true);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _aiSuggesting = false);
    }
  }

  void _applyAiSuggestion(Map<String, dynamic> suggestion, AppState state) {
    final raw = suggestion['path'];
    final chain = <Category>[];
    if (raw is List) {
      for (final p in raw) {
        if (p is! Map) continue;
        final cat = state.categoryById(p['id']?.toString());
        if (cat != null) chain.add(cat);
      }
    }
    if (chain.isEmpty) return;
    setState(() {
      _categoryChain = chain;
      _aiCategorySuggestions = const [];
      _errors = {..._errors}..remove('category');
    });
    _loadSchema(_selectedCategory());
  }

  String get _categoryPath => _categoryChain.map((c) => c.name).join(' / ');

  String get _conditionLabel {
    switch (_condition) {
      case 'new':
        return 'Новое';
      case 'used':
        return 'Б/у';
      default:
        return '';
    }
  }

  String get _priceLabel {
    final p = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    if (p == null || p < 0) return '';
    final num n = p == p.roundToDouble() ? p.toInt() : p;
    final text = formatNumber(n is int ? n : p.truncateToDouble() == p ? p.toInt() : n);
    return '$text ${_currencySymbols[_currency] ?? ''}'.trim();
  }

  List<String> _keysForStep(int index) {
    switch (_steps[index].id) {
      case 'category':
        return const ['category'];
      case 'photos':
        return const ['images', 'video_url'];
      case 'content':
        return const ['title', 'description'];
      case 'details':
        return const ['price', 'attributes'];
      case 'contacts':
        return const ['city', 'phone'];
      default:
        return const [];
    }
  }

  Map<String, String> _collectErrors() {
    final errs = <String, String>{};
    final title = _title.text.trim();
    if (title.length < 5) {
      errs['title'] = 'Заголовок должен быть не менее 5 символов';
    } else if (title.length > 100) {
      errs['title'] = 'Заголовок слишком длинный (макс 100 символов)';
    }
    if (_description.text.trim().length < 10) {
      errs['description'] = 'Описание должно быть не менее 10 символов';
    }
    final p = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    if (_price.text.trim().isEmpty || p == null || p < 0) {
      errs['price'] = 'Укажите цену';
    }
    if (_categoryChain.isEmpty) errs['category'] = 'Выберите категорию';
    if (_city.trim().isEmpty) errs['city'] = 'Выберите город';
    if (_images.isEmpty) errs['images'] = 'Добавьте хотя бы одно фото';
    final video = _videoUrl.text.trim();
    if (!_isValidVideoUrl(video)) {
      errs['video_url'] = 'Разрешены YouTube, VK, Rutube, OK, Telegram или загруженное видео';
    }
    final phone = _phone.text.trim();
    if (phone.isNotEmpty && !RegExp(r'^[+\d][\d\s()-]{6,}$').hasMatch(phone)) {
      errs['phone'] = 'Проверьте номер телефона';
    }
    final missingAttrs = <String>[];
    final attrErrs = <String, String>{};
    for (final a in _attributes) {
      if (a['is_required'] != true) continue;
      final key = '${a['key'] ?? ''}';
      if (key.isEmpty) continue;
      final type = '${a['type'] ?? 'text'}';
      final val = (_attrValues[key] ?? '').trim();
      final empty = (type == 'checkbox' || type == 'switch') ? false : val.isEmpty;
      if (empty) {
        final label = '${a['label'] ?? key}';
        missingAttrs.add(label);
        attrErrs[key] = 'Заполните поле «$label»';
      }
    }
    _attrErrors
      ..clear()
      ..addAll(attrErrs);
    if (missingAttrs.isNotEmpty) {
      errs['attributes'] = 'Заполните обязательные характеристики: ${missingAttrs.join(', ')}';
    }
    return errs;
  }

  /// Значения характеристик → `filters` для API (как `toApiFilters` из веб-версии).
  Map<String, dynamic> _buildFilters() {
    final out = <String, dynamic>{};
    for (final a in _attributes) {
      final key = '${a['key'] ?? ''}';
      if (key.isEmpty) continue;
      final type = '${a['type'] ?? 'text'}';
      final raw = (_attrValues[key] ?? '').trim();
      if (raw.isEmpty) continue;
      if (type == 'number' || type == 'range') {
        final n = double.tryParse(raw.replaceAll(',', '.'));
        out[key] = n == null ? raw : (n == n.roundToDouble() ? n.toInt() : n);
      } else if (type == 'checkbox' || type == 'switch') {
        out[key] = raw == 'true';
      } else if (type == 'multiselect') {
        final parts = raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        if (parts.isNotEmpty) out[key] = parts;
      } else {
        out[key] = raw;
      }
    }
    return out;
  }

  void _clearError(String key) {
    if (_errors.containsKey(key)) {
      setState(() => _errors = {..._errors}..remove(key));
    }
  }

  // ─────────────────────────────── Навигация по шагам ───────────────────────────────

  void _goToStep(int index) {
    if (index < 0 || index >= _steps.length || index > _maxReached) return;
    FocusScope.of(context).unfocus();
    setState(() => _step = index);
    _scheduleDraftSave();
  }

  bool get _busyUploading => _uploadingPhotos || _videoUploading;

  void _goNext() {
    if (_busyUploading) {
      showOkiToast(context, 'Дождитесь окончания загрузки файлов', error: true);
      return;
    }
    final local = _collectErrors();
    final keys = _keysForStep(_step);
    final stepErrs = <String, String>{
      for (final k in keys)
        if (local.containsKey(k)) k: local[k]!,
    };
    if (stepErrs.isNotEmpty) {
      setState(() => _errors = {..._errors, ...stepErrs});
      showOkiToast(context, 'Заполните обязательные поля этого шага', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _errors = {..._errors}..removeWhere((k, _) => keys.contains(k));
      final next = _step + 1 < _steps.length ? _step + 1 : _steps.length - 1;
      _step = next;
      if (next > _maxReached) _maxReached = next;
    });
    _scheduleDraftSave();
  }

  Future<void> _publish(AppState state, {bool asDraft = false}) async {
    if (_busyUploading) {
      showOkiToast(context, 'Дождитесь окончания загрузки файлов', error: true);
      return;
    }
    final category = _selectedCategory();
    if (asDraft) {
      // Черновик можно сохранить с неполными данными, но название и категория
      // нужны, чтобы запись объявления корректно создалась на сервере.
      if (_title.text.trim().isEmpty || category == null) {
        showOkiToast(context, 'Для черновика укажите название и категорию', error: true);
        return;
      }
    } else {
      final errs = _collectErrors();
      if (errs.isNotEmpty) {
        setState(() => _errors = errs);
        showOkiToast(context, 'Проверьте правильность заполнения', error: true);
        for (var i = 0; i < _steps.length - 1; i++) {
          if (_keysForStep(i).any(errs.containsKey)) {
            setState(() {
              _step = i;
              if (i > _maxReached) _maxReached = i;
            });
            break;
          }
        }
        return;
      }
    }
    if (category == null) return;
    final price = double.tryParse(_price.text.trim().replaceAll(',', '.')) ?? 0;
    final oldPrice = double.tryParse(_oldPrice.text.trim().replaceAll(',', '.'));
    final phone = _phone.text.trim();
    final district = _district.text.trim();
    FocusScope.of(context).unfocus();
    setState(() {
      _errors = {};
      _saving = true;
    });
    try {
      final Listing saved;
      if (_isEdit) {
        final prev = _editing;
        saved = await state.updateListing(
          _resolvedEditId ?? widget.editId!,
          title: _title.text.trim(),
          description: _description.text.trim(),
          price: price,
          oldPrice: oldPrice,
          category: category,
          city: _city.trim(),
          condition: _condition,
          phone: phone.isEmpty ? null : phone,
          district: district.isEmpty ? null : district,
          images: _images,
          hidePhone: _hidePhone,
          isUrgent: prev?.isUrgent ?? false,
          isHighlighted: prev?.isHighlighted ?? false,
          isFeatured: prev?.isFeatured ?? false,
          currency: _currency,
          videoUrl: _videoUrl.text.trim(),
          filters: _buildFilters(),
          status: asDraft ? 'draft' : 'pending',
        );
      } else {
        saved = await state.createListing(
          title: _title.text.trim(),
          description: _description.text.trim(),
          price: price,
          oldPrice: oldPrice,
          category: category,
          city: _city.trim(),
          condition: _condition,
          phone: phone.isEmpty ? null : phone,
          district: district.isEmpty ? null : district,
          images: _images,
          hidePhone: _hidePhone,
          currency: _currency,
          videoUrl: _videoUrl.text.trim(),
          filters: _buildFilters(),
          status: asDraft ? 'draft' : 'pending',
        );
      }
      // Публикация (или сохранение в черновики) завершена — серверный
      // автосохранённый черновик больше не нужен.
      try {
        await state.api.deleteListingDraft(listingId: _isEdit ? _resolvedEditId : null);
      } catch (_) {}
      _draftTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _allowPop = true;
      });
      if (asDraft) {
        showOkiToast(context, 'Сохранено в черновики');
        Navigator.of(context).pushReplacementNamed('/dashboard/listings?status=draft');
        return;
      }
      showOkiToast(
        context,
        _isEdit
            ? 'Объявление обновлено'
            : (saved.status == 'pending' ? 'Объявление отправлено на модерацию' : 'Объявление опубликовано'),
      );
      Navigator.of(context).pushReplacementNamed('/product/${saved.slug}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ─────────────────────────────── Фото ───────────────────────────────

  /// Выбор фотографий с устройства (системная галерея) и загрузка на сервер
  /// через `POST /upload`.
  Future<void> _pickPhotos() async {
    if (_uploadingPhotos) return;
    if (_images.length >= 10) {
      showOkiToast(context, 'Достигнут лимит — 10 фотографий', error: true);
      return;
    }
    final remaining = 10 - _images.length;
    List<XFile> picked;
    try {
      if (remaining == 1) {
        final one = await pickGalleryImage();
        picked = one == null ? <XFile>[] : [one];
      } else {
        picked = await pickGalleryImages(limit: remaining);
      }
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
      return;
    }
    if (picked.isEmpty || !mounted) return;
    if (picked.length > remaining) picked = picked.take(remaining).toList();
    final state = context.read<AppState>();
    setState(() {
      _uploadingPhotos = true;
      _photosTotal = picked.length;
      _photosUploading = 0;
    });
    var failed = 0;
    String? lastError;
    var done = 0;
    // Грузим фото параллельно, но сохраняем порядок выбора: результат
    // каждого файла кладём в его ячейку массива.
    final urls = List<String?>.filled(picked.length, null);
    await Future.wait(List.generate(picked.length, (i) async {
      try {
        final url = await uploadPickedFile(state: state, file: picked[i]);
        if (url.isEmpty) throw StateError('Сервер не вернул ссылку на фото');
        urls[i] = url;
      } catch (e) {
        failed++;
        lastError = errorMessage(e);
      } finally {
        done++;
        if (mounted) setState(() => _photosUploading = done);
      }
    }));
    if (!mounted) return;
    var added = 0;
    setState(() {
      for (final url in urls.whereType<String>()) {
        if (_images.length < 10 && !_images.contains(url)) {
          _images = [..._images, url];
          added++;
        }
      }
      if (added > 0) _errors = {..._errors}..remove('images');
      _uploadingPhotos = false;
      _photosUploading = 0;
      _photosTotal = 0;
    });
    if (added > 0) _scheduleDraftSave();
    if (failed > 0) {
      final err = lastError;
      final suffix = err == null || err.isEmpty ? '' : ': $err';
      showOkiToast(context, added > 0 ? 'Загружено фото: $added, не удалось: $failed' : 'Не удалось загрузить фото$suffix', error: true);
    } else if (added > 0) {
      showOkiToast(context, added == 1 ? 'Фото загружено' : 'Загружено фото: $added');
    }
  }

  /// Выбор видео с устройства и загрузка через `POST /upload` (как `handleVideoFile`).
  Future<void> _pickVideo() async {
    if (_videoUploading) return;
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Загрузка видео файлом недоступна без входа — укажите ссылку', error: true);
      return;
    }
    XFile? file;
    try {
      file = await pickGalleryVideo();
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
      return;
    }
    if (file == null || !mounted) return;
    setState(() => _videoUploading = true);
    try {
      final url = await uploadPickedFile(state: state, file: file);
      if (!mounted) return;
      setState(() {
        _videoUrl.text = url;
        _errors = {..._errors}..remove('video_url');
        _videoUploading = false;
      });
      showOkiToast(context, 'Видео загружено');
    } catch (e) {
      if (!mounted) return;
      setState(() => _videoUploading = false);
      showOkiToast(context, 'Не удалось загрузить видео: ${errorMessage(e)}', error: true);
    }
  }

  void _removeImage(int index) {
    setState(() => _images = [..._images]..removeAt(index));
    _scheduleDraftSave();
  }

  void _moveImage(int index, int dir) {
    final next = index + dir;
    if (next < 0 || next >= _images.length) return;
    setState(() {
      final list = [..._images];
      final tmp = list[index];
      list[index] = list[next];
      list[next] = tmp;
      _images = list;
    });
    _scheduleDraftSave();
  }

  void _reorderImage(int from, int to) {
    if (from == to || from < 0 || to < 0 || from >= _images.length || to >= _images.length) return;
    setState(() {
      final list = [..._images];
      final item = list.removeAt(from);
      list.insert(to, item);
      _images = list;
    });
    HapticFeedback.mediumImpact();
    _scheduleDraftSave();
  }

  // ─────────────────────────────── Категория ───────────────────────────────

  void _selectCategory(int index, Category? cat) {
    final prevId = _schemaCategoryId;
    setState(() {
      final next = _categoryChain.take(index).toList();
      if (cat != null) next.add(cat);
      _categoryChain = next;
      _errors = {..._errors}..remove('category');
    });
    _scheduleDraftSave();
    final selected = _selectedCategory();
    if (selected == null) {
      if (prevId != null) {
        setState(() {
          _schemaCategoryId = null;
          _schemaLoading = false;
          _attributes = [];
          _attrValues.clear();
          _attrErrors.clear();
          for (final ctrl in _attrControllers.values) {
            ctrl.dispose();
          }
          _attrControllers.clear();
        });
      }
      return;
    }
    // Уточнение подкатегории меняет набор характеристик — перезагружаем схему.
    if (_schemaCategoryId != selected.id) _loadSchema(selected);
  }

  // ─────────────────────────────── UI ───────────────────────────────

  bool get _hasDraftContent =>
      _categoryChain.isNotEmpty ||
      _images.isNotEmpty ||
      _title.text.trim().isNotEmpty ||
      _description.text.trim().isNotEmpty ||
      _price.text.trim().isNotEmpty ||
      _videoUrl.text.trim().isNotEmpty;

  void _finishPop() {
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  /// Системная кнопка «Назад»: новое объявление не теряем — сохраняем
  /// черновик перед выходом. Редактирование существующего закрываем сразу.
  Future<void> _handleBack() async {
    if (_allowPop || _saving) return;
    if (_isEdit || !_hasDraftContent) {
      _finishPop();
      return;
    }
    _draftTimer?.cancel();
    await _saveDraftRemote();
    if (!mounted) return;
    showOkiToast(context, 'Черновик сохранён');
    _finishPop();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (!state.isLoggedIn) {
      return const AppShell(
        activePath: '/create',
        showBottomNav: false,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }
    final c = context.oki;
    final step = _steps[_step];

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_handleBack());
      },
      child: AppShell(
      activePath: '/create',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 14, OkiMetrics.pagePadding, 28),
        children: [
          // Хлебные крошки
          Row(
            children: [
              InkWell(
                onTap: () {
                  final nav = Navigator.of(context);
                  if (nav.canPop()) {
                    nav.pop();
                  } else {
                    nav.pushReplacementNamed('/dashboard');
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('Кабинет', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                ),
              ),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.chevron_right_rounded, size: 16, color: c.muted)),
              Expanded(
                child: Text(
                  _isEdit ? 'Редактирование' : 'Новое объявление',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(_isEdit ? 'Редактирование' : 'Новая публикация', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 6),
          Text(
            _isEdit ? 'Редактировать объявление' : 'Подать объявление',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -1.1, height: 1.12, color: c.text),
          ),
          const SizedBox(height: 7),
          Text(
            'Заполните информацию — после проверки объявление появится в поиске.',
            style: TextStyle(fontSize: 13.5, height: 1.45, color: c.muted),
          ),
          const SizedBox(height: 2),
          const RulesLink(),
          const SizedBox(height: 10),
          _buildStepper(c),
          const SizedBox(height: 14),
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(13)),
                      child: Icon(step.icon, size: 21, color: c.onContainer),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Шаг ${_step + 1} из ${_steps.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                          const SizedBox(height: 3),
                          Text(step.label, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.2, color: c.text)),
                          const SizedBox(height: 4),
                          Text(step.hint, style: TextStyle(fontSize: 13, height: 1.45, color: c.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
                const SizedBox(height: 16),
                _buildStepBody(c, state, step.id),
                const SizedBox(height: 18),
                Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
                const SizedBox(height: 14),
                _buildActions(c, state),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildStepper(OkiColors c) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.outline.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Шаг ', style: TextStyle(fontSize: 13.5, color: c.muted)),
              Text('${_step + 1}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.text)),
              Text(' из ${_steps.length}', style: TextStyle(fontSize: 13.5, color: c.muted)),
              const Spacer(),
              Text(
                '${(((_step + 1) / _steps.length) * 100).round()}%',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.primary),
              ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (_step + 1) / _steps.length,
              minHeight: 6,
              backgroundColor: c.container,
              valueColor: AlwaysStoppedAnimation<Color>(c.primary),
            ),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < _steps.length; i++)
                _stepChip(c, i, active: i == _step, done: i != _step && i <= _maxReached && i < _step, reachable: i <= _maxReached),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepChip(OkiColors c, int index, {required bool active, required bool done, required bool reachable}) {
    final bg = active ? c.primaryContainer : c.low;
    final fg = active ? c.onContainer : (reachable ? c.text : c.muted);
    final border = active ? c.primary : c.outline.withValues(alpha: 0.6);
    return InkWell(
      onTap: reachable ? () => _goToStep(index) : null,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: Border.all(color: border)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 17,
              height: 17,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? c.primary : (done ? c.successBg : (reachable ? c.container : c.low)),
                shape: BoxShape.circle,
              ),
              child: done
                  ? Icon(Icons.check_rounded, size: 11, color: c.success)
                  : Text(
                      '${index + 1}',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: active ? c.onPrimary : (reachable ? c.text : c.muted)),
                    ),
            ),
            const SizedBox(width: 5),
            Text(
              _steps[index].short,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepBody(OkiColors c, AppState state, String id) {
    switch (id) {
      case 'category':
        return _buildCategoryStep(c, state);
      case 'photos':
        return _buildPhotosStep(c);
      case 'content':
        return _buildContentStep(c);
      case 'details':
        return _buildDetailsStep(c);
      case 'contacts':
        return _buildContactsStep(c, state);
      default:
        return _buildReviewStep(c);
    }
  }

  // ── Поля ──

  Widget _field({
    required OkiColors c,
    required String label,
    required Widget child,
    bool requiredField = false,
    String? optionalNote,
    String? error,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
            if (requiredField) Text(' *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.error)),
            if (optionalNote != null)
              Text('  $optionalNote', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w400, color: c.muted)),
          ],
        ),
        const SizedBox(height: 7),
        child,
        if (error != null) ...[
          const SizedBox(height: 5),
          Text(error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error, height: 1.35)),
        ],
        if (hint != null) ...[
          const SizedBox(height: 5),
          Text(hint, style: TextStyle(fontSize: 11.5, color: c.muted, height: 1.45)),
        ],
      ],
    );
  }

  Widget _dropdown({
    required OkiColors c,
    required String value,
    required List<(String, String)> options,
    required ValueChanged<String?> onChanged,
    String? error,
  }) {
    final safeValue = options.any((o) => o.$1 == value) ? value : options.first.$1;
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: error != null ? c.error : c.outline),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: safeValue,
          isExpanded: true,
          isDense: true,
          icon: Icon(Icons.expand_more_rounded, size: 21, color: c.muted),
          dropdownColor: c.card,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.text),
          onChanged: onChanged,
          items: [
            for (final o in options)
              DropdownMenuItem<String>(
                value: o.$1,
                child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
    );
  }

  // ── Шаг 1: Категория ──

  Widget _buildCategoryStep(OkiColors c, AppState state) {
    final roots = state.rootCategories;
    final selectedRootId = _categoryChain.isNotEmpty ? _categoryChain[0].id : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Выберите раздел', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.text)),
        const SizedBox(height: 4),
        Text('От раздела зависят параметры, которые увидят покупатели.', style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted)),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final cat in roots)
                  SizedBox(
                    width: w,
                    child: _CategoryTile(
                      category: cat,
                      selected: selectedRootId == cat.id,
                      onTap: () => _selectCategory(0, _categoryChain.isNotEmpty && _categoryChain[0].id == cat.id ? null : cat),
                    ),
                  ),
              ],
            );
          },
        ),
        if (_errors['category'] != null) ...[
          const SizedBox(height: 8),
          Text(_errors['category']!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error)),
        ],
        // Уточняющие уровни (подкатегории)
        for (var level = 0; level < _categoryChain.length; level++) ..._categoryChildrenLevels(c, state, level),
        if (_categoryChain.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Text.rich(
              TextSpan(
                style: TextStyle(fontSize: 12.5, height: 1.4, color: c.onContainer),
                children: [
                  const TextSpan(text: 'Выбрано: ', style: TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: _categoryPath),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _aiSuggesting ? null : _suggestWithAi,
          icon: _aiSuggesting
              ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
              : Icon(Icons.auto_awesome_rounded, size: 17, color: c.primary),
          label: const Text('ИИ подберёт категорию'),
        ),
        if (_aiCategorySuggestions.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final s in _aiCategorySuggestions.take(3)) ...[
            Builder(builder: (context) {
              final path = s['path'] is List
                  ? (s['path'] as List)
                      .whereType<Map>()
                      .map((p) => (p['name'] ?? '').toString())
                      .where((x) => x.isNotEmpty)
                      .join(' / ')
                  : '';
              final confidence = double.tryParse('${s['confidence'] ?? 0}') ?? 0;
              final reason = (s['reason'] ?? '').toString();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.low,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: c.outline.withValues(alpha: 0.7)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      path.isEmpty ? 'Категория' : path,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text),
                    ),
                    if (reason.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(reason, style: TextStyle(fontSize: 11.5, height: 1.4, color: c.muted)),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          'Уверенность ${(confidence * 100).round()}%',
                          style: TextStyle(fontSize: 11, color: c.muted),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => _applyAiSuggestion(s, state),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text('Выбрать'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ],
    );
  }

  List<Widget> _categoryChildrenLevels(OkiColors c, AppState state, int level) {
    if (level >= _categoryChain.length) return const [];
    final parent = _categoryChain[level];
    final children = state.childrenOf(parent);
    if (children.isEmpty) return const [];
    final selectedId = level + 1 < _categoryChain.length ? _categoryChain[level + 1].id : '';
    final label = level + 1 < _categoryLevelLabels.length ? _categoryLevelLabels[level + 1] : 'Уровень ${level + 2}';
    final options = <(String, String)>[
      ('', 'Не выбрано'),
      for (final ch in children) (ch.id, ch.name),
    ];
    return [
      const SizedBox(height: 12),
      _field(
        c: c,
        label: label,
        optionalNote: 'необязательно',
        child: _dropdown(
          c: c,
          value: selectedId,
          options: options,
          onChanged: (v) {
            if (v == null || v.isEmpty) {
              _selectCategory(level + 1, null);
            } else {
              Category? picked;
              for (final ch in children) {
                if (ch.id == v) {
                  picked = ch;
                  break;
                }
              }
              if (picked != null) _selectCategory(level + 1, picked);
            }
          },
        ),
      ),
    ];
  }

  // ── Шаг 2: Фотографии ──

  Widget _buildPhotosStep(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'До 10 фотографий. Первое фото будет главным.',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text),
        ),
        const SizedBox(height: 4),
        Text(
          'Сделайте главное фото при дневном свете — так объявление заметнее. Фото должны соответствовать товару. Долгое нажатие на фото — переставить.',
          style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final w = (constraints.maxWidth - gap * 2) / 3;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < _images.length; i++)
                  SizedBox(
                    width: w,
                    child: DragTarget<int>(
                      onWillAcceptWithDetails: (details) => details.data != i,
                      onAcceptWithDetails: (details) => _reorderImage(details.data, i),
                      builder: (context, candidateData, rejectedData) {
                        final hovering = candidateData.isNotEmpty;
                        final tile = _PhotoTile(
                          url: _images[i],
                          isMain: i == 0,
                          isFirst: i == 0,
                          isLast: i == _images.length - 1,
                          onRemove: () => _removeImage(i),
                          onMoveLeft: () => _moveImage(i, -1),
                          onMoveRight: () => _moveImage(i, 1),
                        );
                        return AnimatedScale(
                          scale: hovering ? 1.04 : 1.0,
                          duration: const Duration(milliseconds: 140),
                          child: LongPressDraggable<int>(
                            data: i,
                            delay: const Duration(milliseconds: 220),
                            feedback: Material(
                              color: Colors.transparent,
                              child: SizedBox(
                                width: w,
                                height: w,
                                child: Opacity(
                                  opacity: 0.88,
                                  child: _PhotoTile(
                                    url: _images[i],
                                    isMain: i == 0,
                                    isFirst: i == 0,
                                    isLast: _images.length == 1,
                                    onRemove: () {},
                                    onMoveLeft: () {},
                                    onMoveRight: () {},
                                  ),
                                ),
                              ),
                            ),
                            childWhenDragging: Opacity(opacity: 0.3, child: tile),
                            child: Container(
                              decoration: hovering
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: c.primary, width: 2),
                                    )
                                  : null,
                              child: tile,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (_images.length < 10)
                  SizedBox(
                    width: w,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Material(
                        color: c.low,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: c.outline.withValues(alpha: 0.8)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _uploadingPhotos ? null : _pickPhotos,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_uploadingPhotos)
                                SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2.2, color: c.primary),
                                )
                              else
                                Icon(Icons.add_photo_alternate_outlined, size: 24, color: c.primary),
                              const SizedBox(height: 5),
                              Text(
                                _uploadingPhotos ? 'Загрузка…' : 'Добавить',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.text),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _uploadingPhotos ? '$_photosUploading из $_photosTotal' : '${_images.length}/10',
                                style: TextStyle(fontSize: 10.5, color: c.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (_errors['images'] != null) ...[
          const SizedBox(height: 8),
          Text(_errors['images']!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error)),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: c.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Нажмите «Добавить», чтобы выбрать фото с устройства. JPG, PNG или WebP до 5 МБ. Порядок можно менять стрелками на плитке.',
                style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
        const SizedBox(height: 16),
        _field(
          c: c,
          label: 'Ссылка на видео',
          optionalNote: 'необязательно',
          error: _errors['video_url'],
          child: TextField(
            controller: _videoUrl,
            keyboardType: TextInputType.url,
            style: TextStyle(fontSize: 14, color: c.text),
            decoration: const InputDecoration(hintText: 'https://www.youtube.com/watch?v=… или /uploads/video.mp4'),
            onChanged: (_) => _clearError('video_url'),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _videoUploading ? null : _pickVideo,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.centerLeft,
          ),
          icon: _videoUploading
              ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
              : Icon(Icons.video_library_outlined, size: 17, color: c.primary),
          label: Text(
            _videoUploading ? 'Загрузка видео…' : 'Загрузить видео файлом',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _videoUploading ? c.muted : c.text),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _videoUploading
              ? 'Загрузка…'
              : 'MP4, WebM или MOV до 500 МБ. Файл сохранится в медиа объявления. Также можно указать ссылку YouTube, VK, Rutube, OK или Telegram.',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
        ),
      ],
    );
  }

  // ── Шаг 3: Название и описание ──

  Widget _buildContentStep(OkiColors c) {
    final titleLen = _title.text.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          c: c,
          label: 'Название объявления',
          requiredField: true,
          child: TextField(
            controller: _title,
            maxLength: 100,
            textInputAction: TextInputAction.next,
            style: TextStyle(fontSize: 14, color: c.text),
            decoration: const InputDecoration(hintText: 'Например: iPhone 15 Pro 256GB', counterText: ''),
            onChanged: (_) {
              setState(() {
                if (_errors.containsKey('title')) _errors = {..._errors}..remove('title');
              });
            },
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: _errors['title'] != null
                  ? Text(_errors['title']!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error, height: 1.35))
                  : const SizedBox.shrink(),
            ),
            const SizedBox(width: 8),
            Text('$titleLen/100', style: TextStyle(fontSize: 11.5, color: c.muted)),
          ],
        ),
        const SizedBox(height: 14),
        _field(
          c: c,
          label: 'Описание',
          requiredField: true,
          error: _errors['description'],
          child: TextField(
            controller: _description,
            minLines: 6,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            style: TextStyle(fontSize: 14, height: 1.45, color: c.text),
            decoration: const InputDecoration(
              hintText: 'Подробно опишите товар или услугу: состояние, характеристики, причины продажи…',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => _clearError('description'),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Минимум 10 символов. Укажите модель, размер, комплектацию и состояние — так покупатели быстрее найдут объявление.',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _aiGenerating ? null : _generateWithAi,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
            icon: _aiGenerating
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
                : Icon(Icons.auto_awesome_rounded, size: 17, color: c.primary),
            label: Text(_aiGenerating ? 'ИИ пишет текст…' : 'Сгенерировать текст с ИИ'),
          ),
        ),
      ],
    );
  }

  // ── Шаг 4: Характеристики и цена ──

  Widget _buildDetailsStep(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: _field(
                c: c,
                label: 'Стоимость',
                requiredField: true,
                error: _errors['price'],
                child: TextField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
                  decoration: const InputDecoration(hintText: '0'),
                  onChanged: (_) => _clearError('price'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _field(
                c: c,
                label: 'Валюта',
                child: _dropdown(
                  c: c,
                  value: _currency,
                  options: _currencyOptions,
                  onChanged: (v) => setState(() => _currency = v ?? 'RUB'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _field(
          c: c,
          label: 'Старая цена (необязательно)',
          child: TextField(
            controller: _oldPrice,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
            decoration: const InputDecoration(hintText: 'Показывается зачёркнутой, если выше текущей'),
          ),
        ),
        if (_priceLabel.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.sell_outlined, size: 15, color: c.primary),
              const SizedBox(width: 6),
              Text('Цена в объявлении: ', style: TextStyle(fontSize: 12.5, color: c.muted)),
              Text(_priceLabel, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.text)),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
        const SizedBox(height: 16),
        Text('Состояние', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
        const SizedBox(height: 8),
        _conditionSegment(c),
        const SizedBox(height: 12),
        Text(
          _condition.isEmpty || _condition == 'new' || _condition == 'used'
              ? 'Состояние увидят покупатели в карточке объявления.'
              : '',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
        ),
        if (_schemaLoading || _attributes.isNotEmpty) ...[
          const SizedBox(height: 18),
          Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Характеристики категории', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
              const SizedBox(width: 8),
              if (_schemaLoading)
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          if (_attributes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Используются в фильтрах поиска и карточке объявления.', style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted)),
            const SizedBox(height: 12),
            for (final a in _attributes) ...[
              _attributeField(c, a),
              const SizedBox(height: 12),
            ],
          ],
          if (_errors['attributes'] != null)
            Text(_errors['attributes']!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error)),
        ],
      ],
    );
  }

  Widget _attributeField(OkiColors c, Map<String, dynamic> a) {
    final key = '${a['key'] ?? ''}';
    final label = '${a['label'] ?? key}';
    final type = '${a['type'] ?? 'text'}';
    final required = a['is_required'] == true;
    final unit = a['unit'] == null ? '' : '${a['unit']}';
    final placeholder = a['placeholder'] == null ? null : '${a['placeholder']}';
    final value = _attrValues[key] ?? '';
    final err = _attrErrors[key];

    if (type == 'checkbox' || type == 'switch') {
      final checked = value == 'true';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                _attrValues[key] = checked ? '' : 'true';
                _attrErrors.remove(key);
              });
            },
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: checked,
                      onChanged: (v) => setState(() {
                        _attrValues[key] = (v ?? false) ? 'true' : '';
                        _attrErrors.remove(key);
                      }),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(label, style: TextStyle(fontSize: 13.5, color: c.text))),
                ],
              ),
            ),
          ),
          if (err != null) Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(err, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error)),
          ),
        ],
      );
    }

    final optionsRaw = a['options'];
    final options = <(String, String)>[];
    if (optionsRaw is List) {
      for (final o in optionsRaw) {
        if (o is Map) {
          final v = '${o['value'] ?? ''}';
          final l = '${o['label'] ?? v}';
          if (v.isNotEmpty) options.add((v, l));
        } else if (o != null) {
          options.add(('$o', '$o'));
        }
      }
    }

    final dictKey = '${a['dict'] ?? a['dict_key'] ?? ''}';
    final dependsRaw = a['depends_on'];
    String? parentKey;
    if (dependsRaw is List && dependsRaw.isNotEmpty && dependsRaw.first is Map) {
      parentKey = (dependsRaw.first as Map)['key']?.toString();
    }
    final parentValue = parentKey == null ? null : _attrValues[parentKey];

    Widget input;
    if (type == 'dictionary' && dictKey.isNotEmpty) {
      final display = _attrDisplay[key] ?? value;
      input = InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          if (parentKey != null && (parentValue ?? '').isEmpty) {
            String parentLabel = parentKey;
            for (final x in _attributes) {
              if ('${x['key']}' == parentKey) {
                parentLabel = '${x['label'] ?? parentKey}';
                break;
              }
            }
            showOkiToast(context, 'Сначала выберите «$parentLabel»', error: true);
            return;
          }
          final picked = await showModalBottomSheet<Map<String, dynamic>>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: Colors.transparent,
            builder: (_) => _DictionaryPickerSheet(
              dictKey: dictKey,
              parentId: parentValue,
              title: label,
            ),
          );
          if (picked == null || !mounted) return;
          setState(() {
            _attrValues[key] = '${picked['id'] ?? ''}';
            _attrDisplay[key] = '${picked['name'] ?? ''}';
            _attrErrors.remove(key);
            // Дочерние справочники (модель от марки) больше не валидны.
            for (final dep in _attributes) {
              final rules = dep['depends_on'];
              if (rules is List && rules.any((r) => r is Map && '${r['key']}' == key)) {
                final depKey = '${dep['key'] ?? ''}';
                _attrValues.remove(depKey);
                _attrDisplay.remove(depKey);
                _attrErrors.remove(depKey);
              }
            }
          });
        },
        child: InputDecorator(
          decoration: InputDecoration(
            hintText: placeholder ?? 'Выберите значение',
            suffixIcon: Icon(Icons.unfold_more_rounded, size: 18, color: c.muted),
          ),
          child: Text(
            display.isEmpty ? 'Не выбрано' : display,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: display.isEmpty ? c.muted : c.text),
          ),
        ),
      );
    } else if (type == 'select' && options.isNotEmpty) {
      final withEmpty = <(String, String)>[('', 'Не выбрано'), ...options];
      input = _dropdown(
        c: c,
        value: value,
        options: withEmpty,
        error: err,
        onChanged: (v) => setState(() {
          _attrValues[key] = v ?? '';
          _attrErrors.remove(key);
        }),
      );
    } else {
      final numeric = type == 'number' || type == 'range';
      input = TextField(
        controller: _attrControllers.putIfAbsent(key, () => TextEditingController(text: value)),
        keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        inputFormatters: numeric ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))] : null,
        style: TextStyle(fontSize: 14, color: c.text),
        decoration: InputDecoration(
          hintText: placeholder ?? (unit.isNotEmpty ? 'Значение, $unit' : null),
          errorText: null,
        ),
        onChanged: (v) {
          _attrValues[key] = v;
          if (_attrErrors.containsKey(key)) setState(() => _attrErrors.remove(key));
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text))),
            if (required) Text(' *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.error)),
            if (unit.isNotEmpty) Text('  ($unit)', style: TextStyle(fontSize: 11.5, color: c.muted)),
          ],
        ),
        const SizedBox(height: 7),
        input,
        if (err != null) ...[
          const SizedBox(height: 5),
          Text(err, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.error)),
        ],
      ],
    );
  }

  Widget _conditionSegment(OkiColors c) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: c.outline.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _conditionOptions.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: _conditionItem(c, _conditionOptions[i].$1, _conditionOptions[i].$2),
            ),
          ],
        ],
      ),
    );
  }

  Widget _conditionItem(OkiColors c, String value, String label) {
    final active = _condition == value;
    return InkWell(
      onTap: () => setState(() => _condition = value),
      borderRadius: BorderRadius.circular(11),
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? c.card : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: active ? Border.all(color: c.primary.withValues(alpha: 0.45)) : null,
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withValues(alpha: c.isDark ? 0.25 : 0.05), blurRadius: 6, offset: const Offset(0, 1))]
              : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: active ? c.primary : c.muted),
        ),
      ),
    );
  }

  // ── Шаг 5: Город и контакты ──

  Widget _buildContactsStep(OkiColors c, AppState state) {
    final cityList = <String>[];
    void addCity(String v) {
      final t = v.trim();
      if (t.isNotEmpty && !cityList.contains(t)) cityList.add(t);
    }

    addCity(_city);
    addCity(state.city);
    for (final ct in state.cities) {
      addCity(ct);
    }
    for (final l in state.listings) {
      addCity(l.city);
    }
    if (cityList.isEmpty) cityList.add('Москва');
    final selectedCity = _city.trim().isEmpty ? '' : _city.trim();
    final cityOptions = <(String, String)>[
      ('', 'Выберите город'),
      for (final ct in cityList) (ct, ct),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          c: c,
          label: 'Город',
          requiredField: true,
          error: _errors['city'],
          child: _dropdown(
            c: c,
            value: selectedCity,
            options: cityOptions,
            error: _errors['city'],
            onChanged: (v) => setState(() {
              _city = v ?? '';
              if (_city.isNotEmpty) _errors = {..._errors}..remove('city');
            }),
          ),
        ),
        const SizedBox(height: 4),
        Text('Покупатели увидят город в карточке объявления.', style: TextStyle(fontSize: 11.5, color: c.muted)),
        const SizedBox(height: 14),
        _field(
          c: c,
          label: 'Район',
          optionalNote: 'необязательно',
          child: TextField(
            controller: _district,
            style: TextStyle(fontSize: 14, color: c.text),
            decoration: const InputDecoration(hintText: 'Например: Центральный'),
          ),
        ),
        const SizedBox(height: 16),
        Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
        const SizedBox(height: 16),
        _field(
          c: c,
          label: 'Телефон',
          optionalNote: 'необязательно',
          error: _errors['phone'],
          child: TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            style: TextStyle(fontSize: 14, color: c.text),
            decoration: const InputDecoration(hintText: '+7 900 000-00-00'),
            onChanged: (_) => _clearError('phone'),
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _hidePhone = !_hidePhone),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _hidePhone,
                      onChanged: (v) => setState(() => _hidePhone = v ?? false),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Скрыть телефон (показывать только в чате)',
                      style: TextStyle(fontSize: 13.5, height: 1.35, color: c.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _hidePhone
              ? 'Телефон не будет виден в объявлении — покупатели смогут написать вам в чат.'
              : 'Телефон появится в объявлении и будет виден покупателям.',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
        ),
      ],
    );
  }

  // ── Шаг 6: Проверка ──

  Widget _buildReviewStep(OkiColors c) {
    final description = _description.text.trim();
    final phone = _phone.text.trim();
    final district = _district.text.trim();
    final video = _videoUrl.text.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: c.low,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: c.outline.withValues(alpha: 0.6)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.fact_check_outlined, size: 17, color: c.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Проверьте данные — после публикации объявление уйдёт на модерацию.',
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: c.text, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _previewCard(c),
        if (_images.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < _images.length && i < 5; i++)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: OkiImage(url: _images[i], icon: Icons.image_outlined, iconSize: 20, fallbackColor: c.container),
                  ),
                ),
              if (_images.length > 5)
                Container(
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.outline.withValues(alpha: 0.7))),
                  child: Text('+${_images.length - 5}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.muted)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        _summaryRow(c, 'Категория', _categoryPath, () => _goToStep(0)),
        _summaryRow(c, 'Название', _title.text.trim(), () => _goToStep(2)),
        _summaryRow(c, 'Описание', description, () => _goToStep(2), maxLines: 3),
        _summaryRow(c, 'Фотографии', _images.isEmpty ? '' : '${_images.length} шт.', () => _goToStep(1)),
        if (video.isNotEmpty) _summaryRow(c, 'Видео', video, () => _goToStep(1), maxLines: 1),
        _summaryRow(c, 'Цена', _priceLabel, () => _goToStep(3)),
        if (_conditionLabel.isNotEmpty) _summaryRow(c, 'Состояние', _conditionLabel, () => _goToStep(3)),
        _summaryRow(c, 'Город', district.isEmpty ? _city : '$_city, $district', () => _goToStep(4)),
        _summaryRow(
          c,
          'Телефон',
          phone.isEmpty ? '' : (_hidePhone ? 'Скрыт — показывать только в чате' : phone),
          () => _goToStep(4),
          maxLines: 1,
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: c.low,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.outline.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.gavel_rounded, size: 16, color: c.primary),
                  const SizedBox(width: 7),
                  Text('Правила публикации', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: c.text)),
                ],
              ),
              const SizedBox(height: 8),
              for (final rule in const [
                'Запрещены товары, изъятые из оборота, контрафакт и объявления, нарушающие закон РФ.',
                'Фотографии должны соответствовать товару, а цена — быть настоящей.',
                'Объявление появится в поиске и каталоге после проверки модератором.',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Container(width: 4, height: 4, decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(rule, style: TextStyle(fontSize: 12, height: 1.5, color: c.muted))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _previewCard(OkiColors c) {
    final cover = _images.isNotEmpty ? _images.first : null;
    final title = _title.text.trim();
    return Container(
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: c.outline.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (cover != null)
                  OkiImage(url: cover, icon: Icons.image_outlined, iconSize: 30, fallbackColor: c.container)
                else
                  Container(
                    color: c.container,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.camera_alt_outlined, size: 26, color: c.muted),
                        const SizedBox(height: 5),
                        Text('Добавьте фото', style: TextStyle(fontSize: 12, color: c.muted)),
                      ],
                    ),
                  ),
                if (_images.length > 1)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(999)),
                      child: Text('+${_images.length - 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                  ),
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.visibility_outlined, size: 12, color: Colors.white),
                        const SizedBox(width: 4),
                        const Text('Предпросмотр', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        title.isEmpty ? 'Название объявления' : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.3, color: title.isEmpty ? c.muted : c.text),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _priceLabel.isEmpty ? 'Цена не указана' : _priceLabel,
                      style: TextStyle(
                        fontSize: _priceLabel.isEmpty ? 12 : 15,
                        fontWeight: FontWeight.w800,
                        color: _priceLabel.isEmpty ? c.muted : c.primary,
                      ),
                    ),
                  ],
                ),
                if (_categoryPath.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(_categoryPath, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                ],
                const SizedBox(height: 5),
                Text(
                  '${_city.isEmpty ? 'Город не выбран' : _city}${_conditionLabel.isEmpty ? '' : ' · $_conditionLabel'}',
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
                const SizedBox(height: 8),
                Text(
                  'Так объявление будут видеть покупатели в результатах поиска.',
                  style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(OkiColors c, String label, String value, VoidCallback onEdit, {int maxLines = 2}) {
    final empty = value.trim().isEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.outline.withValues(alpha: 0.45)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.muted)),
                const SizedBox(height: 3),
                Text(
                  empty ? 'Не заполнено' : value,
                  maxLines: maxLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: empty ? FontWeight.w500 : FontWeight.w700,
                    height: 1.4,
                    color: empty ? c.muted : c.text,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: onEdit,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Изменить', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  // ── Кнопки шага ──

  Widget _buildActions(OkiColors c, AppState state) {
    final last = _step == _steps.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (last) ...[
          OutlinedButton.icon(
            onPressed: _saving ? null : () => _publish(state, asDraft: true),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            icon: const Icon(Icons.save_outlined, size: 17),
            label: const Text('В черновики', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
        if (_step > 0) ...[
          OutlinedButton.icon(
            onPressed: _saving ? null : () => _goToStep(_step - 1),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 17),
            label: const Text('Назад', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : (last ? () => _publish(state) : _goNext),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_saving)
                  const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                if (_saving) const SizedBox(width: 8),
                if (last && !_saving) ...[
                  const Icon(Icons.send_rounded, size: 17),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    _saving ? 'Публикуем…' : (last ? 'Опубликовать' : 'Продолжить'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                if (!last && !_saving) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded, size: 17),
                ],
              ],
            ),
          ),
        ),
          ],
        ),
      ],
    );
  }
}

/// Плитка раздела на шаге выбора категории (`.ok-wiz-cat-card`).
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.selected, required this.onTap});

  final Category category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Material(
      color: selected ? c.primaryContainer : c.low,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? c.primary : c.outline.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? c.card : c.container,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(_iconFor(category), size: 19, color: selected ? c.primary : c.muted),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  category.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: selected ? c.onContainer : c.text,
                  ),
                ),
              ),
              if (selected)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(Icons.check_circle_rounded, size: 17, color: c.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconFor(Category category) {
    final key = (category.icon ?? category.slug).toLowerCase();
    switch (key) {
      case 'smartphone':
      case 'electronics':
        return Icons.smartphone_rounded;
      case 'realty':
        return Icons.apartment_rounded;
      case 'car':
      case 'transport':
        return Icons.directions_car_rounded;
      case 'work':
      case 'jobs':
        return Icons.work_outline_rounded;
      case 'services':
        return Icons.handyman_outlined;
      case 'clothes':
      case 'personal':
        return Icons.checkroom_rounded;
      case 'home':
        return Icons.chair_outlined;
      case 'hobby':
        return Icons.sports_esports_outlined;
      case 'kids':
        return Icons.child_care_rounded;
      case 'pets':
        return Icons.pets_rounded;
      case 'food':
        return Icons.restaurant_rounded;
      case 'business':
        return Icons.business_center_outlined;
      case 'health':
        return Icons.spa_outlined;
      case 'build':
        return Icons.construction_rounded;
      case 'education':
        return Icons.school_outlined;
      case 'music':
        return Icons.music_note_rounded;
      case 'flowers':
        return Icons.local_florist_outlined;
      case 'tourism':
        return Icons.flight_takeoff_rounded;
      default:
        return Icons.category_outlined;
    }
  }
}

/// Плитка загруженного фото (`.ok-upload-tile`): превью, «Главное»,
/// удаление и перестановка стрелками.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.url,
    required this.isMain,
    required this.isFirst,
    required this.isLast,
    required this.onRemove,
    required this.onMoveLeft,
    required this.onMoveRight,
  });

  final String url;
  final bool isMain;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onRemove;
  final VoidCallback onMoveLeft;
  final VoidCallback onMoveRight;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: c.container,
              child: OkiImage(url: url, icon: Icons.image_outlined, iconSize: 24, fallbackColor: c.container),
            ),
            if (isMain)
              Positioned(
                left: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(999)),
                  child: Text('Главное', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: c.onPrimary)),
                ),
              ),
            Positioned(
              right: 5,
              top: 5,
              child: Material(
                color: Colors.black.withValues(alpha: 0.6),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onRemove,
                  child: const SizedBox(
                    width: 25,
                    height: 25,
                    child: Icon(Icons.close_rounded, size: 15, color: Colors.white, semanticLabel: 'Удалить фото'),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 5,
              right: 5,
              bottom: 5,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _arrowBtn(Icons.arrow_back_rounded, onTap: isFirst ? null : onMoveLeft, semantic: 'Переместить назад'),
                  _arrowBtn(Icons.arrow_forward_rounded, onTap: isLast ? null : onMoveRight, semantic: 'Переместить вперёд'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _arrowBtn(IconData icon, {VoidCallback? onTap, required String semantic}) {
    final enabled = onTap != null;
    return Material(
      color: Colors.black.withValues(alpha: enabled ? 0.6 : 0.28),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 25,
          height: 25,
          child: Icon(icon, size: 14, color: Colors.white.withValues(alpha: enabled ? 1 : 0.45), semanticLabel: semantic),
        ),
      ),
    );
  }
}

/// Поиск по справочнику (марки, модели, бренды) в нижней шторке.
class _DictionaryPickerSheet extends StatefulWidget {
  const _DictionaryPickerSheet({required this.dictKey, required this.title, this.parentId});

  final String dictKey;
  final String title;
  final String? parentId;

  @override
  State<_DictionaryPickerSheet> createState() => _DictionaryPickerSheetState();
}

class _DictionaryPickerSheetState extends State<_DictionaryPickerSheet> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await context.read<AppState>().api.fetchDictItems(
            widget.dictKey,
            parentId: widget.parentId,
            limit: 200,
          );
      if (!mounted) return;
      setState(() {
        _items = rows;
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

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final q = _search.text.trim().toLowerCase();
    final visible = q.isEmpty
        ? _items
        : _items
            .where((i) =>
                '${i['name']}'.toLowerCase().contains(q) ||
                '${i['code'] ?? ''}'.toLowerCase().contains(q))
            .toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: c.muted),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Поиск',
                  prefixIcon: Icon(Icons.search_rounded, size: 20),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(_error!, style: TextStyle(color: c.error)),
                        )
                      : visible.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text('Ничего не найдено', style: TextStyle(color: c.muted)),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: visible.length,
                              itemBuilder: (context, i) {
                                final item = visible[i];
                                return ListTile(
                                  title: Text(
                                    '${item['name'] ?? ''}',
                                    style: TextStyle(color: c.text),
                                  ),
                                  onTap: () => Navigator.of(context).pop(item),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
