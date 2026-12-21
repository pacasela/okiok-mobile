import 'package:material_ui/material_ui.dart';

import '../core/legal_docs.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Статическая правовая/информационная страница (`LegalPage.tsx` / `ContactsPage.tsx`):
/// контакты, оферта, политика конфиденциальности, соглашение, правила.
class StaticPage extends StatelessWidget {
  const StaticPage({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final doc = staticDocs[path] ?? const StaticDoc('Страница', []);
    final isContacts = path == '/contacts';

    return AppShell(
      activePath: path,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 22),
          Text('OkiOk', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 6),
          Text(doc.title, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.15, color: c.text)),
          const SizedBox(height: 16),
          for (var i = 0; i < doc.sections.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            OkiCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isContacts ? _contactIcon(i) : Icons.description_outlined,
                        size: 19,
                        color: c.primary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          doc.sections[i].key,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    doc.sections[i].value,
                    style: TextStyle(fontSize: 13.5, height: 1.55, color: c.muted),
                  ),
                ],
              ),
            ),
          ],
          if (isContacts) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pushNamed('/messages'),
              icon: const Icon(Icons.support_agent_rounded, size: 19),
              label: const Text('Написать в поддержку'),
            ),
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OkiChip(label: 'Оферта', onTap: () => Navigator.of(context).pushNamed('/offer')),
              OkiChip(label: 'Конфиденциальность', onTap: () => Navigator.of(context).pushNamed('/privacy')),
              OkiChip(label: 'Соглашение', onTap: () => Navigator.of(context).pushNamed('/user-agreement')),
              OkiChip(label: 'Правила', onTap: () => Navigator.of(context).pushNamed('/rules')),
            ],
          ),
        ],
      ),
    );
  }

  IconData _contactIcon(int index) {
    switch (index) {
      case 0:
        return Icons.support_agent_rounded;
      case 1:
        return Icons.mail_outline_rounded;
      default:
        return Icons.info_outline_rounded;
    }
  }
}
