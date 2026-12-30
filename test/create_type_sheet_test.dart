import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/bottom_nav.dart';

Future<void> _openSheet(WidgetTester tester, ThemeVariant variant) async {
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: buildOkiTheme(variant),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showCreateTypeSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('«Что публикуем?»: карточки равны по размеру', (tester) async {
    await _openSheet(tester, ThemeVariant.light);

    final regular = find.byKey(const ValueKey('create-type-card-regular'));
    final shop = find.byKey(const ValueKey('create-type-card-shop'));
    expect(regular, findsOneWidget);
    expect(shop, findsOneWidget);

    final regularSize = tester.getSize(regular);
    final shopSize = tester.getSize(shop);
    expect(regularSize.width, shopSize.width);
    expect(regularSize.height, shopSize.height);
    expect(regularSize.height, greaterThanOrEqualTo(172));
  });

  testWidgets('«Что публикуем?»: светлая тема — светлое окно, тёмная — тёмное', (tester) async {
    await _openSheet(tester, ThemeVariant.light);
    var sheet = tester.widget<Material>(find.byKey(const ValueKey('create-type-sheet')));
    expect(sheet.color, OkiColors.light.surface);
    final regular = find.byKey(const ValueKey('create-type-card-regular'));
    var regularMaterial = tester.widget<Material>(regular);
    expect(regularMaterial.color, OkiColors.light.low);

    // Выбранная карточка подсвечивается цветом темы, а не жёстко тёмным.
    await tester.tap(regular);
    await tester.pump();
    regularMaterial = tester.widget<Material>(regular);
    expect(regularMaterial.color, OkiColors.light.primaryContainer);

    await _openSheet(tester, ThemeVariant.graphite);
    sheet = tester.widget<Material>(find.byKey(const ValueKey('create-type-sheet')));
    expect(sheet.color, OkiColors.graphite.surface);
    expect(sheet.color, isNot(OkiColors.light.surface));
  });

  testWidgets('«Что публикуем?»: на экране 320px нет переполнений, карточки равны', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openSheet(tester, ThemeVariant.light);
    expect(tester.takeException(), isNull);
    final regular = tester.getSize(find.byKey(const ValueKey('create-type-card-regular')));
    final shop = tester.getSize(find.byKey(const ValueKey('create-type-card-shop')));
    expect(regular, shop);
  });
}
