import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/company_card.dart';
import '../widgets/shop_store_card.dart';

/// Каталог магазинов (`StoresPage.tsx`): поиск, фильтры, сортировка,
/// крупная витрина лучших магазинов и сетка карточек.
class StoresPage extends StatefulWidget {
  const StoresPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<StoresPage> createState() => _StoresPageState();
}

const _filters = <(String, String)>[
  ('all', 'Все'),
  ('top', 'Лучшие'),
  ('new', 'Новые'),
  ('verified', 'Проверенные'),
  ('withProducts', 'С товарами'),
];

const _sorts = <(String, String)>[
  ('rating', 'По рейтингу'),
  ('created', 'Сначала новые'),
  ('products', 'По количеству товаров'),
  ('subscribers', 'По подписчикам'),
];

class _StoresPageState extends State<StoresPage> {
  late final TextEditingController _queryCtrl = TextEditingController(text: widget.initialQuery);
  String _query = '';
  String _filter = 'all';
  String _sort = 'rating';

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery;
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  List<Company> _apply(List<Company> companies) {
    var list = List<Company>.of(companies);
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((c) => c.name.toLowerCase().contains(q) || c.description.toLowerCase().contains(q)).toList();
    }
    switch (_filter) {
      case 'top':
        list.sort((a, b) => b.rating.compareTo(a.rating));
        break;
      case 'new':
        list.sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
        break;
      case 'verified':
        list = list.where((c) => c.isVerified).toList();
        break;
      case 'withProducts':
        list = list.where((c) => c.listingCount > 0).toList();
        break;
    }
    if (_filter == 'all') {
      switch (_sort) {
        case 'created':
          list.sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
          break;
        case 'products':
          list.sort((a, b) => b.listingCount.compareTo(a.listingCount));
          break;
        case 'subscribers':
          list.sort((a, b) => b.subscriberCount.compareTo(a.subscriberCount));
          break;
        default:
          list.sort((a, b) => b.rating.compareTo(a.rating));
      }
    }
    return list;
  }

  int _weight(Company c) {
    final vip = c.isVipMagazine || c.isPremium;
    return (vip ? 4 : 0) + (c.isRecommended ? 3 : 0) + (c.isPromoted ? 2 : 0) + (c.isVerified ? 1 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    // Рекламный модуль ads: продвигаемые магазины получают бейдж «Реклама»
    // и учитываются в весе витрины (`_weight`).
    final companies = state.companies
        .map((x) => state.ads.promotionFor(companyId: x.id, ownerUserId: x.userId) != null
            ? x.copyWith(isPromoted: true)
            : x)
        .toList();
    final filtered = _apply(companies);
    final totalCount = companies.length;
    final verifiedCount = companies.where((x) => x.isVerified).length;
    final totalListings = companies.fold<int>(0, (s, x) => s + x.listingCount);
    final hasFilters = _query.trim().isNotEmpty || _filter != 'all';

    final showcase = hasFilters || filtered.isEmpty
        ? <Company>[]
        : (List<Company>.of(filtered)..sort((a, b) {
            final d = _weight(b).compareTo(_weight(a));
            return d != 0 ? d : b.rating.compareTo(a.rating);
          }))
            .take(2)
            .toList();

    return AppShell(
      activePath: '/stores',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 20, OkiMetrics.pagePadding, 28),
        children: [
          Text('Компании и продавцы', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.storefront_rounded, size: 28, color: c.text),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Магазины', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.1, color: c.text)),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            totalCount > 0
                ? '$totalCount ${plural(totalCount, 'магазин', 'магазина', 'магазинов')} · $verifiedCount проверено · $totalListings ${plural(totalListings, 'объявление', 'объявления', 'объявлений')}'
                : 'Загрузка…',
            style: TextStyle(fontSize: 13.5, color: c.muted),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
            icon: const Icon(Icons.storefront_rounded, size: 18),
            label: const Text('Открыть магазин'),
          ),
          if (totalCount > 0) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _stat(c, '$totalCount', 'магазинов')),
                const SizedBox(width: 8),
                Expanded(child: _stat(c, '$verifiedCount', 'проверено')),
                const SizedBox(width: 8),
                Expanded(child: _stat(c, '$totalListings', 'объявлений')),
              ],
            ),
          ],
          if (showcase.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: Text('Витрина магазинов', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
                ),
                Text('Рекомендуем посмотреть', style: TextStyle(fontSize: 12, color: c.muted)),
              ],
            ),
            const SizedBox(height: 10),
            if (showcase.length == 1)
              ShopStoreCard(company: showcase.first, layout: 'single')
            else ...[
              ShopStoreCard(company: showcase[0], layout: 'pair'),
              const SizedBox(height: 10),
              ShopStoreCard(company: showcase[1], layout: 'pair'),
            ],
          ],
          const SizedBox(height: 18),
          // Поиск
          Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: BoxDecoration(
              color: c.low,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.outline),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 20, color: c.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _queryCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 14, color: c.text),
                    decoration: InputDecoration(
                      hintText: 'Поиск магазинов…',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                      hintStyle: TextStyle(fontSize: 13.5, color: c.muted),
                    ),
                  ),
                ),
                if (_query.isNotEmpty)
                  InkWell(
                    onTap: () {
                      _queryCtrl.clear();
                      setState(() => _query = '');
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 18, color: c.muted),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Сортировка
          Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: c.low,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.outline),
            ),
            child: Row(
              children: [
                Icon(Icons.tune_rounded, size: 16, color: c.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _sort,
                      isExpanded: true,
                      isDense: true,
                      icon: Icon(Icons.expand_more_rounded, size: 20, color: c.muted),
                      dropdownColor: c.card,
                      style: TextStyle(fontSize: 13.5, color: c.text, fontWeight: FontWeight.w500),
                      onChanged: (v) => setState(() => _sort = v ?? 'rating'),
                      items: [for (final s in _sorts) DropdownMenuItem(value: s.$1, child: Text(s.$2, overflow: TextOverflow.ellipsis))],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in _filters) OkiChip(label: f.$2, selected: _filter == f.$1, onTap: () => setState(() => _filter = f.$1)),
            ],
          ),
          const SizedBox(height: 18),
          if (filtered.isEmpty)
            OkiEmptyState(
              icon: Icons.storefront_rounded,
              title: hasFilters ? 'Ничего не найдено' : 'Магазинов пока нет',
              message: hasFilters ? 'Попробуйте изменить фильтры или поисковый запрос.' : 'Будьте первым — создайте магазин.',
              actionLabel: hasFilters ? null : 'Создать магазин',
              onAction: hasFilters ? null : () => Navigator.of(context).pushNamed('/dashboard/company'),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final single = constraints.maxWidth <= 420;
                final w = single ? constraints.maxWidth : (constraints.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final company in filtered) SizedBox(width: w, child: CompanyCard(company: company)),
                  ],
                );
              },
            ),
          if (totalCount > 0) ...[
            const SizedBox(height: 26),
            Center(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
                icon: const Icon(Icons.inventory_2_outlined, size: 17),
                label: const Text('Открыть свой магазин'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stat(OkiColors c, String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outline.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text, height: 1.15)),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.muted)),
        ],
      ),
    );
  }
}
