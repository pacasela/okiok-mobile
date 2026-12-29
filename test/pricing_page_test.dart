import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/pages/pricing_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _listing({
  String id = 'l1',
  String title = 'Мой телефон',
  String? companyId,
  String? companySlug,
  String status = 'active',
}) =>
    {
      'id': id,
      'title': title,
      'slug': 'slug-$id',
      'description': 'Описание',
      'price': 1000,
      'status': status,
      'user_id': 'u1',
      if (companyId != null) 'company_id': companyId,
      if (companySlug != null) 'company_slug': companySlug,
    };

List<Map<String, dynamic>> _catalog() => [
      {'id': 's1', 'code': 'bump', 'name': 'Поднятие', 'target': 'individual', 'type': 'boost', 'price': 100, 'duration_days': 7, 'description': 'Топ'},
      {'id': 's2', 'code': 'vip', 'name': 'VIP', 'target': 'individual', 'type': 'vip', 'price': 500, 'duration_days': 30, 'description': 'Бейдж'},
      {'id': 'p1', 'code': 'pkg_basic', 'name': 'Базовый', 'target': 'package', 'type': 'package', 'price': 990, 'duration_days': 30, 'description': 'Пакет'},
      {'id': 'p2', 'code': 'pkg_advanced', 'name': 'Продвинутый', 'target': 'package', 'type': 'package', 'price': 2490, 'duration_days': 30, 'description': 'Пакет'},
    ];

/// Имитирует актуальный сервер: каталог отдаёт только individual/package,
/// `/listings/by-id/:id` и `/listings/user/:id` — реальные объявления.
ApiClient _api({
  required List<Map<String, dynamic>> userListings,
  Map<String, dynamic>? byId,
  List<Map<String, dynamic>>? purchases,
}) =>
    ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/services') && request.method == 'GET') return _json({'services': _catalog()});
        if (path.endsWith('/packages/matrix')) {
          return _json({
            'packages': [
              {'name': 'Базовый', 'features': {'bump': 2, 'highlight': 3}},
              {'name': 'Продвинутый', 'features': {'bump': 2, 'highlight': 0}},
            ],
            'features': [
              {'key': 'bump', 'label': 'Поднятие в топ', 'type': 'count'},
              {'key': 'highlight', 'label': 'Выделение цветом', 'type': 'count'},
              {'key': 'seo', 'label': 'SEO-ссылка', 'type': 'bool'},
            ],
          });
        }
        if (path.contains('/listings/by-id/')) return _json(byId ?? {});
        if (path.contains('/listings/user/')) return _json({'listings': userListings});
        if (path.endsWith('/services/buy') && request.method == 'POST') {
          purchases?.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _json({'balance': 5000, 'listing': null});
        }
        return _jsonStatus({'error': 'not found: $path'}, 404);
      }),
    );

http.Response _jsonStatus(Object body, int status) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrap(Widget child, AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: child,
        routes: {'/dashboard': (_) => const SizedBox.shrink()},
      ),
    );

AppState _state(ApiClient api) {
  final state = AppState(api: api)
    ..token = 'test-token'
    ..user = const User(id: 'u1', name: 'Тест', email: 'test@example.ru');
  return state;
}

void _setSize(WidgetTester tester, [double width = 390]) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('/pricing?tab=company: только пакеты, без поштучных услуг компаний', (tester) async {
    _setSize(tester);
    final state = _state(_api(userListings: []));
    await tester.pumpWidget(_wrap(const PricingPage(initialTab: 'company'), state));
    await tester.pumpAndSettle();

    expect(find.text('Пакеты услуг'), findsOneWidget);
    expect(find.text('Базовый'), findsWidgets);
    expect(find.text('Продвинутый'), findsWidgets);
    expect(find.text('Отдельные услуги'), findsNothing);
    expect(find.text('Поднятие'), findsNothing);

    // Матрица показывает счётчики как ×N / —.
    await tester.tap(find.text('Сравнить'));
    await tester.pumpAndSettle();
    expect(find.text('×2'), findsWidgets);
    expect(find.text('×3'), findsWidgets);
    expect(find.text('—'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('promoteId для личного объявления: услуги сразу применяются к нему, без модалки', (tester) async {
    _setSize(tester);
    final purchases = <Map<String, dynamic>>[];
    final origin = _listing(id: 'l1', title: 'Телефон из объявления');
    final api = _api(
      userListings: [origin, _listing(id: 'l2', title: 'Другое объявление')],
      byId: origin,
      purchases: purchases,
    );
    final state = _state(api);
    await tester.pumpWidget(_wrap(const PricingPage(promoteId: 'l1'), state));
    await tester.pumpAndSettle();

    expect(find.text('Выбранное объявление'), findsOneWidget);
    expect(find.text('Телефон из объявления'), findsOneWidget);
    expect(find.text('Поднятие'), findsOneWidget);
    expect(find.text('VIP'), findsOneWidget);
    expect(find.text('Другое объявление'), findsNothing);

    // Покупка сразу отправляет услугу для исходного объявления:
    // шторка выбора других объявлений не открывается.
    final buyButton = find.widgetWithText(FilledButton, 'Купить').first;
    await tester.ensureVisible(buyButton);
    await tester.tap(buyButton);
    await tester.pump();
    expect(find.text('Выберите объявление'), findsNothing);
    await tester.pumpAndSettle();

    expect(find.text('Выберите объявление'), findsNothing);
    expect(purchases, hasLength(1));
    expect(purchases.single['service_id'], 's1');
    expect(purchases.single['listing_id'], 'l1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('/pricing без promoteId: покупка открывает шторку выбора объявления', (tester) async {
    _setSize(tester);
    final purchases = <Map<String, dynamic>>[];
    final api = _api(
      userListings: [
        _listing(id: 'l1', title: 'Телефон из объявления'),
        _listing(id: 'l2', title: 'Другое объявление'),
      ],
      purchases: purchases,
    );
    final state = _state(api);
    await tester.pumpWidget(_wrap(const PricingPage(), state));
    await tester.pumpAndSettle();

    expect(find.text('Платные услуги'), findsOneWidget);
    expect(find.text('Выберите объявление'), findsNothing);

    final buyButton = find.widgetWithText(FilledButton, 'Купить').first;
    await tester.ensureVisible(buyButton);
    await tester.tap(buyButton);
    await tester.pumpAndSettle();

    expect(find.text('Выберите объявление'), findsOneWidget);
    expect(find.text('Другое объявление'), findsOneWidget);
    expect(find.text('Исходное объявление'), findsNothing);
    expect(purchases, isEmpty);

    await tester.tap(find.text('Другое объявление'));
    await tester.pumpAndSettle();

    expect(purchases, hasLength(1));
    expect(purchases.single['service_id'], 's1');
    expect(purchases.single['listing_id'], 'l2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('promoteId для объявления компании: открываются тарифы компаний, без модалки', (tester) async {
    _setSize(tester);
    final companyListing = _listing(
      id: 'lc1',
      title: 'Товар магазина',
      companyId: 'c1',
      companySlug: 'alfa',
    );
    final state = _state(_api(userListings: [companyListing], byId: companyListing));
    await tester.pumpWidget(_wrap(const PricingPage(promoteId: 'lc1'), state));
    await tester.pumpAndSettle();

    expect(find.text('Объявление компании'), findsOneWidget);
    expect(find.text('Пакеты услуг'), findsOneWidget);
    expect(find.text('Базовый'), findsWidgets);
    expect(find.text('Выберите объявление'), findsNothing);
    expect(find.text('Отдельные услуги'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
