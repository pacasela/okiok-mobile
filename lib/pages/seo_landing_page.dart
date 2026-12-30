import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/listing_card.dart';

/// Публичная SEO-страница `/l/:slug` (порт `SeoLandingPage.tsx`):
/// подборка «категория × город × фильтр» с текстом из админки.
class SeoLandingPage extends StatefulWidget {
  const SeoLandingPage({super.key, required this.slug});

  final String slug;

  @override
  State<SeoLandingPage> createState() => _SeoLandingPageState();
}

class _SeoLandingPageState extends State<SeoLandingPage> {
  Map<String, dynamic>? _landing;
  bool _loadingLanding = true;
  List<Listing> _listings = const [];
  int _total = 0;
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  static const int _perPage = 20;
  bool get _hasMore => _listings.length < _total;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final api = context.read<AppState>().api;
    final landing = await api.fetchSeoLanding(widget.slug);
    if (!mounted) return;
    setState(() {
      _landing = landing;
      _loadingLanding = false;
    });
    if (landing == null) {
      setState(() => _loading = false);
      return;
    }
    unawaited(api.trackSeoLandingView(widget.slug));
    await _loadListings();
  }

  Map<String, dynamic> _landingFilters() {
    final l = _landing;
    if (l == null) return const {};
    final key = (l['filter_key'] ?? '').toString();
    final value = (l['filter_value'] ?? '').toString();
    if (key.isEmpty || value.isEmpty) return const {};
    // filter_key='region' — это не характеристика категории, а фильтр региона
    // (ДНР/ЛНР/Крым/новые регионы): уходит отдельным query-параметром region.
    if (key == 'region') return const {};
    return {key: value};
  }

  Future<void> _loadListings({bool more = false}) async {
    if (more) {
      if (_loadingMore || _loading || !_hasMore) return;
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _listings = const [];
        _total = 0;
        _page = 1;
      });
    }
    final page = more ? _page + 1 : 1;
    final api = context.read<AppState>().api;
    try {
      final l = _landing;
      final res = await api.fetchListingsPage(
        categorySlug: (l?['category_slug'] ?? '').toString().isNotEmpty ? '${l!['category_slug']}' : null,
        city: (l?['city'] ?? '').toString().isNotEmpty ? '${l!['city']}' : null,
        region: (l?['filter_key'] ?? '') == 'region' && (l?['filter_value'] ?? '').toString().isNotEmpty
            ? '${l!['filter_value']}'
            : null,
        categoryFilters: _landingFilters(),
        page: page,
        limit: _perPage,
      );
      if (!mounted) return;
      final rows = (res['listings'] as List).cast<Map<String, dynamic>>().map(Listing.fromJson).toList();
      setState(() {
        _listings = more ? [..._listings, ...rows] : rows;
        _total = res['total'] is int ? res['total'] as int : rows.length;
        _page = page;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final l = _landing;
    final paragraphs = ((l?['text_body'] ?? '').toString())
        .split(RegExp(r'\n+'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    return AppShell(
      activePath: '/',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 18),
          if (_loadingLanding)
            const Skeleton(height: 28, width: 240)
          else if (l == null)
            OkiEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Страница не найдена',
              message: 'Возможно, подборка была удалена.',
              actionLabel: 'На главную',
              onAction: () => Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => r.isFirst),
            )
          else ...[
            Text('Подборка', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
            const SizedBox(height: 5),
            Text(
              '${l['h1'] ?? ''}'.trim().isNotEmpty ? '${l['h1']}' : 'Подборка объявлений',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.9, height: 1.15, color: c.text),
            ),
            const SizedBox(height: 6),
            Text(
              _loading ? 'Загрузка…' : formatCount(_total, 'объявление', 'объявления', 'объявлений'),
              style: TextStyle(fontSize: 13, color: c.muted),
            ),
            if (paragraphs.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final p in paragraphs.take(2))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(p, style: TextStyle(fontSize: 13.5, height: 1.55, color: c.muted)),
                ),
            ],
            const SizedBox(height: 16),
            if (_loading)
              const ListingGridSkeleton(count: 6)
            else if (_listings.isEmpty)
              OkiEmptyState(
                icon: Icons.search_off_rounded,
                title: 'Пока ничего не нашлось',
                message: 'Попробуйте другую подборку или измените фильтры.',
              )
            else ...[
              ListingGrid(listings: _listings),
              if (_hasMore) ...[
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: _loadingMore ? null : () => _loadListings(more: true),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  child: _loadingMore
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Показать ещё'),
                ),
              ],
            ],
            if (paragraphs.length > 2) ...[
              const SizedBox(height: 16),
              for (final p in paragraphs.skip(2))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(p, style: TextStyle(fontSize: 13.5, height: 1.55, color: c.muted)),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
