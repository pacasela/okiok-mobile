import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/search_history.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/ads.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/header.dart';
import '../widgets/listing_card.dart';

class SearchFilters {
  const SearchFilters({
    this.categorySlug = '',
    this.city = '',
    this.minPrice = '',
    this.maxPrice = '',
    this.condition = '',
    this.onlyWithPhoto = false,
    this.onlyCompany = false,
    this.featuredOnly = false,
    this.companyId = '',
    this.seller = '',
    this.verifiedOnly = false,
    this.cat = const {},
  });

  final String categorySlug;
  final String city;
  final String minPrice;
  final String maxPrice;
  final String condition;
  final bool onlyWithPhoto;
  final bool onlyCompany;
  final bool featuredOnly;
  final String companyId;
  final String seller;
  final bool verifiedOnly;

  /// Значения характеристик категории: ключ → строка / список / {min, max} / bool.
  final Map<String, dynamic> cat;

  bool get hasAny =>
      city.isNotEmpty ||
      minPrice.isNotEmpty ||
      maxPrice.isNotEmpty ||
      condition.isNotEmpty ||
      onlyWithPhoto ||
      onlyCompany ||
      featuredOnly ||
      companyId.isNotEmpty ||
      seller.isNotEmpty ||
      verifiedOnly ||
      cat.isNotEmpty;

  SearchFilters copyWith({
    String? categorySlug,
    String? city,
    String? minPrice,
    String? maxPrice,
    String? condition,
    bool? onlyWithPhoto,
    bool? onlyCompany,
    bool? featuredOnly,
    String? companyId,
    String? seller,
    bool? verifiedOnly,
    Map<String, dynamic>? cat,
  }) =>
      SearchFilters(
        categorySlug: categorySlug ?? this.categorySlug,
        city: city ?? this.city,
        minPrice: minPrice ?? this.minPrice,
        maxPrice: maxPrice ?? this.maxPrice,
        condition: condition ?? this.condition,
        onlyWithPhoto: onlyWithPhoto ?? this.onlyWithPhoto,
        onlyCompany: onlyCompany ?? this.onlyCompany,
        featuredOnly: featuredOnly ?? this.featuredOnly,
        companyId: companyId ?? this.companyId,
        seller: seller ?? this.seller,
        verifiedOnly: verifiedOnly ?? this.verifiedOnly,
        cat: cat ?? this.cat,
      );
}

