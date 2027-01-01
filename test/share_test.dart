import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/share.dart';
import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/pages/listing_detail_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

const _shareChannel = MethodChannel('ru.okiok.mobile/share');

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

ApiClient _detailApi() => ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/settings')) return _json({'site_name': 'OkiOk'});
        if (path.endsWith('/categories')) return _json([]);
        if (path.endsWith('/listings/featured')) return _json([]);
        if (path.endsWith('/companies')) return _json([]);
        if (path.endsWith('/geography')) return _json({'regions': []});
        if (path.endsWith('/listings/test-listing')) {
          return _json({
            'listing': {
              'id': 'l1',
              'title': 'Смартфон Samsung Galaxy S23 256 ГБ',
              'slug': 'test-listing',
              'description': 'Отличное состояние, полный комплект.',
              'price': 54990,
              'currency': 'RUB',
              'city': 'Москва',
              'status': 'active',
              'user_id': 'u1',
              'seller_name': 'Иван Петров',
              'images': ['https://cms.example.test/uploads/1.jpg'],
              'created_at': '2026-12-19T10:00:00Z',
            },
          });
        }
        if (path.endsWith('/listings/test-listing/similar')) return _json([]);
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

Future<void> _pumpPage(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_page(state));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() async {
    messenger.setMockMethodCallHandler(_shareChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('shareText: передаёт текст/заголовок в нативный канал и возвращает результат', () async {
    MethodCall? got;
    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      got = call;
      return true;
    });

    expect(await shareText(text: 'Привет — https://okiok.ru', subject: 'Тема', title: 'Поделиться'), isTrue);
    expect(got?.method, 'shareText');
    final args = Map<String, dynamic>.from(got!.arguments as Map);
    expect(args['text'], 'Привет — https://okiok.ru');
    expect(args['subject'], 'Тема');
    expect(args['title'], 'Поделиться');

    // Пустой текст не отправляем.
    got = null;
    expect(await shareText(text: '   '), isFalse);
    expect(got, isNull);
  });

  test('shareText: false при отказе, PlatformException и отсутствии плагина', () async {
    messenger.setMockMethodCallHandler(_shareChannel, (call) async => false);
    expect(await shareText(text: 'ссылка'), isFalse);

    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      throw PlatformException(code: 'SHARE_FAILED');
    });
    expect(await shareText(text: 'ссылка'), isFalse);

    messenger.setMockMethodCallHandler(_shareChannel, null);
    expect(await shareText(text: 'ссылка'), isFalse);
  });

  testWidgets('Объявление: «Поделиться» открывает системное меню с названием и ссылкой', (tester) async {
    MethodCall? shareCall;
    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      shareCall = call;
      return true;
    });
    String? clipboardText;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });

    final state = await _state();
    await _pumpPage(tester, state);
    await tester.ensureVisible(find.text('Поделиться'));
    await tester.pump();
    await tester.tap(find.text('Поделиться'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(shareCall?.method, 'shareText');
    final args = Map<String, dynamic>.from(shareCall!.arguments as Map);
    expect(args['subject'], 'Смартфон Samsung Galaxy S23 256 ГБ');
    expect(args['text'], contains('Смартфон Samsung Galaxy S23 256 ГБ'));
    expect(args['text'], contains('/product/test-listing'));
    // Системное меню открылось — в буфер обмена не копируем.
    expect(clipboardText, isNull);
  });

  testWidgets('Объявление: если системное меню недоступно — ссылка копируется в буфер', (tester) async {
    messenger.setMockMethodCallHandler(_shareChannel, (call) async => false);
    String? clipboardText;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });

    final state = await _state();
    await _pumpPage(tester, state);
    await tester.ensureVisible(find.text('Поделиться'));
    await tester.pump();
    await tester.tap(find.text('Поделиться'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(clipboardText, '/product/test-listing');
    expect(find.text('Ссылка скопирована'), findsOneWidget);
  });
}
