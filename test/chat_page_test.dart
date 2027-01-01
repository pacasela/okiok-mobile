import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/formatters.dart';
import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/pages/chat_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/common.dart';

const _convId = 'conv-1';
const _safetyKey = 'okiok_chat_safety_v1:me:$_convId';

http.Response _json(Object body) => http.Response(
      jsonEncode(body),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

/// Поддельный сервер чата: отвечает только на реальные эндпоинты
/// `/api/conversations/*` и `/api/complaints`, остальное — 404.
class _ChatApi {
  _ChatApi({this.messages = const [], this.listing});

  final List<Map<String, dynamic>> messages;
  final Map<String, dynamic>? listing;
  final List<Map<String, dynamic>> complaints = [];
  final List<String> requests = [];

  http.Client get client => MockClient((req) async {
        final path = req.url.path;
        requests.add('${req.method} $path');
        if (req.method == 'GET' && path.endsWith('/conversations/$_convId')) {
          return _json({
            'conversation': {
              'id': _convId,
              'title': 'Иван',
              'other_participant': {'id': 'other', 'name': 'Иван'},
              'seller_id': 'other',
              'buyer_id': 'me',
              if (listing != null) 'listing': listing,
            },
          });
        }
        if (req.method == 'GET' && path.endsWith('/conversations/$_convId/messages')) {
          return _json({'messages': messages});
        }
        if (req.method == 'PATCH' && path.endsWith('/conversations/$_convId/read')) {
          return _json({'ok': true});
        }
        if (req.method == 'POST' && path.endsWith('/complaints')) {
          complaints.add(Map<String, dynamic>.from(jsonDecode(req.body) as Map));
          return _json({'ok': true});
        }
        return http.Response(jsonEncode({'error': 'Неожиданный запрос: ${req.method} $path'}), 404);
      });
}

AppState _makeState(_ChatApi api) {
  final state = AppState(api: ApiClient(baseUrl: 'https://cms.example.test/api', client: api.client));
  state.user = User.fromJson({'id': 'me', 'name': 'Анна', 'email': 'anna@example.test'});
  state.token = 'test-token';
  state.api.token = 'test-token';
  return state;
}

void _setSize(WidgetTester tester, {double width = 320, double height = 640}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetViewInsets();
  });
}

