import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/pages/company_workspace_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _jsonStatus(Object body, int status) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _ownerCompany({
  String id = 'c1',
  String name = 'Магазин Альфа',
  String slug = 'alfa',
}) =>
    {
      'id': id,
      'name': name,
      'slug': slug,
      'city': 'Москва',
      'region': 'Москва',
      'category': 'Электроника',
      'phone': '+7 900 000-00-00',
      'email': 'shop@example.ru',
      'address': 'Москва, ул. Тестовая, 1',
      'working_hours': {'Пн–Пт': '09:00–21:00'},
      'is_owner': true,
      'can_manage_listings': true,
      'can_manage_products': true,
      'can_manage_stories': true,
      'can_respond_reviews': true,
      'rating': 4.5,
      'reviews_count': 2,
      'subscriber_count': 10,
    };

Map<String, dynamic> _moderatorCompany({
  String id = 'c2',
  String name = 'Магазин Бета',
  String slug = 'beta',
  bool canManageListings = false,
  bool canRespondReviews = false,
}) =>
    {
      'id': id,
      'name': name,
      'slug': slug,
      'city': 'Казань',
      'is_owner': false,
      'can_manage_listings': canManageListings,
      'can_manage_products': false,
      'can_manage_stories': false,
      'can_respond_reviews': canRespondReviews,
      'rating': 3.8,
      'reviews_count': 1,
      'subscriber_count': 4,
    };

/// API кабинета компании: реальные по форме ответы серверных маршрутов.
ApiClient _workspaceApi({
  required List<Map<String, dynamic>> companies,
  List<Map<String, dynamic>> reviews = const [],
  List<Map<String, dynamic>> members = const [],
  List<Map<String, dynamic>> invites = const [],
  List<Map<String, dynamic>> stories = const [],
  List<Map<String, dynamic>> companyListings = const [],
  Map<String, dynamic>? storyQuota,
  Map<String, dynamic> shop = const {},
  Map<String, dynamic> verification = const {'verification_status': 'approved'},
  Map<String, dynamic> analytics = const {},
  int analyticsStatus = 200,
  void Function(http.Request request)? onRequest,
}) =>
    ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        onRequest?.call(request);
        final path = request.url.path;
        if (path.endsWith('/companies/my')) return _json({'companies': companies});
        if (path.endsWith('/shop')) return _json(shop);
        if (path.endsWith('/verification')) return _json(verification);
        if (path.contains('/reviews/company/')) return _json({'reviews': reviews});
        if (path.endsWith('/members')) return _json({'members': members});
        if (path.endsWith('/invites')) return _json({'invites': invites});
        if (path.contains('/services/analytics/')) {
          if (analyticsStatus != 200) {
            return _jsonStatus(
              {'error': 'Аналитика не подключена. Купите услугу «Аналитика» в разделе платных услуг.'},
              analyticsStatus,
            );
          }
          return _json(analytics);
        }
        if (path.endsWith('/paid-services')) return _json({'orders': []});
        if (path.endsWith('/activity')) return _json({'events': []});
        if (path.endsWith('/stories/quota')) {
          return _json(storyQuota ?? {'free_limit': 3, 'free_used': 0, 'free_remaining': 3, 'price': 100});
        }
        if (request.method == 'DELETE' && path.contains('/stories/')) {
          return _json({'message': 'Шопс удалён'});
        }
        if (path.endsWith('/stories')) return _json({'stories': stories});
        if (path.endsWith('/posts')) return _json({'posts': []});
        if (path.contains('/listings/company/')) return _json({'listings': companyListings});
        if (path.endsWith('/products')) return _json({'listings': [], 'total': 0});
        if (path.endsWith('/categories')) return _json({'categories': []});
        return _jsonStatus({'error': 'not found'}, 404);
      }),
    );

