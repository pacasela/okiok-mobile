import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/app.dart';
import 'package:okiok_mobile/core/formatters.dart';
import 'package:okiok_mobile/core/push.dart';
import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/widgets/app_shell.dart';

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Тестовый API OkiOk: отвечает реальными по форме JSON-данными.
/// [detailStatus] — ответ на `GET /listings/:slug`, [buyResponse] — ответ
/// `POST /services/buy`.
ApiClient onlineApi({int detailStatus = 404, Map<String, dynamic>? buyResponse}) => ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/services/buy')) {
          return _json(buyResponse ?? {'order': {}, 'balance': 100, 'listing': null});
        }
        if (path.endsWith('/settings')) {
          return _json({
            'site_name': 'OkiOk',
            'hero_title': 'Тестовый заголовок',
            'hero_subtitle': 'Настоящие данные из API',
          });
        }
        if (path.endsWith('/categories')) {
          return _json([
            {'id': '1', 'name': 'Электроника', 'slug': 'electronics'},
            {'id': '101', 'name': 'Смартфоны', 'slug': 'smartphones', 'parent_id': '1'},
          ]);
        }
        if (path.endsWith('/listings/featured')) {
          return _json([
            {'id': 'l2', 'title': 'VIP товар', 'slug': 'vip-tovar', 'description': 'Описание VIP', 'price': 9000, 'city': 'Москва', 'is_featured': true},
          ]);
        }
        if (path.endsWith('/listings')) {
          return _json([
            {'id': 'l1', 'title': 'Смартфон из API', 'slug': 'smartfon-iz-api', 'description': 'Настоящее объявление', 'price': 15000, 'city': 'Москва', 'category_id': '101', 'created_at': '2026-12-19T10:00:00'},
          ]);
        }
        if (path.endsWith('/companies')) {
          return _json([
            {'id': 'c1', 'name': 'Магазин из API', 'slug': 'magazin-iz-api'},
          ]);
        }
        if (path.endsWith('/geography')) {
          return _json({
            'regions': [
              {
                'id': 'r1',
                'name': 'Москва',
                'cities': [
                  {'id': 'ct1', 'name': 'Москва'},
                  {'id': 'ct2', 'name': 'Химки'},
                ],
              },
            ],
          });
        }
        if (path.contains('/listings/')) {
          return http.Response('{"message":"listing unavailable"}', detailStatus);
        }
        return http.Response('{"message":"not found"}', 404);
      }),
    );

