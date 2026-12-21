import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/pages/listing_detail_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

const _longDescription =
    'Продаю смартфон в отличном состоянии. Полный комплект: коробка, зарядное устройство, '
    'чехол и защитное стекло. Устройство использовалось бережно, все функции работают исправно. '
    'Батарея держит заряд целый день, экран без царапин и сколов. '
    'Возможен обмен на другой смартфон с вашей доплатой. '
    'Встреча в центре города или отправка доставкой после оформления заказа.';

ApiClient _detailApi() => ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/settings')) return _json({'site_name': 'OkiOk'});
        if (path.endsWith('/categories')) {
          return _json([
            {'id': '1', 'name': 'Электроника', 'slug': 'electronics'},
          ]);
        }
        if (path.endsWith('/listings/featured')) return _json([]);
        if (path.endsWith('/companies')) return _json([]);
        if (path.endsWith('/geography')) return _json({'regions': []});
        if (path.endsWith('/listings/test-listing')) {
          return _json({
            'listing': {
              'id': 'l1',
              'title': 'Смартфон Samsung Galaxy S23 256 ГБ',
              'slug': 'test-listing',
              'description': _longDescription,
              'price': 54990,
              'currency': 'RUB',
              'category_name': 'Электроника',
              'category_slug': 'electronics',
              'city': 'Москва',
              'district': 'Хамовники',
              'images': ['https://cms.example.test/uploads/1.jpg', 'https://cms.example.test/uploads/2.jpg'],
              'status': 'active',
              'user_id': 'u1',
              'seller_name': 'Иван Петров',
              'phone': '+7 999 123-45-67',
              'hide_phone': false,
              'views_count': 128,
              'condition': 'excellent',
              'is_featured': true,
              'allow_trade': true,
              'created_at': '2026-12-19T10:00:00Z',
              'lat': 55.7558,
              'lng': 37.6173,
              'filters': [
                {'label': 'Память', 'value': '256 ГБ'},
                {'label': 'Цвет', 'value': 'Чёрный'},
              ],
            },
          });
        }
        if (path.endsWith('/listings/test-listing/similar')) {
          return _json([
            {
              'id': 's1',
              'title': 'Похожий смартфон',
              'slug': 'similar-1',
              'description': 'Описание',
              'price': 42000,
              'city': 'Москва',
              'created_at': '2026-12-19T09:00:00Z',
            },
            {
              'id': 's2',
              'title': 'Ещё один смартфон',
              'slug': 'similar-2',
              'description': 'Описание',
              'price': 39000,
              'city': 'Москва',
              'created_at': '2026-12-19T08:00:00Z',
            },
          ]);
        }
        if (path.endsWith('/profiles/u1')) {
          return _json({
            'profile': {
              'id': 'u1',
              'name': 'Иван Петров',
              'role': 'user',
              'created_at': '2025-03-10T12:00:00Z',
            },
          });
        }
        if (path.contains('/reviews/user/u1/aggregate')) {
          return _json({
            'aggregate': {'average': 4.8, 'count': 12},
          });
        }
        if (path.contains('/reviews/listing/l1/aggregate')) {
          return _json({
            'aggregate': {'average': 4.5, 'count': 2},
          });
        }
        if (path.endsWith('/views')) return _json({'ok': true});
        if (path.endsWith('/listings')) {
          return _json([
            {
              'id': 'l1',
              'title': 'Смартфон Samsung Galaxy S23 256 ГБ',
              'slug': 'test-listing',
              'description': _longDescription,
              'price': 54990,
              'city': 'Москва',
            },
          ]);
        }
        return http.Response('{"error":"not found"}', 404);
      }),
    );

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(api: _detailApi());
  await state.init();
  return state;
}

Widget _page(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildOkiTheme(ThemeVariant.light),
        home: const ListingDetailPage(slug: 'test-listing'),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Страница объявления: 320px — все блоки без переполнений', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = await _state();
    await tester.pumpWidget(_page(state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Смартфон Samsung Galaxy S23 256 ГБ'), findsWidgets);
    expect(find.text('54\u00A0990 ₽'), findsWidgets);
    expect(find.text('Описание'), findsOneWidget);
    expect(find.text('Показать полностью'), findsOneWidget);
    expect(find.text('Характеристики'), findsOneWidget);
    expect(find.text('Местоположение'), findsWidgets);
    expect(find.text('Продавец'), findsWidgets);
    expect(find.text('Безопасная сделка'), findsOneWidget);
    expect(find.text('Написать'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Лениво подгруженные данные: похожие и рейтинг продавца.
    await tester.ensureVisible(find.text('Похожие объявления'));
    await tester.pump();
    expect(find.text('Похожие объявления'), findsOneWidget);
    expect(find.text('Похожий смартфон'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Страница объявления: «Показать полностью» раскрывает описание', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = await _state();
    await tester.pumpWidget(_page(state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.ensureVisible(find.text('Показать полностью'));
    await tester.pump();
    await tester.tap(find.text('Показать полностью'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Свернуть'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Страница объявления: широкий экран — две колонки без переполнений', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = await _state();
    await tester.pumpWidget(_page(state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('54\u00A0990 ₽'), findsWidgets);
    expect(find.text('Описание'), findsOneWidget);
    expect(find.text('Продавец'), findsWidgets);
    // На широком экране карточка цены и продавец в правой колонке — выше, чем галерея слева.
    final priceY = tester.getTopLeft(find.text('54\u00A0990 ₽').first).dy;
    final galleryY = tester.getTopLeft(find.byType(PageView).first).dy;
    expect(priceY, greaterThan(galleryY - 200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Страница объявления: кнопка «Показать телефон» раскрывает номер', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = await _state();
    await tester.pumpWidget(_page(state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.ensureVisible(find.text('Показать телефон'));
    await tester.pump();
    await tester.tap(find.text('Показать телефон'));
    await tester.pump();
    expect(find.text('+7 999 123-45-67'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
