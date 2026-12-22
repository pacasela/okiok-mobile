import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/company_posts_panel.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrap(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: const Scaffold(
          body: SingleChildScrollView(child: CompanyPostsPanel(companyId: 'c1')),
        ),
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

  testWidgets('320px: пустое состояние публикаций', (tester) async {
    _setSize(tester, 320);
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => _json({'posts': []})),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Пока нет публикаций'), findsOneWidget);
    expect(find.text('Публикации (0)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: ошибка API и повтор', (tester) async {
    _setSize(tester, 390);
    var fail = true;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (fail) return _json({'error': 'Нет сети'}, 500);
        return _json({
          'posts': [
            {'id': 'p1', 'title': 'Новинки', 'content': 'Привезли товар', 'views': 12, 'is_pinned': false},
          ],
        });
      }),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Не удалось загрузить посты'), findsOneWidget);
    expect(find.text('Нет сети'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();

    expect(find.text('Новинки'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: создание поста отправляет реальные поля', (tester) async {
    _setSize(tester, 320);
    late Map<String, dynamic> body;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (request.method == 'POST') {
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return _json({
            'post': {'id': 'p1', 'title': 'Мой пост', 'content': 'Текст поста', 'views': 0, 'is_pinned': false},
          }, 201);
        }
        return _json({'posts': []});
      }),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('post-title')), 'Мой пост');
    await tester.enterText(find.byKey(const ValueKey('post-content')), 'Текст поста');
    await tester.tap(find.byKey(const ValueKey('post-save')));
    await tester.pumpAndSettle();

    expect(body['title'], 'Мой пост');
    expect(body['content'], 'Текст поста');
    expect(body['media_urls'], isEmpty);
    expect(find.text('Публикации (1)'), findsOneWidget);
    expect(find.text('Текст поста'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: закрепление и удаление поста', (tester) async {
    _setSize(tester, 390);
    final calls = <String>[];
    var post = {'id': 'p1', 'title': 'Новинки', 'content': 'Привезли товар', 'views': 12, 'is_pinned': false};
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.method == 'DELETE') return _json({'message': 'Пост удалён'});
        if (request.url.path.endsWith('/pin')) {
          post = {...post, 'is_pinned': true};
          return _json({'post': post});
        }
        return _json({
          'posts': [post],
        });
      }),
    );

    await tester.pumpWidget(_wrap(AppState(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Новинки'), findsOneWidget);
    await tester.tap(find.text('Закрепить'));
    await tester.pumpAndSettle();
    expect(find.text('Открепить'), findsOneWidget);

    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
    await tester.pumpAndSettle();

    expect(calls, contains('PATCH /api/companies/c1/posts/p1/pin'));
    expect(calls, contains('DELETE /api/companies/c1/posts/p1'));
    expect(find.text('Пока нет публикаций'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
