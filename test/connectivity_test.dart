import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/offline_banner.dart';

http.Response _json(Object body, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ApiClient: сетевая ошибка включает offline, ответ сервера — выключает', () async {
    var fail = true;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (fail) throw const SocketException('no network');
        return _json({'ok': true});
      }),
    );

    expect(api.offline.value, isFalse);
    await expectLater(api.send('GET', '/settings'), throwsA(isA<ApiException>()));
    expect(api.offline.value, isTrue);

    fail = false;
    await api.send('GET', '/settings');
    expect(api.offline.value, isFalse);
  });

  test('ApiClient: HTTP 500 — сервер доступен, offline не включается', () async {
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => _json({'error': 'boom'}, status: 500)),
    );

    await expectLater(api.send('GET', '/settings'), throwsA(isA<ApiException>()));
    expect(api.offline.value, isFalse);
  });

  test('ApiClient.ping: проверяет связь мимо кэша и сбрасывает offline', () async {
    var fail = true;
    var settingsRequests = 0;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/settings')) settingsRequests++;
        if (fail) throw const SocketException('no network');
        return _json({'site_name': 'OkiOk'});
      }),
    );

    await expectLater(api.send('GET', '/listings'), throwsA(isA<ApiException>()));
    expect(api.offline.value, isTrue);

    expect(await api.ping(), isFalse);
    expect(api.offline.value, isTrue);
    expect(settingsRequests, 1);

    fail = false;
    expect(await api.ping(), isTrue);
    expect(api.offline.value, isFalse);
    expect(settingsRequests, 2);
  });

  test('AppState: баннер сети, retryConnection и обновление уведомлений после возврата связи', () async {
    var fail = true;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (fail) throw const SocketException('no network');
        if (request.url.path.endsWith('/notifications')) {
          return _json({
            'notifications': [
              {'id': 'n1', 'title': 'Новое', 'read': false},
            ],
            'unread': 1,
          });
        }
        return _json({'site_name': 'OkiOk'});
      }),
    );
    final state = AppState(api: api)
      ..token = 't';
    api.token = 't';

    expect(state.networkOffline, isFalse);
    await expectLater(api.send('GET', '/listings'), throwsA(isA<ApiException>()));
    expect(state.networkOffline, isTrue);

    // Сеть ещё недоступна — баннер остаётся, признак «пробуем» снимается.
    await state.retryConnection();
    expect(state.networkOffline, isTrue);
    expect(state.retryingConnection, isFalse);

    // Сеть вернулась — offline сбрасывается, уведомления подтягиваются.
    fail = false;
    await state.retryConnection();
    expect(state.networkOffline, isFalse);
    expect(state.retryingConnection, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(state.notifications.map((n) => n.id).toList(), ['n1']);
    expect(state.unreadNotificationsCount, 1);
    state.dispose();
  });

  testWidgets('OfflineBanner: показ, «Повторить», автоопроба и скрытие (320px)', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var fail = true;
    var pings = 0;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/settings')) pings++;
        if (fail) throw const SocketException('no network');
        return _json({'ok': true});
      }),
    );
    final state = AppState(api: api);

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: const Scaffold(
            body: Column(
              children: [
                OfflineBanner(),
                Expanded(child: Center(child: Text('Контент'))),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Нет подключения к интернету'), findsNothing);

    api.offline.value = true;
    await tester.pump();
    expect(find.text('Нет подключения к интернету'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Автоопроба через 5 секунд: сеть ещё лежит — баннер остаётся.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(pings, 1);
    expect(find.text('Нет подключения к интернету'), findsOneWidget);

    // Сеть вернулась — «Повторить» скрывает баннер и останавливает таймер.
    fail = false;
    await tester.tap(find.text('Повторить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Нет подключения к интернету'), findsNothing);
    expect(state.networkOffline, isFalse);
    expect(pings, 2);

    // После восстановления связи таймер больше не шлёт запросы.
    await tester.pump(const Duration(seconds: 12));
    expect(pings, 2);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
