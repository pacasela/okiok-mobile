import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/legal_docs.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Статическая правовая/информационная страница (`LegalPage.tsx` / `ContactsPage.tsx`):
/// контакты, оферта, политика конфиденциальности, соглашение, правила.
class StaticPage extends StatelessWidget {
  const StaticPage({super.key, required this.path});

  final String path;

  /// Заглушка телефона из старых настроек — не показываем её пользователям.
  static const _placeholderPhone = '+7 800 000-00-00';

  /// Контакты берём из настроек сайта (`GET /api/settings`), а не из
  /// захардкоженных заглушек: реквизиты, телефон и email меняются в админке.
  List<MapEntry<String, String>> _contactSections(SiteSettings s) {
    final name = s.contactName.trim();
    final inn = s.contactInn.trim();
    final phone = s.contactPhone.trim();
    final email = s.contactEmail.trim();
    final out = <MapEntry<String, String>>[];
    if (name.isNotEmpty) {
      out.add(MapEntry('Юридическое лицо', inn.isNotEmpty ? '$name\nИНН: $inn' : name));
    } else if (inn.isNotEmpty) {
      out.add(MapEntry('ИНН', inn));
    }
    if (phone.isNotEmpty && phone.replaceAll(' ', '') != _placeholderPhone.replaceAll(' ', '')) {
      out.add(MapEntry('Телефон', phone));
    }
    if (email.isNotEmpty) out.add(MapEntry('Email', email));
    out.add(MapEntry(
      'Сотрудничество и реклама',
      email.isNotEmpty
          ? 'По вопросам сотрудничества и рекламы пишите на $email. Мы отвечаем в течение 24 часов в рабочие дни.'
          : 'Свяжитесь с нами через службу поддержки в приложении.',
    ));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final doc = staticDocs[path] ?? const StaticDoc('Страница', []);
    final isContacts = path == '/contacts';
    final settings = context.watch<AppState>().settings;
    final sections = isContacts ? _contactSections(settings) : doc.sections;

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
          for (var i = 0; i < sections.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            OkiCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isContacts ? _contactIcon(sections[i].key) : Icons.description_outlined,
                        size: 19,
                        color: c.primary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          sections[i].key,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    sections[i].value,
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

  IconData _contactIcon(String title) {
    if (title == 'Телефон') return Icons.phone_outlined;
    if (title == 'Email') return Icons.mail_outline_rounded;
    if (title == 'Юридическое лицо' || title == 'ИНН') return Icons.business_outlined;
    if (title == 'Сотрудничество и реклама') return Icons.campaign_outlined;
    return Icons.info_outline_rounded;
  }
}
