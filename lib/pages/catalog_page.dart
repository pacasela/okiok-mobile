import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/category_icons.dart';
import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Полный каталог — перенос `CatalogPage.tsx`: поиск по разделам иAccordion-панели
/// с подкатегориями (на мобильных `.ok-catalog-grid` в 2 колонки / список).
class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key});

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _open = <String>{};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _go(String slug) {
    Navigator.of(context).pushNamed('/category/$slug');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final roots = state.rootCategories;
    final all = state.categories;
    final childrenCount = all.fold<int>(0, (sum, cat) => sum + cat.children.length);
    final q = _searchCtrl.text.trim().toLowerCase();

    final matches = <MapEntry<Category, List<Category>>>[];
    if (q.isNotEmpty) {
      for (final root in roots) {
        final kids = state.childrenOf(root);
        final rootHit = root.name.toLowerCase().contains(q) || root.slug.toLowerCase().contains(q);
        if (rootHit) {
          matches.add(MapEntry(root, kids));
          continue;
        }
        final hit = kids
            .where((k) => k.name.toLowerCase().contains(q) || k.slug.toLowerCase().contains(q))
            .toList();
        if (hit.isNotEmpty) matches.add(MapEntry(root, hit));
      }
    }

    return AppShell(
      activePath: '/catalog',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 20),
          Text('Все разделы', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 6),
          Text('Каталог', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.1, color: c.text)),
          const SizedBox(height: 7),
          Text('${roots.length} разделов, $childrenCount подразделов', style: TextStyle(fontSize: 13.5, color: c.muted)),
          const SizedBox(height: 18),
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: BoxDecoration(
              color: c.low,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: c.outline),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 20, color: c.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 14, color: c.text),
                    decoration: InputDecoration(
                      hintText: 'Найти раздел: квартиры, смартфоны, ремонт…',
                      hintStyle: TextStyle(fontSize: 13.5, color: c.muted),
                      filled: false,
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (q.isNotEmpty)
                  InkWell(
                    onTap: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Icon(Icons.close_rounded, size: 18, color: c.muted),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (q.isNotEmpty) ..._buildMatches(c, state, matches) else ..._buildTree(c, state, roots),
        ],
      ),
    );
  }

  List<Widget> _buildMatches(OkiColors c, AppState state, List<MapEntry<Category, List<Category>>> matches) {
    if (matches.isEmpty) {
      return [
        OkiEmptyState(
          title: 'Раздел не найден',
          message: 'Попробуйте другое слово — например, «квартира» или «ремонт».',
          icon: Icons.search_rounded,
        ),
      ];
    }
    return [
      for (var i = 0; i < matches.length; i++) ...[
        if (i > 0) const SizedBox(height: 12),
        OkiCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => _go(matches[i].key.slug),
                child: Row(
                  children: [
                    Container(
                      width: 43,
                      height: 43,
                      decoration: BoxDecoration(color: c.circle, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: Icon(
                        categoryIconFor(slug: matches[i].key.slug, name: matches[i].key.name, icon: matches[i].key.icon),
                        size: 21,
                        color: c.primary,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Text(matches[i].key.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text)),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.muted, size: 20),
                  ],
                ),
              ),
              if (matches[i].value.isNotEmpty) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: c.outline.withValues(alpha: 0.6)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kid in matches[i].value) OkiChip(label: kid.name, onTap: () => _go(kid.slug)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildTree(OkiColors c, AppState state, List<Category> roots) {
    final widgets = <Widget>[];
    for (var i = 0; i < roots.length; i++) {
      final root = roots[i];
      final kids = state.childrenOf(root);
      final isOpen = _open.contains(root.id);
      widgets.add(SizedBox(height: i == 0 ? 0 : 12));
      widgets.add(
        OkiCard(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _go(root.slug),
                      child: Row(
                        children: [
                          Container(
                            width: 43,
                            height: 43,
                            decoration: BoxDecoration(color: c.circle, shape: BoxShape.circle),
                            alignment: Alignment.center,
                            child: Icon(
                              categoryIconFor(slug: root.slug, name: root.name, icon: root.icon),
                              size: 21,
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(root.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text)),
                                const SizedBox(height: 3),
                                Text(
                                  kids.isNotEmpty ? '${kids.length} ${plural(kids.length, 'подкатегория', 'подкатегории', 'подкатегорий')}' : 'Без подкатегорий',
                                  style: TextStyle(fontSize: 12, color: c.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (kids.isNotEmpty)
                    OkiCircleIconButton(
                      icon: isOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      filled: false,
                      size: 36,
                      onTap: () => setState(() {
                        if (isOpen) {
                          _open.remove(root.id);
                        } else {
                          _open.add(root.id);
                        }
                      }),
                    ),
                ],
              ),
              if (isOpen && kids.isNotEmpty) ...[
                const SizedBox(height: 13),
                Divider(height: 1, color: c.outline.withValues(alpha: 0.7)),
                const SizedBox(height: 13),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kid in kids) OkiChip(label: kid.name, onTap: () => _go(kid.slug)),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    }
    return widgets;
  }
}
