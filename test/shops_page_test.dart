import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/pages/shops_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> item(String id, {bool outOfStock = false, String? caption}) => {
      'id': id,
      'kind': 'company',
      'media_type': 'video',
      'media_url': '/uploads/$id.mp4',
      'cover_image': '/uploads/$id.jpg',
      'caption': caption ?? 'Шопс $id',
      'views': 3,
      'created_at': '2026-12-22T10:00:00Z',
      'owner': {
        'id': 'c1',
        'name': 'ТехноМир',
        'slug': 'tehnomir',
        'avatar': '',
        'user_id': 'u9',
        'can_comment_as_company': true,
      },
      'product': {
        'id': 'l1',
        'title': 'Смартфон',
        'price': 19990,
        'slug': 'smartphone',
        'image': null,
        'company_category_name': 'Телефоны',
      },
      'likes': {'count': 2, 'liked': false},
      'replies_count': 1,
      'subscribed': false,
      'is_out_of_stock': outOfStock,
    };

Widget _wrap(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: const ShopsPage(),
      ),
    );

void _setSize(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('320px: лента показывает шопс и считает просмотр один раз', (tester) async {
    _setSize(tester, 320);
    final calls = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.method == 'POST') return _json({'views': 4});
        return _json({
          'stories': [item('s1')],
          'has_more': false,
          'next_offset': 1,
        });
      }),
    );
    final state = AppState(api: api);

    await tester.pumpWidget(_wrap(state));
    await tester.pumpAndSettle();

    expect(find.text('ТехноМир'), findsOneWidget);
    expect(find.text('Шопс s1'), findsOneWidget);
    expect(find.text('Смартфон'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c == 'POST /api/stories/s1/views'), hasLength(1));

    // Повторный показ того же слайда не повторяет запрос.
    await tester.pump(const Duration(seconds: 2));
    expect(calls.where((c) => c == 'POST /api/stories/s1/views'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: «нет в наличии» скрывает кнопку чата', (tester) async {
    _setSize(tester, 390);
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (request.method == 'POST') return _json({'views': 1});
        return _json({
          'stories': [item('s1', outOfStock: true)],
          'has_more': false,
          'next_offset': 1,
        });
      }),
    );
    final state = AppState(api: api);

    await tester.pumpWidget(_wrap(state));
    await tester.pumpAndSettle();

    expect(find.text('Нет в наличии'), findsOneWidget);
    expect(find.text('Написать продавцу'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: пустая лента', (tester) async {
    _setSize(tester, 320);
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => _json({'stories': [], 'has_more': false, 'next_offset': 0})),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Пока нет активных шопсов'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: ошибка API и повторная загрузка', (tester) async {
    _setSize(tester, 390);
    var fail = true;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (fail) return _json({'error': 'Сервер недоступен'}, 500);
        return _json({
          'stories': [item('s1')],
          'has_more': false,
          'next_offset': 1,
        });
      }),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Не удалось загрузить ленту'), findsOneWidget);
    expect(find.text('Сервер недоступен'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();

    expect(find.text('Шопс s1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('догрузка следующей страницы при листании', (tester) async {
    _setSize(tester, 390);
    final requests = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (request.method == 'POST') return _json({'views': 1});
        final offset = request.url.queryParameters['offset'] ?? '0';
        requests.add('offset=$offset');
        if (offset == '0') {
          return _json({
            'stories': [item('s1'), item('s2')],
            'has_more': true,
            'next_offset': 2,
          });
        }
        return _json({
          'stories': [item('s3')],
          'has_more': false,
          'next_offset': 3,
        });
      }),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(PageView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(requests, containsAllInOrder(['offset=0', 'offset=2']));
    expect(find.text('Шопс s3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
