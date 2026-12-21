import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import '../widgets/app_shell.dart';

/// 404 — перенос `NotFoundPage.tsx`.
class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return AppShell(
      activePath: '/404',
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('404', style: TextStyle(fontSize: 64, fontWeight: FontWeight.w800, letterSpacing: -2, height: 1, color: c.primary)),
              const SizedBox(height: 12),
              Text('Страница не найдена', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text)),
              const SizedBox(height: 8),
              Text('Такой страницы нет на витрине', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.muted)),
              const SizedBox(height: 22),
              FilledButton(
                onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                child: const Text('На главную'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
