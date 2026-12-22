import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/pages/company_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void _setSize(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

AppState _state(ApiClient api) {
  final state = AppState(api: api);
  state.companies = const [
    Company(
      id: 'c1',
      name: 'ТехноМир',
      slug: 'tehnomir',
      userId: 'u1',
      city: 'Москва',
      region: 'Москва',
      description: 'Магазин электроники',
    ),
  ];
  return state;
}

Widget _wrap(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: const CompanyProfilePage(slug: 'tehnomir'),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('320px: шопсы магазина и публикации на витрине', (tester) async {
    _setSize(tester, 320);
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/companies/c1/stories')) {
          return _json({
            'stories': [
              {'id': 's1', 'caption': 'Скидка', 'media_type': 'video', 'media_url': '/uploads/s1.mp4', 'cover_image': null},
            ],
          });
        }
        if (path.endsWith('/companies/c1/posts')) {
          return _json({
            'posts': [
              {'id': 'p1', 'title': 'Новинки', 'content': 'Привезли новый товар', 'views': 5, 'media_urls': [], 'created_at': '2026-12-22T10:00:00Z'},
            ],
          });
        }
        return _json({});
      }),
    );

    await tester.pumpWidget(_wrap(_state(api)));
    await tester.pumpAndSettle();

    expect(find.text('Скидка'), findsOneWidget);

    // Лента табов горизонтальная: на 320px «О магазине» нужно доскроллить.
    await tester.dragUntilVisible(
      find.text('О магазине'),
      find.byType(ListView).last,
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('О магазине'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Публикации'), findsOneWidget);
    expect(find.text('Привезли новый товар'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: без шопсов и постов витрина не ломается', (tester) async {
    _setSize(tester, 390);
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/stories') || request.url.path.endsWith('/posts')) {
          return _json(request.url.path.endsWith('/stories') ? {'stories': []} : {'posts': []});
        }
        return _json({});
      }),
    );

    await tester.pumpWidget(_wrap(_state(api)));
    await tester.pumpAndSettle();

    expect(find.text('ТехноМир'), findsWidgets);
    expect(find.text('Публикации'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
