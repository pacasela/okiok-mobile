import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/listing_card.dart';

/// Избранное — перенос вкладки `FavoritesTab` из `DashboardPage.tsx`
/// (отдельная страница `/dashboard/favorites`).
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (!state.isLoggedIn) {
        Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': '/dashboard/favorites'});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    if (!state.isLoggedIn) return const SizedBox.shrink();
    final favs = state.favoriteListings;

    return AppShell(
      activePath: '/dashboard',
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding),
            sliver: SliverList.list(
              children: [
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Личный кабинет', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                          const SizedBox(height: 4),
                          Text('Избранное', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pushReplacementNamed('/dashboard'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: c.low,
                        side: BorderSide(color: c.outline.withValues(alpha: 0.6)),
                        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('В кабинет'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (favs.isEmpty)
                  OkiEmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: 'Избранное пусто',
                    message: 'Добавляйте объявления в избранное, чтобы не потерять',
                    actionLabel: 'Найти объявления',
                    onAction: () => Navigator.of(context).pushNamedAndRemoveUntil('/catalog', (r) => r.isFirst),
                  )
                else ...[
                  Text(
                    '${favs.length} ${plural(favs.length, 'объявление', 'объявления', 'объявлений')}',
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          // Ленивая сетка: сотни избранных не строятся все сразу.
          if (favs.isNotEmpty)
            SliverListingGrid(
              listings: favs,
              padding: const EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }
}
