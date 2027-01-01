import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/search_history.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/header.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SearchHistory', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('normalize: обрезает пробелы, схлопывает повторы и дубли без учёта регистра', () {
      final list = SearchHistory.normalize([
        '  Диван  ',
        'диван',
        'стол   обеденный',
        '',
        '   ',
        'Велосипед',
        'ДИВАН',
      ]);
      expect(list, ['Диван', 'стол обеденный', 'Велосипед']);
    });

    test('normalize: оставляет не больше maxItems записей', () {
      final raw = List.generate(12, (i) => 'запрос $i');
      final list = SearchHistory.normalize(raw);
      expect(list.length, SearchHistory.maxItems);
      expect(list.first, 'запрос 0');
      expect(list.last, 'запрос 7');
    });

    test('add: сохраняет, поднимает повтор наверх и игнорирует пустые', () async {
      expect(await SearchHistory.add('диван'), ['диван']);
      expect(await SearchHistory.add('стол'), ['стол', 'диван']);
      expect(await SearchHistory.add('  ДИВАН '), ['ДИВАН', 'стол']);
      expect(await SearchHistory.add('   '), ['ДИВАН', 'стол']);
      expect(await SearchHistory.load(), ['ДИВАН', 'стол']);
    });

    test('add: список не растёт больше maxItems', () async {
      for (var i = 0; i < 10; i++) {
        await SearchHistory.add('запрос $i');
      }
      final list = await SearchHistory.load();
      expect(list.length, SearchHistory.maxItems);
      expect(list.first, 'запрос 9');
      expect(list.contains('запрос 0'), isFalse);
    });

    test('remove: удаляет один запрос без учёта регистра, clear очищает всё', () async {
      await SearchHistory.add('диван');
      await SearchHistory.add('стол');
      await SearchHistory.add('велосипед');

      expect(await SearchHistory.remove('СТОЛ'), ['велосипед', 'диван']);
      expect(await SearchHistory.remove('нет такого'), ['велосипед', 'диван']);
      expect(await SearchHistory.clear(), isEmpty);
      expect(await SearchHistory.load(), isEmpty);
    });
  });

  group('Шапка: поиск с историей и подсказками', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<RouteSettings? Function()> pumpHeader(
      WidgetTester tester, {
      AppState? state,
      Size size = const Size(390, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      RouteSettings? lastRoute;
      final appState = state ?? AppState();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: appState,
          child: MaterialApp(
            theme: buildOkiTheme(ThemeVariant.light),
            home: const Scaffold(body: OkiHeader()),
            onGenerateRoute: (settings) {
              lastRoute = settings;
              return MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Цель')));
            },
          ),
        ),
      );
      return () => lastRoute;
    }

    testWidgets('История показывается при открытии, удаляется по одному и очищается', (tester) async {
      SharedPreferences.setMockInitialValues({
        SearchHistory.storageKey: ['диван', 'велосипед'],
      });
      await pumpHeader(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Поиск'));
      await tester.pumpAndSettle();

      expect(find.text('История поиска'), findsOneWidget);
      expect(find.text('диван'), findsOneWidget);
      expect(find.text('велосипед'), findsOneWidget);
      expect(find.text('Популярные категории'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('search-history-remove-диван')));
      await tester.pumpAndSettle();
      expect(find.text('диван'), findsNothing);
      expect(find.text('велосипед'), findsOneWidget);
      expect(await SearchHistory.load(), ['велосипед']);

      await tester.tap(find.text('Очистить'));
      await tester.pumpAndSettle();
      expect(find.text('История поиска'), findsNothing);
      expect(await SearchHistory.load(), isEmpty);
    });

    testWidgets('Тап по истории открывает поиск и поднимает запрос наверх', (tester) async {
      SharedPreferences.setMockInitialValues({
        SearchHistory.storageKey: ['диван', 'велосипед'],
      });
      final getRoute = await pumpHeader(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Поиск'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('велосипед'));
      await tester.pumpAndSettle();

      final route = getRoute();
      expect(route?.name, '/search');
      expect((route?.arguments as Map)['query'], 'велосипед');
      expect(await SearchHistory.load(), ['велосипед', 'диван']);
    });

    testWidgets('Ввод города показывает подсказки и открывает поиск по городу', (tester) async {
      final state = AppState()
        ..cities = ['Москва', 'Московская область', 'Казань']
        ..categories = [
          const Category(id: '1', name: 'Электроника', slug: 'electronics', listingsCount: 50),
          const Category(id: '2', name: 'Транспорт', slug: 'transport', listingsCount: 30),
        ];
      final getRoute = await pumpHeader(tester, state: state);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Поиск'));
      await tester.pumpAndSettle();
      expect(find.text('Популярные категории'), findsOneWidget);
      expect(find.text('Электроника'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Мос');
      await tester.pumpAndSettle();
      expect(find.text('Искать «Мос»'), findsOneWidget);
      expect(find.text('Москва'), findsOneWidget);
      expect(find.text('Московская область'), findsOneWidget);
      expect(find.text('Казань'), findsNothing);

      await tester.tap(find.text('Москва'));
      await tester.pumpAndSettle();
      final route = getRoute();
      expect(route?.name, '/search');
      expect((route?.arguments as Map)['city'], 'Москва');
      expect((route?.arguments as Map)['query'], isNull);
    });

    testWidgets('Ввод названия категории открывает категорию', (tester) async {
      final state = AppState()
        ..categories = [
          const Category(id: '1', name: 'Электроника', slug: 'electronics', listingsCount: 50),
          const Category(id: '2', name: 'Дом и сад', slug: 'home', listingsCount: 10),
        ];
      final getRoute = await pumpHeader(tester, state: state);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Поиск'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'элек');
      await tester.pumpAndSettle();
      expect(find.text('Категории'), findsOneWidget);
      expect(find.text('Категория'), findsOneWidget);

      await tester.tap(find.text('Электроника'));
      await tester.pumpAndSettle();
      final route = getRoute();
      expect(route?.name, '/category/electronics');
    });

    testWidgets('Поиск по кнопке «Найти» сохраняет запрос в историю', (tester) async {
      final getRoute = await pumpHeader(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Поиск'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '  пылесос ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Найти'));
      await tester.pumpAndSettle();

      final route = getRoute();
      expect(route?.name, '/search');
      expect((route?.arguments as Map)['query'], 'пылесос');
      expect(await SearchHistory.load(), ['пылесос']);
    });

    testWidgets('320px: подсказки и история без переполнений', (tester) async {
      SharedPreferences.setMockInitialValues({
        SearchHistory.storageKey: ['очень длинный поисковый запрос про диван', 'велосипед'],
      });
      final state = AppState()
        ..cities = ['Москва', 'Московская область', 'Казань']
        ..categories = [
          const Category(id: '1', name: 'Электроника', slug: 'electronics', listingsCount: 50),
          const Category(id: '2', name: 'Транспорт', slug: 'transport', listingsCount: 30),
        ];
      await pumpHeader(tester, state: state, size: const Size(320, 560));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Поиск'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField), 'Мо');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