/// API, который всегда отвечает ошибкой — заглушек быть не должно.
ApiClient offlineApi() => ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => http.Response('{"message":"offline"}', 503)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Русские форматтеры цен и склонений', () {
    expect(formatPrice(12500), '12\u00A0500 ₽');
    expect(formatPrice(990, 'USD'), r'990 $');
    expect(formatPrice(null), '0 ₽');
    expect(plural(1, 'объявление', 'объявления', 'объявлений'), 'объявление');
    expect(plural(3, 'объявление', 'объявления', 'объявлений'), 'объявления');
    expect(plural(11, 'объявление', 'объявления', 'объявлений'), 'объявлений');
  });

  test('AppState загружает реальные данные API (без демо-заглушек)', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: onlineApi());
    await state.init();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(state.initialized, isTrue);
    expect(state.homeError, isNull);
    expect(state.listings.map((l) => l.title), contains('Смартфон из API'));
    expect(state.featured.map((l) => l.title), contains('VIP товар'));
    expect(state.companies.map((c) => c.name), contains('Магазин из API'));
    expect(state.settings.heroTitle, 'Тестовый заголовок');
    expect(state.rootCategories.map((c) => c.name), contains('Электроника'));
    expect(state.rootCategories.first.children.map((c) => c.name), contains('Смартфоны'));
    expect(state.cities, contains('Химки'));
  });

  test('fetchDictItems передаёт q и parent (контракт справочников)', () async {
    Uri? captured;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        captured = request.url;
        return _json({
          'items': [
            {'id': 'm1', 'name': 'Camry'},
          ],
        });
      }),
    );

    final rows = await api.fetchDictItems('car_model', parentId: 'brand-1', search: 'Cam');
    expect(rows.single['name'], 'Camry');
    expect(captured?.queryParameters['q'], 'Cam');
    expect(captured?.queryParameters['parent'], 'brand-1');
  });

  test('Listing: old_price парсится из API', () {
    final withOld = Listing.fromJson({
      'id': 'l1', 'title': 'Товар', 'slug': 'tovar', 'description': 'd',
      'price': 1000, 'old_price': 1500,
    });
    expect(withOld.oldPrice, 1500);
    final withoutOld = Listing.fromJson({
      'id': 'l2', 'title': 'Товар', 'slug': 'tovar-2', 'description': 'd', 'price': 1000,
    });
    expect(withoutOld.oldPrice, isNull);
  });

  test('Категории: поиск работает на любой глубине дерева', () {
    final state = AppState(api: onlineApi());
    state.categories = [
      Category(
        id: '1', name: 'Электроника', slug: 'electronics',
        children: [
          Category(
            id: '2', name: 'Телефоны', slug: 'phones', parentId: '1',
            children: [
              Category(id: '3', name: 'Смартфоны', slug: 'smartphones', parentId: '2'),
            ],
          ),
        ],
      ),
    ];
    expect(state.categoryBySlug('smartphones')?.id, '3');
    expect(state.categoryById('3')?.name, 'Смартфоны');
    expect(state.categoryBySlug('missing'), isNull);
  });

  test('fetchListing: 404 убирает объявление из ленты и избранного', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: onlineApi());
    await state.init();
    expect(state.listings.map((l) => l.id), contains('l1'));

    await state.toggleFavorite('l1');
    expect(state.favorites, contains('l1'));

    final found = await state.fetchListing('smartfon-iz-api');
    expect(found, isNull);
    expect(state.listings.map((l) => l.id), isNot(contains('l1')));
    expect(state.favorites, isNot(contains('l1')));
  });

  test('loadHomeData: объявление, исчезнувшее с сервера, не воскресает из кэша', () async {
    SharedPreferences.setMockInitialValues({});
    var includeListing = true;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/settings')) return _json({});
        if (path.endsWith('/categories')) return _json([]);
        if (path.endsWith('/listings/featured')) return _json([]);
        if (path.endsWith('/listings')) {
          return _json(includeListing
              ? [
                  {'id': 'l1', 'title': 'Удаляемое объявление', 'slug': 'gone', 'price': 10, 'created_at': '2026-12-19T10:00:00'},
                ]
              : []);
        }
        if (path.endsWith('/companies')) return _json([]);
        if (path.endsWith('/geography')) return _json({'regions': []});
        return http.Response('{"message":"not found"}', 404);
      }),
    );
    final state = AppState(api: api);
    await state.init();
    expect(state.listings.map((l) => l.id), contains('l1'));

    includeListing = false;
    await state.loadHomeData();
    expect(state.listings.map((l) => l.id), isNot(contains('l1')));
  });

  test('fetchListing: при сетевой ошибке показывается локальная копия', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: onlineApi(detailStatus: 503));
    await state.init();

    final found = await state.fetchListing('smartfon-iz-api');
    expect(found?.id, 'l1');
  });

  test('buyService: флаги услуги применяются к объявлению сразу', () async {
    SharedPreferences.setMockInitialValues({'board_token': 'test-token'});
    final state = AppState(api: onlineApi(buyResponse: {
      'order': {'id': 'o1'},
      'balance': 321,
      'listing': {
        'id': 'l1',
        'status': 'active',
        'is_featured': false,
        'is_highlighted': true,
        'is_urgent': false,
      },
    }));
    await state.init();

    final result = await state.buyService(name: 'Выделение цветом', price: 79, listingId: 'l1', serviceId: 's1');
    expect(result.ok, isTrue);
    expect(state.walletBalance, 321);
    final listing = state.listings.firstWhere((l) => l.id == 'l1');
    expect(listing.isHighlighted, isTrue);
    expect(listing.isFeatured, isFalse);
  });

  test('AppState: при недоступном API нет демо-данных, только ошибка', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: offlineApi());
    await state.init();

    expect(state.initialized, isTrue);
    expect(state.homeError, isNotNull);
    expect(state.listings, isEmpty);
    expect(state.companies, isEmpty);
    expect(state.categories, isEmpty);
  });

  testWidgets('OkiApp: главная показывает данные API', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: onlineApi());
    await state.init();

    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(value: state, child: const OkiApp()));
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Каталог'), findsOneWidget);
    expect(find.text('Электроника'), findsWidgets);
    // Главная на слайверах: секция ниже вьюпорта строится лениво, поэтому
    // доскролливаем до неё (раньше Column строил всё дерево сразу).
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();
    expect(find.text('Новые объявления'), findsOneWidget);
    // Блок hero «Найдите всё, что нужно» в приложении убран.
    expect(find.text('Тестовый заголовок'), findsNothing);
    expect(find.text('Найдите всё, что нужно'), findsNothing);
  });

  testWidgets('OkiApp: сплэш ждёт первичную загрузку главной', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final gate = Completer<void>();
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/settings')) {
          await gate.future;
          return _json({'site_name': 'OkiOk'});
        }
        if (path.endsWith('/categories')) {
          return _json([
            {'id': '1', 'name': 'Электроника', 'slug': 'electronics'},
          ]);
        }
        if (path.endsWith('/listings/featured')) return _json([]);
        if (path.endsWith('/listings')) {
          return _json({
            'listings': [
              {'id': 'l1', 'title': 'Товар из фона', 'slug': 'tovar', 'description': 'Описание', 'price': 10},
            ],
            'total': 1,
            'page': 1,
            'totalPages': 1,
          });
        }
        if (path.endsWith('/companies')) return _json([]);
        if (path.endsWith('/home-config')) return _json({'modules': []});
        if (path.endsWith('/services/shop-companies') || path.endsWith('/services/premium-companies')) {
          return _json({'companies': []});
        }
        if (path.endsWith('/geography')) return _json({'regions': []});
        if (path.endsWith('/modules/active')) return _json({'modules': []});
        return http.Response('{}', 404);
      }),
    );
    final state = AppState(api: api);
    unawaited(state.init());
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(value: state, child: const OkiApp()),
    );
    await tester.pump();
    // Минимальная длительность сплэша (1.8 с) прошла, но главная ещё грузится.
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Загрузка'), findsOneWidget);

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Загрузка'), findsNothing);
    expect(find.text('Каталог'), findsOneWidget);
    expect(find.text('Товар из фона'), findsWidgets);
  });

  testWidgets('OkiApp: при недоступном API показывает ошибку и «Повторить»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: offlineApi());
    await state.init();

    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(value: state, child: const OkiApp()));
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Не удалось загрузить данные'), findsOneWidget);
    expect(find.text('Повторить'), findsWidgets);
  });

  testWidgets('OkiApp: полноэкранный загрузчик до инициализации', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: offlineApi());

    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(value: state, child: const OkiApp()));
    await tester.pump();

    expect(find.text('Загрузка'), findsOneWidget);
  });

  testWidgets('OkiSubPage показывает переданный bottomBar (поле ввода чата)', (tester) async {
    final state = AppState();
    addTearDown(state.dispose);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const MaterialApp(
        home: OkiSubPage(
          title: 'Диалог',
          showBottomNav: false,
          bottomBar: Text('COMPOSER'),
          child: SizedBox(),
        ),
      ),
    ));
    expect(find.text('COMPOSER'), findsOneWidget);
  });

  testWidgets('Экран загрузки OkiOk рендерится без переполнений', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OkiFullScreenLoader()));
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Доска объявлений'), findsOneWidget);
    expect(find.text('Загрузка'), findsOneWidget);
    expect(find.byKey(const ValueKey('oki-splash-icon')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('resolvePushLink: маршрутизация push', () {    test('пустой payload ничего не открывает (не уведомления)', () {
      expect(resolvePushLink('', ''), isNull);
    });

    test('тип без ссылки ведёт в ожидаемый раздел', () {
      expect(resolvePushLink('', 'message'), '/messages');
      expect(resolvePushLink('', 'support'), '/messages');
      expect(resolvePushLink('', 'listing'), '/notifications');
    });

    test('админские ссылки сохраняются, старый формат конвертируется', () {
      expect(resolvePushLink('/admin', ''), '/admin');
      expect(resolvePushLink('/admin/support', ''), '/admin/support');
      expect(resolvePushLink('/admin/support/abc-123', ''), '/admin/support/abc-123');
      expect(resolvePushLink('/admin?tab=support&id=abc-123', ''), '/admin/support/abc-123');
      expect(resolvePushLink('/admin?tab=ads', ''), '/admin/ads');
      expect(resolvePushLink('/admin?tab=', ''), '/admin/dashboard');
    });

    test('абсолютная ссылка превращается в путь', () {
      expect(resolvePushLink('https://cms.example.test/admin/complaints?id=1', ''), '/admin/complaints?id=1');
    });

    test('профиль и вступление в компанию', () {
      expect(resolvePushLink('/profile', ''), '/dashboard/profile');
      expect(resolvePushLink('/company/join/ABC123', ''), '/company/join/ABC123');
      expect(resolvePushLink('/company/foo/join/XYZ?x=1', ''), '/company/join/XYZ');
    });
  });
}