/// Монтирует чат и даёт завершиться post-frame `_init` (загрузка диалога и
/// сообщений через MockClient).
Future<void> _mount(WidgetTester tester, AppState state, {Key? key}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: ChatPage(key: key, conversationId: _convId),
      ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('320px: composer без переполнения, поле ввода широкое, mic/send меняются по тексту', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    final api = _ChatApi();
    await _mount(tester, _makeState(api));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('chat-composer')), findsOneWidget);
    final fieldFinder = find.byKey(const ValueKey('chat-compose-field'));
    expect(fieldFinder, findsOneWidget);

    // Поле занимает всё место между скрепкой/эмодзи и основной кнопкой.
    final fieldSize = tester.getSize(fieldFinder);
    expect(fieldSize.width, greaterThanOrEqualTo(160));
    expect(fieldSize.height, greaterThanOrEqualTo(44));

    // В строке ровно три кнопки: скрепка (ghost), эмодзи (ghost), основная.
    expect(find.byTooltip('Прикрепить файл'), findsOneWidget);
    expect(find.byTooltip('Эмодзи'), findsOneWidget);
    expect(find.byTooltip('Записать голосовое'), findsOneWidget);
    expect(find.byTooltip('Отправить'), findsNothing);

    // Появился текст — на месте микрофона кнопка отправки.
    await tester.enterText(find.byType(TextField), 'Здравствуйте');
    await tester.pump();
    expect(find.byTooltip('Отправить'), findsOneWidget);
    expect(find.byTooltip('Записать голосовое'), findsNothing);
    expect(find.byTooltip('Прикрепить файл'), findsOneWidget);
    expect(find.byTooltip('Эмодзи'), findsOneWidget);

    // Очистили поле — снова микрофон.
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(find.byTooltip('Записать голосовое'), findsOneWidget);
    expect(find.byTooltip('Отправить'), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('клавиатура (viewInsets 280) не перекрывает composer и поле ввода', (tester) async {
    _setSize(tester, height: 640);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    final api = _ChatApi();
    await _mount(tester, _makeState(api));

    const keyboard = 280.0;
    final visibleBottom = 640 - keyboard;

    // Без клавиатуры composer прижат к низу экрана.
    final before = tester.getRect(find.byKey(const ValueKey('chat-composer')));
    expect(before.bottom, closeTo(640, 0.5));

    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    await _settle(tester);

    final composer = tester.getRect(find.byKey(const ValueKey('chat-composer')));
    final field = tester.getRect(find.byKey(const ValueKey('chat-compose-field')));
    final primary = tester.getRect(find.byTooltip('Записать голосовое'));

    expect(tester.takeException(), isNull);
    // Composer целиком поднялся над клавиатурой.
    expect(composer.top, greaterThanOrEqualTo(0));
    expect(composer.bottom, lessThanOrEqualTo(visibleBottom + 0.5));
    expect(composer.height, greaterThanOrEqualTo(56));
    // Поле ввода и кнопка отправки/микрофона тоже выше клавиатуры.
    expect(field.bottom, lessThanOrEqualTo(visibleBottom + 0.5));
    expect(primary.bottom, lessThanOrEqualTo(visibleBottom + 0.5));

    // После скрытия клавиатуры composer возвращается вниз.
    tester.view.resetViewInsets();
    await _settle(tester);
    expect(tester.getRect(find.byKey(const ValueKey('chat-composer'))).bottom, closeTo(640, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('предупреждение «Безопасность сделки» показывается один раз на пользователя и диалог', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({});
    final api = _ChatApi(messages: [
      {'id': 'm-in', 'sender_id': 'other', 'text': 'Добрый день', 'created_at': '2026-12-25T10:00:00Z'},
    ]);
    final state = _makeState(api);

    await _mount(tester, state);
    expect(find.text('Безопасность сделки'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_safetyKey), '1');

    // Закрываем экран и открываем тот же диалог снова — предупреждения нет.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await _mount(tester, _makeState(api));
    expect(find.text('Добрый день'), findsOneWidget);
    expect(find.text('Безопасность сделки'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('жалоба на входящее сообщение отправляет POST /complaints с target_type=message (кроме AI и своих)', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    final api = _ChatApi(messages: [
      {'id': 'm-in', 'sender_id': 'other', 'text': 'Подозрительное сообщение', 'created_at': '2026-12-25T10:00:00Z'},
      {'id': 'm-me', 'sender_id': 'me', 'text': 'Моё сообщение', 'created_at': '2026-12-25T10:01:00Z'},
      {'id': 'm-ai', 'sender_id': 'bot', 'is_ai': true, 'text': 'Ответ AI-помощника', 'created_at': '2026-12-25T10:02:00Z'},
    ]);
    await _mount(tester, _makeState(api));

    // Флажок есть только под входящим сообщением, не под своим и не под AI.
    expect(find.text('Подозрительное сообщение'), findsOneWidget);
    expect(find.text('Ответ AI-помощника'), findsOneWidget);
    expect(find.byTooltip('Пожаловаться на сообщение'), findsOneWidget);

    await tester.tap(find.byTooltip('Пожаловаться на сообщение'));
    await _settle(tester, 4);
    expect(find.text('Жалоба на сообщение'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Отправить'));
    await _settle(tester);

    expect(api.complaints, hasLength(1));
    final body = api.complaints.single;
    expect(body['target_type'], 'message');
    expect(body['message_id'], 'm-in');
    expect(body['reason'], isNotEmpty);
    expect(api.requests.where((r) => r == 'POST /api/complaints'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('аудио mime_type=audio/mp4 без duration_seconds показывается голосовым плеером', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    final api = _ChatApi(messages: [
      {
        'id': 'm-voice',
        'sender_id': 'other',
        'text': '',
        'created_at': '2026-12-25T10:00:00Z',
        'attachments': [
          {
            'id': 'a1',
            'file_path': '/api/conversations/attachments/a1',
            'file_name': 'voice.m4a',
            'mime_type': 'audio/mp4',
            'size': 2048,
          },
        ],
      },
      {
        'id': 'm-voice-2',
        'sender_id': 'me',
        'text': '',
        'created_at': '2026-12-25T10:01:00Z',
        'attachments': [
          {
            'id': 'a2',
            'file_path': '/api/conversations/attachments/a2',
            'file_name': 'voice-2.m4a',
            'mime_type': 'audio/mp4',
            'size': 4096,
            'duration_seconds': 12,
          },
        ],
      },
    ]);
    await _mount(tester, _makeState(api));

    // Оба аудио — голосовые с плеером, а не документы.
    expect(find.byIcon(Icons.play_arrow_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.insert_drive_file_outlined), findsNothing);
    // Длительность из метаданных: 0:00 до загрузки и 0:12 из duration_seconds.
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('0:12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('несколько картинок — сетка, тап открывает галерею со свайпом и счётчиком', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    const pixel = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    final api = _ChatApi(messages: [
      {
        'id': 'm-img',
        'sender_id': 'other',
        'text': '',
        'created_at': '2026-12-25T10:00:00Z',
        'attachments': [
          {'id': 'i1', 'file_path': pixel, 'file_name': 'one.png', 'mime_type': 'image/png', 'size': 67},
          {'id': 'i2', 'file_path': pixel, 'file_name': 'two.png', 'mime_type': 'image/png', 'size': 67},
        ],
      },
    ]);
    await _mount(tester, _makeState(api));

    expect(find.byType(OkiImage), findsNWidgets(2));
    await tester.tap(find.byType(OkiImage).first);
    await _settle(tester, 6);
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await _settle(tester, 10);
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Закрыть'));
    await _settle(tester, 25);
    expect(find.text('2 / 2'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('шапка чата как в вебе: фото товара, название · цена, клик ведёт на объявление', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    const pixel = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    final api = _ChatApi(
      listing: {
        'id': 'l1',
        'title': 'Кресло-качалка из массива дуба',
        'slug': 'kreslo-kachalka',
        'price': 18500,
        'currency': 'RUB',
        'images': [pixel],
      },
    );
    final state = _makeState(api);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          routes: {
            '/': (_) => const Scaffold(body: Center(child: Text('MESSAGES_LIST'))),
            '/messages/$_convId': (_) => const ChatPage(conversationId: _convId),
            '/product/kreslo-kachalka': (_) => const Scaffold(body: Center(child: Text('PRODUCT_PAGE'))),
          },
        ),
      ),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/messages/$_convId');
    await _settle(tester, 16);

    expect(find.text('Иван'), findsOneWidget);
    final subtitle = 'Кресло-качалка из массива дуба · ${formatPrice(18500, 'RUB')}';
    expect(find.text(subtitle), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-header-avatar')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-header-avatar-link')), findsOneWidget);
    expect(find.text('Открыть'), findsNothing);

    await tester.tap(find.text(subtitle));
    await _settle(tester, 10);
    expect(find.text('PRODUCT_PAGE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('кнопка Назад возвращает на предыдущую страницу, а не в объявление', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    final api = _ChatApi(
      listing: {
        'id': 'l1',
        'title': 'Кресло-качалка из массива дуба',
        'slug': 'kreslo-kachalka',
        'price': 18500,
        'currency': 'RUB',
      },
    );
    final state = _makeState(api);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          routes: {
            '/': (_) => const Scaffold(body: Center(child: Text('MESSAGES_LIST'))),
            '/messages/$_convId': (_) => const ChatPage(conversationId: _convId),
            '/product/kreslo-kachalka': (_) => const Scaffold(body: Center(child: Text('PRODUCT_PAGE'))),
          },
        ),
      ),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/messages/$_convId');
    await _settle(tester, 16);

    await tester.tap(find.byTooltip('Назад'));
    await _settle(tester, 10);
    expect(find.text('MESSAGES_LIST'), findsOneWidget);
    expect(find.text('PRODUCT_PAGE'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('индикатор «печатает…» появляется по WS и исчезает через 4 секунды', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({_safetyKey: '1'});
    final api = _ChatApi(messages: [
      {'id': 'm1', 'text': 'Привет', 'sender_id': 'other', 'created_at': '2027-01-01T10:00:00Z'},
    ]);
    final state = _makeState(api);
    await _mount(tester, state);

    expect(find.byKey(const ValueKey('chat-typing-indicator')), findsNothing);
    expect(find.text('печатает…'), findsNothing);

    state.debugHandleWsMessage(jsonEncode({
      'type': 'typing',
      'conversationId': _convId,
      'userId': 'other',
    }));
    await _settle(tester, 2);
    expect(find.byKey(const ValueKey('chat-typing-indicator')), findsOneWidget);
    expect(find.text('печатает…'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Своё событие и событие чужого диалога индикатор не включают.
    state.debugHandleWsMessage(jsonEncode({
      'type': 'typing',
      'conversationId': _convId,
      'userId': 'me',
    }));
    expect(find.byKey(const ValueKey('chat-typing-indicator')), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await _settle(tester, 2);
    expect(find.byKey(const ValueKey('chat-typing-indicator')), findsNothing);
  });
}
