import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/shop_comments_sheet.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _root() => {
      'id': 'r1',
      'user_id': 'u2',
      'user_name': 'Иван',
      'message': 'Есть доставка?',
      'parent_id': null,
      'created_at': '2026-12-22T10:00:00Z',
    };

Map<String, dynamic> _companyChild() => {
      'id': 'r2',
      'user_id': 'u1',
      'user_name': 'Анна',
      'company_id': 'c1',
      'company_name': 'ТехноМир',
      'company_logo': '/uploads/logo.jpg',
      'message': 'Да, есть доставка.',
      'parent_id': 'r1',
      'reply_to_name': 'Иван',
      'created_at': '2026-12-22T10:05:00Z',
    };

Map<String, dynamic> _userChild() => {
      'id': 'r3',
      'user_id': 'u3',
      'user_name': 'Пётр',
      'message': 'А в Казань?',
      'parent_id': 'r1',
      'reply_to_name': 'Иван',
      'created_at': '2026-12-22T10:06:00Z',
    };

ApiClient _api(Future<http.Response> Function(http.Request) handler) =>
    ApiClient(baseUrl: 'https://cms.example.test/api', client: MockClient(handler));

AppState _state(ApiClient api, {bool loggedIn = true}) {
  final state = AppState(api: api);
  if (loggedIn) {
    state.token = 'test-token';
    state.user = const User(id: 'u1', name: 'Анна', email: 'anna@example.ru');
  }
  return state;
}

Widget _wrap(Widget child, AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: Scaffold(backgroundColor: Colors.black, body: child),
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

ShopCommentsSheet _sheet({bool canCommentAsCompany = false, ValueChanged<int>? onCount, int count = 3}) =>
    ShopCommentsSheet(
      storyId: 's1',
      isCompanyStory: true,
      ownerName: 'ТехноМир',
      ownerAvatar: '/uploads/logo.jpg',
      canCommentAsCompany: canCommentAsCompany,
      initialCount: count,
      onCountChange: onCount,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('320px: ветки комментариев, бейдж магазина и «в ответ»', (tester) async {
    _setSize(tester, 320);
    final state = _state(_api((request) async => _json({'replies': [_root(), _companyChild(), _userChild()]})));

    await tester.pumpWidget(_wrap(_sheet(), state));
    await tester.pumpAndSettle();

    expect(find.text('Иван'), findsOneWidget);
    expect(find.text('ТехноМир'), findsOneWidget);
    expect(find.text('Магазин'), findsOneWidget);
    expect(find.text('Да, есть доставка.'), findsOneWidget);
    expect(find.text('А в Казань?'), findsOneWidget);
    expect(find.text('в ответ Иван'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: пустое состояние', (tester) async {
    _setSize(tester, 390);
    final state = _state(_api((request) async => _json({'replies': []})));

    await tester.pumpWidget(_wrap(_sheet(count: 0), state));
    await tester.pumpAndSettle();

    expect(find.text('Пока нет комментариев'), findsOneWidget);
    expect(find.text('Спросите продавца о товаре — он ответит здесь'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: ошибка API с кнопкой «Повторить»', (tester) async {
    _setSize(tester, 320);
    var fail = true;
    final state = _state(_api((request) async {
      if (fail) return _json({'error': 'Сервер недоступен'}, 500);
      return _json({'replies': [_root()]});
    }));

    await tester.pumpWidget(_wrap(_sheet(), state));
    await tester.pumpAndSettle();

    expect(find.text('Сервер недоступен'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();

    expect(find.text('Есть доставка?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: отправка ответа передаёт parent_id и as_company', (tester) async {
    _setSize(tester, 390);
    final bodies = <Map<String, dynamic>>[];
    var count = 3;
    final state = _state(_api((request) async {
      if (request.method == 'POST') {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return _json({
          'reply': {
            'id': 'r4',
            'user_id': 'u1',
            'user_name': 'Анна',
            'message': 'Да, отправим',
            'parent_id': 'r1',
            'company_id': 'c1',
            'company_name': 'ТехноМир',
            'created_at': '2026-12-22T10:10:00Z',
          },
        }, 201);
      }
      return _json({'replies': [_root()]});
    }));

    await tester.pumpWidget(_wrap(_sheet(canCommentAsCompany: true, onCount: (v) => count = v), state));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('comment-reply-r1')));
    await tester.pumpAndSettle();
    expect(find.text('Ответ пользователю Иван'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('comment-as-company')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Да, отправим');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();

    expect(bodies, hasLength(1));
    expect(bodies.single['message'], 'Да, отправим');
    expect(bodies.single['parent_id'], 'r1');
    expect(bodies.single['as_company'], isTrue);
    expect(count, 4);
    expect(find.text('Да, отправим'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: удаление своего комментария учитывает каскад', (tester) async {
    _setSize(tester, 320);
    var count = 2;
    final ownRoot = {
      'id': 'r1',
      'user_id': 'u1',
      'user_name': 'Анна',
      'message': 'Мой комментарий',
      'parent_id': null,
      'created_at': '2026-12-22T10:00:00Z',
    };
    final child = {
      'id': 'r2',
      'user_id': 'u2',
      'user_name': 'Иван',
      'message': 'Ответ',
      'parent_id': 'r1',
      'created_at': '2026-12-22T10:01:00Z',
    };
    var deletedPath = '';
    final state = _state(_api((request) async {
      if (request.method == 'DELETE') {
        deletedPath = request.url.path;
        return _json({'ok': true, 'deleted': 2});
      }
      return _json({'replies': [ownRoot, child]});
    }));

    await tester.pumpWidget(_wrap(_sheet(count: 2, onCount: (v) => count = v), state));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('comment-delete-r1')));
    await tester.pumpAndSettle();
    expect(find.text('Ответы на него (1) тоже будут удалены.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
    await tester.pumpAndSettle();

    expect(deletedPath, '/api/stories/company/s1/replies/r1');
    expect(find.text('Мой комментарий'), findsNothing);
    expect(find.text('Ответ'), findsNothing);
    expect(count, 0);
    expect(tester.takeException(), isNull);
  });
}
