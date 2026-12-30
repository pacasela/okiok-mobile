import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/push.dart';
import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/state/ads_state.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/ads.dart';

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const _heroAll = '11111111-1111-4111-8111-111111111111';
const _heroMoscow = '22222222-2222-4222-8222-222222222222';
const _heroExpired = '33333333-3333-4333-8333-333333333333';
const _heroDesktop = '44444444-4444-4444-8444-444444444444';
const _heroLimit = '55555555-5555-4555-8555-555555555555';
const _searchFirst = '66666666-6666-4666-8666-666666666666';
const _searchSecond = '77777777-7777-4777-8777-777777777777';

/// Управляемый сервер модуля рекламы: включение модуля, кампании слотов,
/// попапы, продвигаемые магазины и журнал событий.
class _AdsServer {
  _AdsServer({this.moduleEnabled = true});

  bool moduleEnabled;
  final List<Uri> requests = <Uri>[];
  final List<Map<String, dynamic>> events = <Map<String, dynamic>>[];
  int requestsTo(String suffix) =>
      requests.where((u) => u.path.endsWith(suffix)).length;

  ApiClient client() => ApiClient(
    baseUrl: 'https://cms.example.test/api',
    client: MockClient((request) async {
      final uri = request.url;
      requests.add(uri);
      final path = uri.path;

      if (path.endsWith('/modules/active')) {
        return _json({
          'modules': moduleEnabled
              ? [
                  {
                    'id': 'ads',
                    'name': 'Реклама',
                    'version': '1.0.0',
                    'entry': '/modules/ads/frontend.js',
                  },
                ]
              : [],
        });
      }

      if (path.endsWith('/ads/events') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        events.add(body);
        return _json({'ok': true, 'recorded': true});
      }

      // Выключенный модуль на сервере отдаёт stub-заглушку — клиент обязан
      // её игнорировать и не показывать рекламу.
      if (!moduleEnabled) {
        return _json({
          'status': true,
          'success': true,
          'note': 'stub',
          'endpoint': path.replaceFirst('/api', ''),
        });
      }

      if (path.endsWith('/ads/active')) {
        final slot = uri.queryParameters['slot'] ?? '';
        if (slot == 'hero') {
          return _json({
            'slot': {'id': 'hero', 'name': 'Главная — верх'},
            'campaigns': [
              {
                'id': _heroAll,
                'slot_id': 'hero',
                'name': 'Все устройства',
                'title': 'Скидки недели',
                'description': 'Только до воскресенья',
                'cta_text': 'Смотреть',
                'image_url': 'https://cdn.example.test/hero.jpg',
                'mobile_image_url': 'https://cdn.example.test/hero-mobile.jpg',
                'target_url': '/product/sale',
                'priority': 5,
                'is_active': true,
                'auto_rotate': true,
                'rotation_interval_ms': 3000,
                'devices': ['desktop', 'tablet', 'mobile'],
                'regions': null,
              },
              {
                'id': _heroMoscow,
                'slot_id': 'hero',
                'name': 'Москва',
                'title': 'Только для Москвы',
                'image_url': 'https://cdn.example.test/msk.jpg',
                'target_url': '/search?city=Москва',
                'priority': 3,
                'is_active': true,
                'devices': ['mobile'],
                'regions': ['Москва'],
              },
              {
                'id': _heroExpired,
                'slot_id': 'hero',
                'name': 'Истекла',
                'title': 'Просроченная кампания',
                'image_url': 'https://cdn.example.test/old.jpg',
                'priority': 100,
                'is_active': true,
                'ends_at': '2020-01-01T00:00:00Z',
              },
              {
                'id': _heroDesktop,
                'slot_id': 'hero',
                'name': 'Только десктоп',
                'title': 'Кампания для ПК',
                'image_url': 'https://cdn.example.test/desktop.jpg',
                'priority': 99,
                'is_active': true,
                'devices': ['desktop'],
              },
              {
                'id': _heroLimit,
                'slot_id': 'hero',
                'name': 'Лимит показов',
                'title': 'Лимит исчерпан',
                'image_url': 'https://cdn.example.test/limit.jpg',
                'priority': 98,
                'is_active': true,
                'max_impressions': 10,
                'impression_count': 10,
              },
            ],
          });
        }
        if (slot == 'search_results') {
          return _json({
            'slot': {'id': 'search_results'},
            'campaigns': [
              {
                'id': _searchSecond,
                'slot_id': 'search_results',
                'name': 'Вторая',
                'title': 'Второй баннер поиска',
                'image_url': 'https://cdn.example.test/s2.jpg',
                'priority': 1,
                'is_active': true,
              },
              {
                'id': _searchFirst,
                'slot_id': 'search_results',
                'name': 'Первая',
                'title': 'Первый баннер поиска',
                'description': 'Описание баннера',
                'cta_text': 'Открыть',
                'image_url': 'https://cdn.example.test/s1.jpg',
                'target_url': '/product/search-ad',
                'priority': 10,
                'is_active': true,
              },
            ],
          });
        }
        return _json({
          'slot': {'id': slot},
          'campaigns': [],
        });
      }

      if (path.endsWith('/ads/popups')) {
        return _json({
          'popups': [
            {
              'id': '88888888-8888-4888-8888-888888888888',
              'name': 'Попап',
              'title': 'Акция',
              'body': 'Текст акции',
              'image_url': 'https://cdn.example.test/popup.jpg',
              'cta_text': 'Перейти',
              'target_url': '/pricing',
              'is_active': true,
              'priority': 1,
              'delay_seconds': 0,
              'visible_seconds': 8,
              'logic': 'AND',
              'conditions': <String, dynamic>{},
              'frequency': {'oncePerSession': true},
              'devices': ['mobile', 'desktop'],
            },
          ],
        });
      }

      if (path.endsWith('/ads/shops/promoted')) {
        return _json({
          'promotions': [
            {
              'id': 'p1',
              'company_id': 'c1',
              'owner_user_id': 'u1',
              'badge_text': 'Выбор недели',
              'priority': 10,
              'company': {'id': 'c1', 'name': 'Магазин 1', 'user_id': 'u1'},
            },
          ],
          'shops': const [],
        });
      }

      return http.Response('{"error":"not found"}', 404);
    }),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Ads API: контракт модуля и защита от stub-заглушки', () async {
    final server = _AdsServer(moduleEnabled: true);
    final api = server.client();

    final modules = await api.fetchActiveModules();
    expect(modules.map((m) => m['id']), contains('ads'));

    final active = await api.fetchAdsActive(
      slot: 'hero',
      device: 'mobile',
      region: 'Москва',
    );
    expect(active, isNotNull);
    expect((active!['campaigns'] as List), isNotEmpty);
    final heroReq = server.requests.lastWhere(
      (u) => u.path.endsWith('/ads/active'),
    );
    expect(heroReq.queryParameters['slot'], 'hero');
    expect(heroReq.queryParameters['device'], 'mobile');
    expect(heroReq.queryParameters['region'], 'Москва');

    final popups = await api.fetchAdsPopups(device: 'mobile');
    expect(popups, isNotNull);
    expect(popups!.first['title'], 'Акция');

    final promoted = await api.fetchAdsPromotedShops();
    expect(promoted!.first['company_id'], 'c1');

    await api.sendAdEvent(
      eventId: 'imp-hero-session-11111111-1111-4111-8111-111111111111',
      type: 'impression',
      campaignId: _heroAll,
      slotId: 'hero',
      sessionId: 'session-1',
    );
    expect(server.events.single['campaignId'], _heroAll);
    expect(server.events.single['type'], 'impression');

    // Выключенный модуль: stub-ответы не принимаются за рекламные данные.
    server.moduleEnabled = false;
    expect(await api.fetchActiveModules(), isEmpty);
    expect(await api.fetchAdsActive(slot: 'hero'), isNull);
    expect(await api.fetchAdsPopups(), isNull);
    expect(await api.fetchAdsPromotedShops(), isNull);
  });

  test(
    'AdsController: без активного модуля реклама не грузится и события не шлются',
    () async {
      final server = _AdsServer(moduleEnabled: false);
      final controller = AdsController(server.client());
      final prefs = await SharedPreferences.getInstance();
      controller.attachPrefs(prefs);

      expect(await controller.checkModule(), isFalse);
      expect(await controller.campaignsForSlot('hero'), isEmpty);
      expect(await controller.loadPopups(), isEmpty);
      expect(controller.moduleEnabled, isFalse);

      controller.trackCampaign(
        eventId: 'imp-hero-test-1',
        type: 'impression',
        campaignId: _heroAll,
        slotId: 'hero',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.requestsTo('/ads/active'), 0);
      expect(server.requestsTo('/ads/popups'), 0);
      expect(server.requestsTo('/ads/events'), 0);
    },
  );

  test(
    'AdsController: фильтрация кампаний по устройству, региону, датам и лимиту показов',
    () async {
      final server = _AdsServer(moduleEnabled: true);
      final controller = AdsController(server.client());
      final prefs = await SharedPreferences.getInstance();
      controller.attachPrefs(prefs);

      final generic = await controller.campaignsForSlot('hero');
      expect(controller.moduleEnabled, isTrue);
      // Просроченная, десктопная и исчерпавшая лимит кампании отброшены;
      // порядок — по убыванию приоритета.
      expect(generic.map((c) => c.id), [_heroAll, _heroMoscow]);
      final firstReq = server.requests.lastWhere(
        (u) => u.path.endsWith('/ads/active'),
      );
      expect(firstReq.queryParameters['slot'], 'hero');
      expect(firstReq.queryParameters['device'], 'mobile');
      expect(firstReq.queryParameters.containsKey('region'), isFalse);

      // Другой город: региональная кампания Москвы отфильтрована.
      controller.updateRegion('Казань');
      final kazan = await controller.campaignsForSlot('hero');
      expect(kazan.map((c) => c.id), [_heroAll]);
      final kazanReq = server.requests.lastWhere(
        (u) => u.path.endsWith('/ads/active'),
      );
      expect(kazanReq.queryParameters['region'], 'Казань');

      // Москва: региональная кампания снова доступна.
      controller.updateRegion('Москва');
      final moscow = await controller.campaignsForSlot('hero');
      expect(moscow.map((c) => c.id), [_heroAll, _heroMoscow]);
      final regionReq = server.requests.lastWhere(
        (u) => u.path.endsWith('/ads/active'),
      );
      expect(regionReq.queryParameters['region'], 'Москва');

      // Повторный запрос того же слота берётся из кеша.
      final before = server.requestsTo('/ads/active');
      await controller.campaignsForSlot('hero');
      expect(server.requestsTo('/ads/active'), before);
    },
  );

  test(
    'AdsController: события рекламы несут стабильный sessionId и deviceType',
    () async {
      final server = _AdsServer(moduleEnabled: true);
      final controller = AdsController(server.client());
      final prefs = await SharedPreferences.getInstance();
      controller.attachPrefs(prefs);
      await controller.checkModule();

      controller.trackCampaign(
        eventId: 'imp-hero-${controller.sessionId}-$_heroAll',
        type: 'impression',
        campaignId: _heroAll,
        slotId: 'hero',
      );
      controller.trackPopup(
        eventId:
            'clk-popup-${controller.sessionId}-88888888-8888-4888-8888-888888888888-1',
        type: 'click',
        popupId: '88888888-8888-4888-8888-888888888888',
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(server.events, hasLength(2));
      final session = controller.sessionId;
      expect(session.length, greaterThanOrEqualTo(8));
      expect(server.events[0]['sessionId'], session);
      expect(server.events[0]['deviceType'], 'mobile');
      expect(server.events[0]['campaignId'], _heroAll);
      expect(server.events[0]['slotId'], 'hero');
      expect(
        server.events[1]['popupId'],
        '88888888-8888-4888-8888-888888888888',
      );
      expect(server.events[1]['slotId'], 'global.popup');
      // sessionId сохраняется в SharedPreferences и переживает перезапуск.
      expect(prefs.getString('okiok_ad_session'), session);
      expect(controller.sessionId, session);
    },
  );

  test(
    'AdsController: продвигаемые магазины по company_id и owner_user_id',
    () async {
      final server = _AdsServer(moduleEnabled: true);
      final controller = AdsController(server.client());
      controller.attachPrefs(await SharedPreferences.getInstance());
      await controller.checkModule();
      await controller.refreshPromoted();

      final byCompany = controller.promotionFor(companyId: 'c1');
      expect(byCompany, isNotNull);
      expect(byCompany!.badgeText, 'Выбор недели');
      expect(
        controller.promotionFor(companyId: 'other', ownerUserId: 'u1'),
        isNotNull,
      );
      expect(
        controller.promotionFor(companyId: 'other', ownerUserId: 'u2'),
        isNull,
      );
    },
  );

  test(
    'Попапы: условия (AND/OR, задержка, скролл, часы) и частота показа',
    () async {
      final server = _AdsServer(moduleEnabled: true);
      final controller = AdsController(server.client());
      final prefs = await SharedPreferences.getInstance();
      controller.attachPrefs(prefs);
      await controller.checkModule();

      const popup = AdPopup(
        id: 'p1',
        delaySeconds: 5,
        logic: 'AND',
        conditions: {'delaySeconds': 5, 'scrollPercent': 50},
        frequency: {
          'oncePerSession': true,
          'suppressAfterCloseHours': 2,
          'maxPerWeek': 2,
        },
      );

      controller.mountedAt = DateTime.now().subtract(
        const Duration(seconds: 10),
      );
      controller.setScrollPercent(20);
      expect(controller.popupConditionsMatch(popup, DateTime.now()), isFalse);
      controller.setScrollPercent(60);
      expect(controller.popupConditionsMatch(popup, DateTime.now()), isTrue);

      // OR: достаточно одного условия.
      const orPopup = AdPopup(
        id: 'p2',
        logic: 'OR',
        conditions: {'delaySeconds': 999, 'scrollPercent': 10},
      );
      controller.setScrollPercent(20);
      expect(controller.popupConditionsMatch(orPopup, DateTime.now()), isTrue);

      // Пустые conditions используют базовую задержку popup.delay_seconds.
      final now = DateTime.now();
      controller.mountedAt = now.subtract(const Duration(seconds: 3));
      const delayPopup = AdPopup(id: 'p3', delaySeconds: 5);
      expect(controller.popupConditionsMatch(delayPopup, now), isFalse);
      controller.mountedAt = now.subtract(const Duration(seconds: 6));
      expect(controller.popupConditionsMatch(delayPopup, now), isTrue);

      // Частота: oncePerSession.
      expect(controller.popupFrequencyAllows(popup, now), isTrue);
      controller.markPopupShown(popup, now);
      expect(controller.popupFrequencyAllows(popup, now), isFalse);

      // suppressAfterCloseHours (отдельный попап без oncePerSession).
      const suppressPopup = AdPopup(
        id: 'p1b',
        frequency: {'suppressAfterCloseHours': 2},
      );
      controller.markPopupClosed(suppressPopup, now);
      expect(
        controller.popupFrequencyAllows(
          suppressPopup,
          now.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
      expect(
        controller.popupFrequencyAllows(
          suppressPopup,
          now.add(const Duration(hours: 3)),
        ),
        isTrue,
      );

      // maxPerWeek: 2 показа в одну неделю, в следующую — снова можно.
      const weekly = AdPopup(id: 'p4', frequency: {'maxPerWeek': 2});
      final monday = DateTime(2026, 12, 28, 10);
      expect(controller.popupFrequencyAllows(weekly, monday), isTrue);
      controller.markPopupShown(weekly, monday);
      expect(controller.popupFrequencyAllows(weekly, monday), isTrue);
      controller.markPopupShown(weekly, monday);
      expect(controller.popupFrequencyAllows(weekly, monday), isFalse);
      expect(
        controller.popupFrequencyAllows(
          weekly,
          monday.add(const Duration(days: 8)),
        ),
        isTrue,
      );

      // hours / weekdays (JS-нумерация: воскресенье = 0).
      final sunday = DateTime(2027, 1, 3, 14); // воскресенье, 14:00
      const schedule = AdPopup(
        id: 'p5',
        conditions: {
          'hours': [14],
          'weekdays': [0],
        },
      );
      expect(controller.popupConditionsMatch(schedule, sunday), isTrue);
      expect(
        controller.popupConditionsMatch(
          schedule,
          sunday.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'Hero-слот: без модуля показывается обычный hero, реклама не грузится',
    (tester) async {
      final server = _AdsServer(moduleEnabled: false);
      final state = AppState(api: server.client());
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            theme: buildOkiTheme(ThemeVariant.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: AdHeroSlot(fallback: Text('Обычный hero')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Обычный hero'), findsOneWidget);
      expect(find.text('Реклама'), findsNothing);
      expect(server.requestsTo('/ads/active'), 0);
    },
  );

  testWidgets('Hero-слот: рендер кампании, показ и клик ведут на объявление', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final server = _AdsServer(moduleEnabled: true);
    final state = AppState(api: server.client());
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: AdHeroSlot(fallback: Text('Обычный hero')),
            ),
          ),
          onGenerateRoute: (settings) {
            if (settings.name == '/product/sale') {
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) =>
                    const Scaffold(body: Text('Страница объявления')),
              );
            }
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Обычный hero'), findsNothing);
    expect(find.text('Реклама'), findsOneWidget);
    expect(find.text('Скидки недели'), findsOneWidget);
    expect(find.text('Смотреть'), findsOneWidget);

    // Показ зафиксирован с правильным eventId и слотом hero.
    expect(server.events, isNotEmpty);
    final impression = server.events.firstWhere(
      (e) => e['type'] == 'impression',
    );
    expect(impression['campaignId'], _heroAll);
    expect(impression['slotId'], 'hero');
    expect('${impression['eventId']}', startsWith('imp-hero-'));

    await tester.tap(find.text('Смотреть'));
    await tester.pumpAndSettle();
    expect(find.text('Страница объявления'), findsOneWidget);
    final click = server.events.firstWhere((e) => e['type'] == 'click');
    expect(click['campaignId'], _heroAll);
    expect(click['slotId'], 'hero');
  });

  testWidgets('Баннер поиска: показывается только первая кампания слота', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final server = _AdsServer(moduleEnabled: true);
    final state = AppState(api: server.client());
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: AdBannerBlock(slotId: 'search_results'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Промо'), findsOneWidget);
    expect(find.text('Первый баннер поиска'), findsOneWidget);
    expect(find.text('Второй баннер поиска'), findsNothing);
    final impression = server.events.firstWhere(
      (e) => e['type'] == 'impression',
    );
    expect(impression['campaignId'], _searchFirst);
    expect(impression['slotId'], 'search_results');
    expect(
      '${impression['eventId']}',
      startsWith('imp-banner-search_results-'),
    );
  });

  testWidgets('Попап-слой: показ по условиям, клик ведёт по ссылке и шлёт события', (
    tester,
  ) async {
    final server = _AdsServer(moduleEnabled: true);
    final state = AppState(api: server.client());
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          navigatorKey: okiNavigatorKey,
          builder: (context, child) => Stack(
            fit: StackFit.expand,
            children: [
              if (child != null) child,
              const Positioned.fill(child: AdPopupLayer()),
            ],
          ),
          home: const Scaffold(body: Text('Главная')),
          onGenerateRoute: (settings) {
            if (settings.name == '/pricing') {
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Scaffold(body: Text('Страница тарифов')),
              );
            }
            return null;
          },
        ),
      ),
    );
    // Модуль активен: список попапов загружается, первый тик показывает попап.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Акция'), findsOneWidget);
    expect(find.text('Текст акции'), findsOneWidget);
    expect(find.text('Реклама'), findsOneWidget);

    final impression = server.events.firstWhere(
      (e) => e['type'] == 'impression',
    );
    expect(impression['popupId'], '88888888-8888-4888-8888-888888888888');
    expect(impression['slotId'], 'global.popup');
    expect('${impression['eventId']}', startsWith('imp-popup-'));

    await tester.tap(find.text('Перейти'));
    await tester.pumpAndSettle();
    expect(find.text('Страница тарифов'), findsOneWidget);
    final click = server.events.firstWhere((e) => e['type'] == 'click');
    expect(click['popupId'], '88888888-8888-4888-8888-888888888888');
  });

  testWidgets('Попап-слой: ручное закрытие шлёт событие close', (tester) async {
    final server = _AdsServer(moduleEnabled: true);
    final state = AppState(api: server.client());
    state.ads.attachPrefs(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          builder: (context, child) => Stack(
            fit: StackFit.expand,
            children: [
              if (child != null) child,
              const Positioned.fill(child: AdPopupLayer()),
            ],
          ),
          home: const Scaffold(body: Text('Главная')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Акция'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Акция'), findsNothing);
    expect(server.events.where((e) => e['type'] == 'close'), hasLength(1));
    // Ручное закрытие запоминается для suppressAfterCloseHours.
    final prefs = await SharedPreferences.getInstance();
    final store =
        jsonDecode(prefs.getString('okiok_ad_popup_freq') ?? '{}')
            as Map<String, dynamic>;
    final rec =
        store['88888888-8888-4888-8888-888888888888'] as Map<String, dynamic>;
    expect(rec['lastClosedAt'], isA<int>());
  });
}
