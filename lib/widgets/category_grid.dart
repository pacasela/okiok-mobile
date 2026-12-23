import 'package:material_ui/material_ui.dart';

import '../core/category_icons.dart';
import '../data/models.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Сетка категорий: 4 колонки на мобильных (`.ok-category-grid`),
/// круг 40×40 с иконкой категории, подпись в 1–2 строки.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({super.key, required this.categories, this.limit, this.columns = 4, this.compact = false});

  final List<Category> categories;
  final int? limit;
  final int columns;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final list = limit != null && limit! > 0 ? categories.take(limit!).toList() : categories;
    return LayoutBuilder(
      builder: (context, constraints) {
        const hGap = 4.0;
        const vGap = 10.0;
        final w = (constraints.maxWidth - hGap * (columns - 1)) / columns;
        return Wrap(
          spacing: hGap,
          runSpacing: vGap,
          children: [
            for (final cat in list)
              SizedBox(
                width: w,
                child: _CategoryTile(category: cat, compact: compact),
              ),
          ],
        );
      },
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.compact});

  final Category category;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final icon = categoryIconFor(slug: category.slug, name: category.name, icon: category.icon);
    final screenW = MediaQuery.sizeOf(context).width;
    final fontSize = compact ? 12.0 : (screenW * 0.0275).clamp(9.5, 10.5).toDouble();

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pushNamed('/category/${category.slug}', arguments: {'title': category.name}),
        child: Container(
          // Фиксированная высота: иначе плитки с названием в 1 и 2 строки
          // получались разного размера и сетка выглядела «кривой».
          height: compact ? 92 : 84,
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: compact ? 44 : 40,
                height: compact ? 44 : 40,
                decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(icon, size: 22, color: c.onContainer),
              ),
              const SizedBox(height: 6),
              Text(
                category.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.18,
                  letterSpacing: -0.2,
                  fontWeight: FontWeight.w500,
                  color: c.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Скелетон сетки категорий.
class CategoryGridSkeleton extends StatelessWidget {
  const CategoryGridSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = (constraints.maxWidth - 12) / 4;
        return Wrap(
          spacing: 4,
          runSpacing: 10,
          children: [
            for (var i = 0; i < 8; i++)
              SizedBox(
                width: w,
                height: 76,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Skeleton(width: 40, height: 40, radius: 20),
                    SizedBox(height: 8),
                    Skeleton(width: 56, height: 10),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