/// Выдача объявлений и категории — перенос `SearchPage.tsx`:
/// заголовок, счётчик, чипы фильтров, сортировка и сетка 2 колонки.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.args = const {}});

  final Map<String, dynamic> args;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late SearchFilters _filters;
  late String _sort;
  List<Listing> _results = const [];
  bool _loading = true;
  bool _loadingMore = false;
  int _total = 0;
  int _page = 1;
  static const int _perPage = 20;

  bool get _hasMore => _results.length < _total;

  String get _query => (widget.args['query'] ?? '').toString();

  String get _titleOverride => (widget.args['title'] ?? '').toString();

  SearchFilters _filtersFromArgs() => SearchFilters(
        categorySlug: (widget.args['categorySlug'] ?? '').toString(),
        city: (widget.args['city'] ?? '').toString(),
        minPrice: (widget.args['minPrice'] ?? '').toString(),
        maxPrice: (widget.args['maxPrice'] ?? '').toString(),
        condition: (widget.args['condition'] ?? '').toString(),
        featuredOnly: asBool(widget.args['featured']),
        onlyCompany: asBool(widget.args['companyOnly']),
        companyId: (widget.args['companyId'] ?? '').toString(),
        seller: (widget.args['seller'] ?? '').toString(),
        verifiedOnly: asBool(widget.args['verifiedOnly']),
      );

  @override
  void initState() {
    super.initState();
    _filters = _filtersFromArgs();
    _sort = (widget.args['sort'] ?? 'new').toString();
    _rememberQuery();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      if (asBool(widget.args['openFilters'])) {
        _openFilters();
      }
    });
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.args != widget.args) {
      _filters = _filtersFromArgs();
      _sort = (widget.args['sort'] ?? 'new').toString();
      _rememberQuery();
      _load();
    }
  }

  /// Запросы, открытые по ссылке/из подписок/из категорий, тоже попадают
  /// в историю поиска на устройстве.
  void _rememberQuery() {
    final q = _query.trim();
    if (q.isNotEmpty) unawaited(SearchHistory.add(q));
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      if (_loadingMore || _loading || !_hasMore) return;
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _results = const [];
        _total = 0;
        _page = 1;
      });
    }
    final page = more ? _page + 1 : 1;
    final state = context.read<AppState>();
    final minP = double.tryParse(_filters.minPrice.replaceAll(',', '.'));
    final maxP = double.tryParse(_filters.maxPrice.replaceAll(',', '.'));
    final res = await state.searchListingsPage(
      query: _query.isEmpty ? null : _query,
      categorySlug: _filters.categorySlug.isEmpty ? null : _filters.categorySlug,
      city: _filters.city.isEmpty ? null : _filters.city,
      sort: _sort,
      minPrice: minP,
      maxPrice: maxP,
      onlyWithPhoto: _filters.onlyWithPhoto,
      onlyCompany: _filters.onlyCompany,
      featuredOnly: _filters.featuredOnly,
      condition: _filters.condition,
      companyId: _filters.companyId,
      seller: _filters.seller,
      verifiedOnly: _filters.verifiedOnly,
      categoryFilters: _filters.cat,
      page: page,
      limit: _perPage,
    );
    if (!mounted) return;
    setState(() {
      _results = more ? [..._results, ...res.listings] : res.listings;
      _total = res.total;
      _page = page;
      _loading = false;
      _loadingMore = false;
    });
  }

  void _update(SearchFilters next) {
    setState(() => _filters = next);
    _load();
  }

  void _resetAll() {
    setState(() {
      _filters = const SearchFilters();
      _sort = 'new';
    });
    _load();
  }

  Future<void> _openFilters() async {
    final next = await showModalBottomSheet<SearchFilters>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FiltersSheet(initial: _filters),
    );
    if (next != null) _update(next);
  }

  String _defaultSavedTitle(Category? category) {
    final parts = <String>[
      if (_query.isNotEmpty) _query,
      if (category != null) category.name,
      if (_filters.city.isNotEmpty) _filters.city,
    ];
    return parts.isEmpty ? 'Мой поиск' : parts.join(' · ');
  }

  Future<void> _saveSearch() async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      Navigator.of(context).pushNamed('/signin', arguments: {'next': '/search'});
      return;
    }
    final minP = double.tryParse(_filters.minPrice.replaceAll(',', '.'));
    final maxP = double.tryParse(_filters.maxPrice.replaceAll(',', '.'));
    final category = _filters.categorySlug.isEmpty ? null : state.categoryBySlug(_filters.categorySlug);
    final params = <String, dynamic>{
      if (_query.isNotEmpty) 'q': _query,
      if (category != null) 'categoryId': category.id,
      if (_filters.city.isNotEmpty) 'city': _filters.city,
      if (minP != null) 'priceMin': minP,
      if (maxP != null) 'priceMax': maxP,
    };
    if (params.isEmpty) {
      showOkiToast(context, 'Задайте хотя бы одно условие поиска', error: true);
      return;
    }
    final draft = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SaveSearchSheet(defaultTitle: _defaultSavedTitle(category)),
    );
    if (draft == null || !mounted) return;
    try {
      await state.api.createSavedSearch(
        title: (draft['title'] ?? '').toString(),
        params: params,
        notify: draft['notify'] == true,
      );
      if (mounted) showOkiToast(context, 'Поиск сохранён — уведомления придут при новых объявлениях');
    } on ApiException catch (e) {
      if (mounted) showOkiToast(context, e.message, error: true);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final category = _filters.categorySlug.isEmpty ? null : state.categoryBySlug(_filters.categorySlug);
    final title = category != null
        ? category.name
        : _titleOverride.isNotEmpty
            ? _titleOverride
            : _query.isNotEmpty
                ? 'Результаты: «$_query»'
                : 'Все объявления';

    final headerChildren = <Widget>[
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category != null ? 'Раздел каталога' : 'Объявления',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        title,
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.15, color: c.text),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _loading ? 'Загрузка…' : formatCount(_total, 'объявление', 'объявления', 'объявлений'),
                        style: TextStyle(fontSize: 13, color: c.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _resetAll,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    minimumSize: const Size(0, 42),
                    backgroundColor: c.low,
                    side: BorderSide(color: c.outline.withValues(alpha: 0.6)),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Сбросить', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            AdBannerBlock(
              slotId: category != null ? 'category_page' : 'search_results',
              margin: const EdgeInsets.only(top: 12, bottom: 2),
            ),
            const SizedBox(height: 14),
            if (_filters.hasAny || _filters.categorySlug.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_filters.categorySlug.isNotEmpty && category != null)
                    _FilterChip(
                      label: category.name,
                      onRemove: () => _update(_filters.copyWith(categorySlug: '')),
                    ),
                  if (_filters.city.isNotEmpty)
                    _FilterChip(label: _filters.city, onRemove: () => _update(_filters.copyWith(city: ''))),
                  if (_filters.minPrice.isNotEmpty)
                    _FilterChip(
                      label: 'от ${formatPrice(double.tryParse(_filters.minPrice.replaceAll(',', '.')))}',
                      onRemove: () => _update(_filters.copyWith(minPrice: '')),
                    ),
                  if (_filters.maxPrice.isNotEmpty)
                    _FilterChip(
                      label: 'до ${formatPrice(double.tryParse(_filters.maxPrice.replaceAll(',', '.')))}',
                      onRemove: () => _update(_filters.copyWith(maxPrice: '')),
                    ),
                  if (_filters.condition.isNotEmpty)
                    _FilterChip(
                      label: _filters.condition == 'new' ? 'Новое' : 'Б/у',
                      onRemove: () => _update(_filters.copyWith(condition: '')),
                    ),
                  if (_filters.onlyWithPhoto)
                    _FilterChip(label: 'С фото', onRemove: () => _update(_filters.copyWith(onlyWithPhoto: false))),
                  if (_filters.onlyCompany)
                    _FilterChip(label: 'Только компании', onRemove: () => _update(_filters.copyWith(onlyCompany: false))),
                  if (_filters.featuredOnly)
                    _FilterChip(label: 'VIP', onRemove: () => _update(_filters.copyWith(featuredOnly: false))),
                  if (_filters.cat.isNotEmpty)
                    _FilterChip(
                      label: 'Характеристики (${_filters.cat.length})',
                      onRemove: () => _update(_filters.copyWith(cat: const {})),
                    ),
                  if (_filters.hasAny)
                    InkWell(
                      onTap: () => _update(_filters.copyWith(
                        city: '', minPrice: '', maxPrice: '', condition: '',
                        onlyWithPhoto: false, onlyCompany: false, featuredOnly: false,
                        cat: const {},
                      )),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Text('Сбросить всё', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.primary)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: _openFilters,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: const Text('Фильтры'),
                ),
                const SizedBox(width: 8),
                _SortDropdown(
                  value: _sort,
                  onChanged: (v) {
                    setState(() => _sort = v);
                    _load();
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saveSearch,
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(38)),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                    label: const Text('Сохранить поиск', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pushNamed('/saved-searches'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(38)),
                    icon: const Icon(Icons.notifications_none_rounded, size: 17),
                    label: const Text('Мои подписки', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const ListingGridSkeleton(count: 6)
            else if (_results.isEmpty)
              OkiEmptyState(
                title: 'Пока ничего не нашлось',
                message: 'Попробуйте другой запрос или измените фильтры.',
                actionLabel: 'Показать все объявления',
                onAction: _resetAll,
              )
    ];

    return AppShell(
      activePath: category != null ? '/category/${category.slug}' : '/search',
      child: RefreshIndicator(
        onRefresh: _load,
        color: c.primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 0),
              sliver: SliverList.list(children: headerChildren),
            ),
            if (!_loading && _results.isNotEmpty)
              SliverListingGrid(
                listings: _results,
                padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 0),
              ),
            if (!_loading && _results.isNotEmpty && _hasMore)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 14, OkiMetrics.pagePadding, 0),
                sliver: SliverToBoxAdapter(
                  child: OutlinedButton(
                    onPressed: _loadingMore ? null : () => _load(more: true),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    child: _loadingMore
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text('Показать ещё${_total > _results.length ? ' (${_total - _results.length})' : ''}'),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onRemove});
  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      padding: const EdgeInsets.only(left: 11, right: 5),
      height: 32,
      decoration: BoxDecoration(
        color: c.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.onContainer)),
          const SizedBox(width: 2),
          InkWell(
            onTap: onRemove,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(Icons.close_rounded, size: 14, color: c.onContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _SortDropdown extends StatelessWidget {
  const _SortDropdown({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  static const _labels = {
    'new': 'Сначала новые',
    'popular': 'По популярности',
    'cheap': 'Сначала дешевле',
    'expensive': 'Сначала дороже',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return PopupMenuButton<String>(
      initialValue: value,
      onSelected: onChanged,
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.outline)),
      itemBuilder: (context) => [
        for (final e in _labels.entries)
          PopupMenuItem<String>(
            value: e.key,
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e.value,
                    style: TextStyle(
                      fontSize: 13,
                      color: e.key == value ? c.primary : c.text,
                      fontWeight: e.key == value ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (e.key == value) Icon(Icons.check_rounded, size: 16, color: c.primary),
              ],
            ),
          ),
      ],
      child: Container(
        height: 38,
        padding: const EdgeInsets.only(left: 11, right: 6),
        decoration: BoxDecoration(
          color: c.low,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.outline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_labels[value] ?? _labels['new']!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: c.text)),
            const SizedBox(width: 2),
            Icon(Icons.expand_more_rounded, size: 17, color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// Шторка фильтров (`.ok-modal` / `FiltersDialog.tsx`).
class _FiltersSheet extends StatefulWidget {
  const _FiltersSheet({required this.initial});
  final SearchFilters initial;

  @override
  State<_FiltersSheet> createState() => _FiltersSheetState();
}

class _FiltersSheetState extends State<_FiltersSheet> {
  late SearchFilters _draft = widget.initial;
  late final TextEditingController _minCtrl = TextEditingController(text: widget.initial.minPrice);
  late final TextEditingController _maxCtrl = TextEditingController(text: widget.initial.maxPrice);
  late final TextEditingController _cityCtrl = TextEditingController(text: widget.initial.city);
  List<Map<String, dynamic>> _catDefs = const [];
  String _defsFor = '';
  bool _defsLoading = false;
  final Map<String, TextEditingController> _attrCtrls = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDefs(_draft.categorySlug));
  }

  @override
  void dispose() {
    _minCtrl.dispose();
    _maxCtrl.dispose();
    _cityCtrl.dispose();
    for (final ctrl in _attrCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String id, String initial) =>
      _attrCtrls.putIfAbsent(id, () => TextEditingController(text: initial));

  Future<void> _loadDefs(String slug) async {
    if (slug == _defsFor) return;
    _defsFor = slug;
    if (mounted) {
      setState(() {
        _catDefs = const [];
        _defsLoading = slug.isNotEmpty;
      });
    }
    if (slug.isEmpty) return;
    final state = context.read<AppState>();
    final cat = state.categoryBySlug(slug);
    if (cat == null) {
      if (mounted) setState(() => _defsLoading = false);
      return;
    }
    try {
      final rows = await state.api.fetchCategoryAttributes(cat.id);
      if (!mounted || _defsFor != slug) return;
      final defs = rows.where((d) {
        if (d['is_filterable'] != true) return false;
        if ((d['sensitive_kind'] ?? '').toString().isNotEmpty) return false;
        final t = '${d['type'] ?? ''}';
        if (t == 'vin' || t == 'state_number' || t == 'address' || t == 'coordinates') return false;
        return '${d['key'] ?? ''}'.isNotEmpty;
      }).toList();
      setState(() {
        _catDefs = defs;
        _defsLoading = false;
      });
    } catch (_) {
      if (mounted && _defsFor == slug) {
        setState(() {
          _catDefs = const [];
          _defsLoading = false;
        });
      }
    }
  }

  void _setAttr(String key, dynamic value) {
    final next = Map<String, dynamic>.of(_draft.cat);
    final empty = value == null ||
        (value is String && value.trim().isEmpty) ||
        (value is List && value.isEmpty) ||
        (value is Map && value.values.every((v) => v == null || v.toString().trim().isEmpty));
    if (empty) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    setState(() => _draft = _draft.copyWith(cat: next));
  }

  List<(String, String)> _options(Map<String, dynamic> def) {
    final out = <(String, String)>[];
    final raw = def['options'];
    if (raw is List) {
      for (final o in raw) {
        if (o is Map) {
          final v = '${o['value'] ?? ''}';
          final l = '${o['label'] ?? v}';
          if (v.isNotEmpty) out.add((v, l));
        } else if (o != null) {
          out.add(('$o', '$o'));
        }
      }
    }
    return out;
  }

  Widget _attrField(OkiColors c, Map<String, dynamic> def) {
    final key = '${def['key']}';
    final label = '${def['label'] ?? key}${(def['unit'] ?? '').toString().trim().isNotEmpty ? ', ${def['unit']}' : ''}';
    final type = '${def['type'] ?? 'text'}';
    final value = _draft.cat[key];
    final placeholder = '${def['placeholder'] ?? ''}'.trim();

    if (type == 'select' || type == 'multiselect') {
      final options = _options(def);
      if (options.isEmpty) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OkiLabeledField(
            label: label,
            child: TextField(
              controller: _ctrlFor('$key.text', value is String ? value : ''),
              onChanged: (v) => _setAttr(key, v.trim()),
              decoration: InputDecoration(hintText: placeholder.isNotEmpty ? placeholder : label),
            ),
          ),
        );
      }
      if (type == 'multiselect') {
        final selected = value is List ? value.map((e) => '$e').toList() : <String>[];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OkiLabeledField(
            label: label,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in options)
                  OkiChip(
                    label: o.$2,
                    selected: selected.contains(o.$1),
                    onTap: () {
                      final next = [...selected];
                      if (!next.remove(o.$1)) next.add(o.$1);
                      _setAttr(key, next);
                    },
                  ),
              ],
            ),
          ),
        );
      }
      if (options.length <= 8) {
        final current = value is String ? value : '';
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OkiLabeledField(
            label: label,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in options)
                  OkiChip(
                    label: o.$2,
                    selected: current == o.$1,
                    onTap: () => _setAttr(key, current == o.$1 ? null : o.$1),
                  ),
              ],
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: OkiLabeledField(
          label: label,
          child: DropdownButtonFormField<String>(
            initialValue: options.any((o) => o.$1 == (value is String ? value : '')) ? value as String : '',
            isExpanded: true,
            decoration: const InputDecoration(),
            dropdownColor: c.surface,
            style: TextStyle(fontSize: 14, color: c.text),
            items: [
              const DropdownMenuItem(value: '', child: Text('Любое')),
              for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => _setAttr(key, (v ?? '').isEmpty ? null : v),
          ),
        ),
      );
    }

    if (type == 'checkbox' || type == 'switch') {
      final active = value == true || value == 'true';
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(label, style: TextStyle(fontSize: 13.5, color: c.text)),
          value: active,
          onChanged: (v) => _setAttr(key, v ? true : null),
        ),
      );
    }

    if (type == 'range') {
      final map = value is Map ? value : const {};
      final min = '${map['min'] ?? ''}';
      final max = '${map['max'] ?? ''}';
      void update() {
        final a = _ctrlFor('$key.min', min).text.trim();
        final b = _ctrlFor('$key.max', max).text.trim();
        _setAttr(key, {'min': a, 'max': b});
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: OkiLabeledField(
          label: label,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrlFor('$key.min', min),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => update(),
                  decoration: InputDecoration(hintText: def['min_value'] != null ? 'от ${def['min_value']}' : 'от'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _ctrlFor('$key.max', max),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => update(),
                  decoration: InputDecoration(hintText: def['max_value'] != null ? 'до ${def['max_value']}' : 'до'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // dictionary (по названию/коду), number, date, color, text
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: OkiLabeledField(
        label: label,
        child: TextField(
          controller: _ctrlFor('$key.text', value == null ? '' : '$value'),
          keyboardType: type == 'number' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          onChanged: (v) => _setAttr(key, v.trim()),
          decoration: InputDecoration(hintText: placeholder.isNotEmpty ? placeholder : 'Любое'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final roots = state.rootCategories;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
                child: Row(
                  children: [
                    Text('Фильтры', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
                    const Spacer(),
                    OkiCircleIconButton(
                      icon: Icons.close_rounded,
                      filled: false,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OkiLabeledField(
                        label: 'Категория',
                        child: DropdownButtonFormField<String>(
                          initialValue: _draft.categorySlug,
                          isExpanded: true,
                          decoration: const InputDecoration(prefixIcon: Icon(Icons.category_outlined, size: 19)),
                          dropdownColor: c.surface,
                          borderRadius: BorderRadius.circular(14),
                          style: TextStyle(fontSize: 14, color: c.text),
                          items: [
                            const DropdownMenuItem(value: '', child: Text('Все категории')),
                            for (final root in roots) ...[
                              DropdownMenuItem(value: root.slug, child: Text(root.name)),
                              for (final kid in state.childrenOf(root))
                                DropdownMenuItem(value: kid.slug, child: Text('   ${kid.name}')),
                            ],
                          ],
                          onChanged: (v) {
                            final slug = v ?? '';
                            setState(() => _draft = _draft.copyWith(categorySlug: slug, cat: const {}));
                            _loadDefs(slug);
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      OkiLabeledField(
                        label: 'Город',
                        child: TextField(
                          controller: _cityCtrl,
                          onChanged: (v) {
                            setState(() => _draft = _draft.copyWith(city: v.trim()));
                          },
                          decoration: const InputDecoration(
                            hintText: 'Начните вводить город',
                            prefixIcon: Icon(Icons.location_on_outlined, size: 19),
                          ),
                        ),
                      ),
                      if (state.cities.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Builder(
                          builder: (_) {
                            final typed = _cityCtrl.text.trim().toLowerCase();
                            final matches = typed.isEmpty
                                ? state.cities.take(12).toList()
                                : state.cities.where((x) => x.toLowerCase().contains(typed)).take(30).toList();
                            if (matches.isEmpty) {
                              return Text(
                                'Города «${_cityCtrl.text.trim()}» нет в базе — выберите из списка.',
                                style: TextStyle(fontSize: 12, color: c.muted),
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final city in matches)
                                      OkiChip(
                                        label: city,
                                        selected: _draft.city == city,
                                        onTap: () {
                                          final next = _draft.city == city ? '' : city;
                                          _cityCtrl.text = next;
                                          setState(() => _draft = _draft.copyWith(city: next));
                                        },
                                      ),
                                  ],
                                ),
                                if (typed.isEmpty && state.cities.length > matches.length) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Показаны первые ${matches.length} — введите название, чтобы найти свой город',
                                    style: TextStyle(fontSize: 11.5, color: c.muted),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 16),
                      OkiLabeledField(
                        label: 'Цена, ₽',
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _minCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: (v) => _draft = _draft.copyWith(minPrice: v.trim()),
                                decoration: const InputDecoration(hintText: 'от'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _maxCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: (v) => _draft = _draft.copyWith(maxPrice: v.trim()),
                                decoration: const InputDecoration(hintText: 'до'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      OkiLabeledField(
                        label: 'Состояние',
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OkiChip(
                              label: 'Любое',
                              selected: _draft.condition.isEmpty,
                              onTap: () => setState(() => _draft = _draft.copyWith(condition: '')),
                            ),
                            OkiChip(
                              label: 'Новое',
                              selected: _draft.condition == 'new',
                              onTap: () => setState(() => _draft = _draft.copyWith(condition: 'new')),
                            ),
                            OkiChip(
                              label: 'Б/у',
                              selected: _draft.condition == 'used',
                              onTap: () => setState(() => _draft = _draft.copyWith(condition: 'used')),
                            ),
                          ],
                        ),
                      ),
                      if (_defsLoading) ...[
                        const SizedBox(height: 12),
                        const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                      ] else if (_catDefs.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Характеристики категории',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text),
                        ),
                        const SizedBox(height: 10),
                        for (final def in _catDefs) _attrField(c, def),
                      ],
                      const SizedBox(height: 14),
                      _switchTile(
                        c,
                        title: 'Только с фото',
                        subtitle: 'Скрыть объявления без изображений',
                        value: _draft.onlyWithPhoto,
                        onChanged: (v) => setState(() => _draft = _draft.copyWith(onlyWithPhoto: v)),
                      ),
                      _switchTile(
                        c,
                        title: 'Только компании',
                        subtitle: 'Предложения магазинов и организаций',
                        value: _draft.onlyCompany,
                        onChanged: (v) => setState(() => _draft = _draft.copyWith(onlyCompany: v)),
                      ),
                      _switchTile(
                        c,
                        title: 'VIP-объявления',
                        subtitle: 'Только продвинутые публикации',
                        value: _draft.featuredOnly,
                        onChanged: (v) => setState(() => _draft = _draft.copyWith(featuredOnly: v)),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.5))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _minCtrl.clear();
                          _maxCtrl.clear();
                          _cityCtrl.clear();
                          for (final ctrl in _attrCtrls.values) {
                            ctrl.clear();
                          }
                          setState(() => _draft = SearchFilters(categorySlug: _draft.categorySlug, cat: const {}));
                        },
                        child: const Text('Сбросить'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () {
                          final raw = _cityCtrl.text.trim();
                          // В поиске допустимы только города из базы (/geography).
                          String? city = raw;
                          if (raw.isNotEmpty && state.cities.isNotEmpty) {
                            final found = state.cities.where((x) => x.toLowerCase() == raw.toLowerCase());
                            if (found.isEmpty) {
                              showOkiToast(context, 'Такого города нет в списке — выберите город из базы', error: true);
                              return;
                            }
                            city = found.first;
                            _cityCtrl.text = city;
                          }
                          setState(() => _draft = _draft.copyWith(city: city));
                          Navigator.of(context).pop(_draft.copyWith(city: city));
                        },
                        child: const Text('Применить'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _switchTile(OkiColors c, {required String title, required String subtitle, required bool value, required ValueChanged<bool> onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: c.muted)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Совместимость с прежним названием вызова шторки региона.
Future<void> openRegionPicker(BuildContext context) => showRegionSheet(context);

class _SaveSearchSheet extends StatefulWidget {
  const _SaveSearchSheet({required this.defaultTitle});

  final String defaultTitle;

  @override
  State<_SaveSearchSheet> createState() => _SaveSearchSheetState();
}

class _SaveSearchSheetState extends State<_SaveSearchSheet> {
  late final TextEditingController _title = TextEditingController(text: widget.defaultTitle);
  bool _notify = true;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    Navigator.of(context).pop({'title': title, 'notify': _notify});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 10, 18, MediaQuery.viewInsetsOf(context).bottom + 18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Сохранить поиск', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Название', hintText: 'Например: Toyota в Москве'),
              onSubmitted: (_) => _submit(),
            ),
            Row(
              children: [
                Expanded(child: Text('Присылать уведомления', style: TextStyle(fontSize: 13.5, color: c.text))),
                Switch.adaptive(
                  value: _notify,
                  onChanged: (v) => setState(() => _notify = v),
                  activeTrackColor: c.primary,
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _submit, child: const Text('Сохранить')),
          ],
        ),
      ),
    );
  }
}