Widget _wrap(Widget child, AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: child,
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

Future<void> _pumpWorkspace(
  WidgetTester tester,
  AppState state, {
  double width = 390,
  String initialSection = 'overview',
}) async {
  _setSize(tester, width);
  await tester.pumpWidget(_wrap(CompanyWorkspacePage(initialSection: initialSection), state));
  await tester.pumpAndSettle();
}

/// Нажимает вкладку раздела, прокручивая горизонтальный список вперёд.
Future<void> _tapTab(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey('cw-tab-$key'));
  final bar = find.byKey(const ValueKey('cw-tabs'));
  for (var i = 0; i < 12; i++) {
    if (target.evaluate().isNotEmpty) {
      final rect = tester.getRect(bar);
      final center = tester.getCenter(target);
      // Центр должен быть внутри видимой области ленты вкладок, с запасом.
      if (center.dx > rect.left + 12 && center.dx < rect.right - 12) break;
    }
    await tester.drag(bar, const Offset(-120, 0));
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('320px: пустое состояние без компании', (tester) async {
    final state = AppState(api: _workspaceApi(companies: []));
    await _pumpWorkspace(tester, state, width: 320);

    expect(find.byKey(const ValueKey('cw-empty')), findsOneWidget);
    expect(find.text('Нет компании'), findsOneWidget);
    expect(find.text('Создать компанию'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: список компаний и переключение между ними', (tester) async {
    final state = AppState(api: _workspaceApi(companies: [_ownerCompany(), _moderatorCompany()]));
    await _pumpWorkspace(tester, state, width: 390);

    expect(find.byKey(const ValueKey('cw-company-c1')), findsOneWidget);
    expect(find.byKey(const ValueKey('cw-company-c2')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('cw-company-title'))).data, 'Магазин Альфа');
    expect(find.text('Владелец'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('cw-company-c2')));
    await tester.pumpAndSettle();

    expect(tester.widget<Text>(find.byKey(const ValueKey('cw-company-title'))).data, 'Магазин Бета');
    expect(find.text('Модератор'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: раздел «Отзывы» показывает реальные отзывы', (tester) async {
    final state = AppState(
      api: _workspaceApi(
        companies: [_ownerCompany()],
        reviews: [
          {'id': 'r1', 'rating': 5, 'reviewer_name': 'Иван', 'comment': 'Отличный магазин', 'response': 'Спасибо!'},
        ],
      ),
    );
    await _pumpWorkspace(tester, state, width: 320, initialSection: 'reviews');

    expect(find.text('Отличный магазин'), findsOneWidget);
    expect(find.text('Иван'), findsOneWidget);
    expect(find.text('Спасибо!'), findsOneWidget);
    expect(find.text('Изменить ответ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: переключение вкладок на «Отзывы»', (tester) async {
    final state = AppState(
      api: _workspaceApi(
        companies: [_ownerCompany()],
        reviews: [
          {'id': 'r1', 'rating': 5, 'reviewer_name': 'Иван', 'comment': 'Отличный магазин'},
        ],
      ),
    );
    await _pumpWorkspace(tester, state, width: 390);

    expect(find.text('Отличный магазин'), findsNothing);
    await _tapTab(tester, 'reviews');
    expect(find.text('Отличный магазин'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('модератор без прав видит только доступные разделы', (tester) async {
    final state = AppState(api: _workspaceApi(companies: [_moderatorCompany()]));
    await _pumpWorkspace(tester, state, width: 390);

    expect(find.byKey(const ValueKey('cw-tab-overview')), findsOneWidget);
    expect(find.byKey(const ValueKey('cw-tab-reviews')), findsNothing);
    expect(find.byKey(const ValueKey('cw-tab-shop')), findsNothing);
    expect(find.byKey(const ValueKey('cw-tab-posts')), findsNothing);
    expect(find.byKey(const ValueKey('cw-tab-members')), findsNothing);
    expect(find.byKey(const ValueKey('cw-tab-promo')), findsNothing);

    // Раздел уведомлений доступен модератору: прокручиваем ленту вкладок.
    await _tapTab(tester, 'notifications');
    expect(find.text('Уведомления компании'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('модератор с правом на отзывы видит раздел отзывов', (tester) async {
    final state = AppState(
      api: _workspaceApi(
        companies: [_moderatorCompany(canRespondReviews: true)],
        reviews: [
          {'id': 'r2', 'rating': 4, 'reviewer_name': 'Анна', 'comment': 'Хороший сервис'},
        ],
      ),
    );
    await _pumpWorkspace(tester, state, width: 390);

    expect(find.byKey(const ValueKey('cw-tab-reviews')), findsOneWidget);
    await _tapTab(tester, 'reviews');
    expect(find.text('Хороший сервис'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('владелец видит участников и приглашения', (tester) async {
    final state = AppState(
      api: _workspaceApi(
        companies: [_ownerCompany()],
        members: [
          {'id': 'm1', 'user_id': 'u1', 'role': 'owner', 'name': 'Ольга', 'email': 'owner@example.ru'},
          {
            'id': 'm2',
            'user_id': 'u2',
            'role': 'moderator',
            'name': 'Пётр',
            'email': 'mod@example.ru',
            'can_manage_products': true,
            'can_respond_reviews': true,
          },
        ],
        invites: [
          {'id': 'i1', 'email': 'new@example.ru', 'role': 'moderator', 'created_at': '2026-12-20T10:00:00'},
        ],
      ),
    );
    await _pumpWorkspace(tester, state, width: 390, initialSection: 'members');

    expect(find.text('Участники компании'), findsOneWidget);
    expect(find.text('owner@example.ru'), findsOneWidget);
    expect(find.text('mod@example.ru'), findsOneWidget);
    expect(find.text('Товары · Отзывы'), findsOneWidget);
    expect(find.text('new@example.ru'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: аналитика без услуги честно просит подключить', (tester) async {
    final state = AppState(
      api: _workspaceApi(companies: [_ownerCompany()], analyticsStatus: 403),
    );
    await _pumpWorkspace(tester, state, width: 320, initialSection: 'analytics');

    expect(find.textContaining('Аналитика не подключена'), findsOneWidget);
    expect(find.text('Подключить'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('веб-разделы помечены «Доступно в веб-версии»', (tester) async {
    final state = AppState(api: _workspaceApi(companies: [_ownerCompany()]));
    await _pumpWorkspace(tester, state, width: 390);

    expect(find.text('Доступно в веб-версии'), findsWidgets);
    expect(find.text('Верификация компании и документы'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: раздел «Данные» показывает контакты, график и вход в редактор', (tester) async {
    final state = AppState(api: _workspaceApi(companies: [_ownerCompany()]));
    await _pumpWorkspace(tester, state, width: 320, initialSection: 'details');

    expect(find.text('Данные компании'), findsWidgets);
    expect(find.text('+7 900 000-00-00'), findsOneWidget);
    expect(find.text('shop@example.ru'), findsOneWidget);
    expect(find.text('09:00–21:00'), findsOneWidget);
    expect(find.text('Редактировать данные'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px: шопсы магазина, квота, публикация и удаление', (tester) async {
    final calls = <String>[];
    final state = AppState(
      api: _workspaceApi(
        companies: [_ownerCompany()],
        stories: [
          {
            'id': 's1',
            'caption': 'Скидка на телефон',
            'views': 12,
            'expires_at': '2026-12-23T10:00:00Z',
            'listing_id': 'l1',
            'media_type': 'video',
            'cover_image': null,
            'is_out_of_stock': false,
          },
        ],
        companyListings: [
          {'id': 'l1', 'title': 'Смартфон', 'price': 19990, 'status': 'active', 'images': []},
        ],
        storyQuota: {'free_limit': 3, 'free_used': 1, 'free_remaining': 2, 'price': 100},
        onRequest: (request) => calls.add('${request.method} ${request.url.path}'),
      ),
    );

    await _pumpWorkspace(tester, state, width: 320, initialSection: 'stories');

    expect(find.text('Бесплатных шопсов в этом месяце: 2 из 3.'), findsOneWidget);
    expect(find.text('Скидка на телефон'), findsOneWidget);
    expect(find.byKey(const ValueKey('cw-story-delete-s1')), findsOneWidget);

    // Форма нового шопса: реальные товары компании и квота.
    await tester.tap(find.byKey(const ValueKey('cw-new-story')));
    await tester.pumpAndSettle();
    expect(find.text('Новый шопс магазина'), findsOneWidget);
    // Квота видна и в разделе, и в форме публикации.
    expect(find.text('Бесплатных шопсов в этом месяце: 2 из 3.'), findsNWidgets(2));
    expect(find.text('Смартфон'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();

    // Удаление шопса идёт на DELETE /stories/:id.
    await tester.ensureVisible(find.byKey(const ValueKey('cw-story-delete-s1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cw-story-delete-s1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
    await tester.pumpAndSettle();

    expect(calls, contains('DELETE /api/stories/s1'));
    expect(find.text('Шопсов пока нет'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px: раздел «Посты» доступен владельцу с can_manage_stories', (tester) async {
    final state = AppState(api: _workspaceApi(companies: [_ownerCompany()]));
    await _pumpWorkspace(tester, state, width: 390);

    await _tapTab(tester, 'posts');
    expect(find.text('Публикации (0)'), findsOneWidget);
    expect(find.text('Пока нет публикаций'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
