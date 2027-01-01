import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/pages/notifications_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

http.Response _json(Object body, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _row(int i, {bool? read}) => {
      'id': 'n$i',
      'title': 'Уведомление $i',
      'message': 'Текст $i',
      'read': read ?? (i >= 60),
      'type': 'system',
      'created_at': '2027-01-01T10:00:00Z',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ApiClient: разбирает {notifications, unread} и передаёт limit/offset', () async {
    Uri? seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request.url;
        return _json({
          'notifications': [
            {'id': 'n1', 'title': 'Первое', 'message': 'Текст', 'read': false},
            {'id': 'n2', 'title': 'Второе', 'read': true},
          ],
          'unread': 5,
        });
      }),
    );

    final page = await api.fetchNotificationsPage(limit: 2, offset: 4);
    expect(page.items.map((e) => e['id']).toList(), ['n1', 'n2']);
    expect(page.unread, 5);
    expect(seen?.path.endsWith('/notifications'), isTrue);
    expect(seen?.queryParameters['limit'], '2');
    expect(seen?.queryParameters['offset'], '4');

    final list = await api.fetchNotifications(limit: 2, offset: 4);
    expect(list.length, 2);
  });

  test('AppState: ленивая догрузка уведомлений, общий unread и обновление', () async {
    const total = 88;
    var serverUnread = 60;
    final readIds = <String>{for (var i = 60; i < total; i++) 'n$i'};
    final getRequests = <Uri>[];

    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST' && path.endsWith('/notifications/read-all')) {
          readIds.addAll([for (var i = 0; i < total; i++) 'n$i']);
          serverUnread = 0;
          return _json({'message': 'ok'});
        }
        final readMatch = RegExp(r'/notifications/([^/]+)/read$').firstMatch(path);
        if (request.method == 'POST' && readMatch != null) {
          if (readIds.add(readMatch.group(1)!) && serverUnread > 0) serverUnread--;
          return _json({'message': 'ok'});
        }
        if (request.method == 'GET' && path.endsWith('/notifications')) {
          getRequests.add(request.url);
          final limit = int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 50;
          final offset = int.tryParse(request.url.queryParameters['offset'] ?? '') ?? 0;
          final end = (offset + limit).clamp(0, total);
          return _json({
            'notifications': [
              for (var i = offset; i < end; i++) _row(i),
            ],
            'unread': serverUnread,
          });
        }
        return _json({'error': 'not found'}, status: 404);
      }),
    );
    final state = AppState(api: api)
      ..token = 't';
    api.token = 't';

    await state.ensureNotifications();
    expect(state.notificationsLoaded, isTrue);
    expect(state.notifications.length, 50);
    expect(state.notificationsHasMore, isTrue);
    // Сервер знает общее число непрочитанных, включая ещё не загруженные.
    expect(state.unreadNotificationsCount, 60);

    await state.loadMoreNotifications();
    expect(state.notifications.length, 80);
    expect(state.notificationsHasMore, isTrue);

    await state.loadMoreNotifications();
    expect(state.notifications.length, 88);
    expect(state.notificationsHasMore, isFalse);
    expect(state.notifications.map((n) => n.id).toSet().length, 88);
    expect(
      getRequests.map((u) => '${u.queryParameters['offset']}:${u.queryParameters['limit']}').toList(),
      ['0:50', '50:30', '80:30'],
    );

    // Догрузка больше не нужна — запрос не уходит.
    await state.loadMoreNotifications();
    expect(getRequests.length, 3);

    state.markNotificationRead('n0');
    expect(state.unreadNotificationsCount, 59);
    state.markNotificationRead('n70'); // уже прочитано — счётчик не меняем
    expect(state.unreadNotificationsCount, 59);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    await state.refreshNotifications();
    expect(state.notifications.length, 50);
    expect(state.notificationsHasMore, isTrue);
    expect(state.unreadNotificationsCount, 59);

    state.markAllNotificationsRead();
    expect(state.unreadNotificationsCount, 0);
    expect(state.notifications.every((n) => n.isRead), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(serverUnread, 0);
  });

  testWidgets('NotificationsPage: кнопка «Показать ещё» догружает страницу, pull-to-refresh обновляет', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final requests = <Uri>[];
    var refreshed = false;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        requests.add(request.url);
        if (request.url.queryParameters['offset'] == '0') {
          if (refreshed) {
            return _json({
              'notifications': [_row(100, read: false)],
              'unread': 4,
            });
          }
          return _json({'notifications': [], 'unread': 0});
        }
        return _json({
          'notifications': [_row(3, read: false), _row(4, read: true)],
          'unread': 3,
        });
      }),
    );
    final state = AppState(api: api)
      ..token = 't'
      ..notificationsLoaded = true
      ..notificationsHasMore = true;
    api.token = 't';
    state.notifications = [
      AppNotification.fromJson(_row(0, read: false)),
      AppNotification.fromJson(_row(1, read: true)),
      AppNotification.fromJson(_row(2, read: false)),
    ];

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: const NotificationsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Уведомление 0'), findsOneWidget);
    expect(find.text('Уведомление 2'), findsOneWidget);
    expect(find.text('Показать ещё'), findsOneWidget);

    await tester.tap(find.text('Показать ещё'));
    await tester.pumpAndSettle();
    expect(state.notifications.length, 5);
    expect(find.text('Уведомление 4'), findsOneWidget);
    expect(find.text('Показать ещё'), findsNothing);
    expect(requests.any((u) => u.queryParameters['offset'] == '3' && u.queryParameters['limit'] == '30'), isTrue);

    // Pull-to-refresh реально запрашивает первую страницу с сервера.
    refreshed = true;
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(state.notifications.length, 1);
    expect(state.notifications.first.id, 'n100');
    expect(state.unreadNotificationsCount, 4);
    expect(find.text('Уведомление 100'), findsOneWidget);
    expect(find.text('4 непрочитанных'), findsOneWidget);
  });
}
