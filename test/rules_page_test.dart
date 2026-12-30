import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/pages/static_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/rules_link.dart';

void main() {
  Widget wrap(Widget child) => ChangeNotifierProvider<AppState>.value(
        value: AppState(),
        child: MaterialApp(theme: buildOkiTheme(ThemeVariant.light), home: child),
      );

  testWidgets('Экран правил: разделы про запрещённые товары и видео-шопсы', (tester) async {
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const StaticPage(path: '/rules')));
    await tester.pump();

    expect(find.text('Правила размещения'), findsOneWidget);
    expect(find.text('Общие требования'), findsOneWidget);
    expect(find.text('Что запрещено продавать и предлагать'), findsOneWidget);
    expect(find.text('Правила видео-шопсов'), findsOneWidget);
    expect(find.textContaining('Наркотики, психотропные вещества'), findsOneWidget);
    expect(find.textContaining('В видео-шопс можно загрузить только видео'), findsOneWidget);
  });

  testWidgets('RulesLink открывает экран правил', (tester) async {
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: AppState(),
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: Builder(
            builder: (context) => Scaffold(body: Center(child: const RulesLink())),
          ),
          routes: {
            '/rules': (_) => const StaticPage(path: '/rules'),
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Ознакомиться с правилами подачи объявления'), findsOneWidget);
    await tester.tap(find.text('Ознакомиться с правилами подачи объявления'));
    await tester.pumpAndSettle();
    expect(find.text('Правила размещения'), findsOneWidget);
    expect(find.text('Правила видео-шопсов'), findsOneWidget);
  });

  testWidgets('Экран правил на 320px без переполнений', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 2000 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(const StaticPage(path: '/rules')));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
