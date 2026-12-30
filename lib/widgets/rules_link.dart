import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Ненавязчивая ссылка на экран правил (`/rules`) для форм подачи
/// объявлений и видео-шопсов.
class RulesLink extends StatelessWidget {
  const RulesLink({
    super.key,
    this.label = 'Ознакомиться с правилами подачи объявления',
    this.alignment = Alignment.centerLeft,
  });

  final String label;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Align(
      alignment: alignment,
      child: TextButton.icon(
        onPressed: () => Navigator.of(context).pushNamed('/rules'),
        style: TextButton.styleFrom(
          foregroundColor: c.muted,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, height: 1.25),
        ),
        icon: const Icon(Icons.menu_book_outlined, size: 14),
        label: Text(
          label,
          style: const TextStyle(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted),
        ),
      ),
    );
  }
}
