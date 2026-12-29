import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/app.dart';
import 'package:okiok_mobile/core/push.dart';
import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/state/app_state.dart';

http.Response _json(Object body, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _listingRow(String id, String title, {double price = 100, String? companyId}) => {
      'id': id,
      'title': title,
      'slug': id,
      'description': 'Описание',
      'price': price,
      if (companyId != null) 'company_id': companyId,
      'created_at': '2026-12-20T10:00:00',
    };

/// Тестовый API с раздельными данными для пользователей A и B.
ApiClient _api({
  Completer<void>? delayA,
  Completer<void>? delayB,
  bool failAddFavorite = false,
}) {
  return ApiClient(
    baseUrl: 'https://cms.example.test/api',
    client: MockClient((request) async {
      final path = request.url.path;
      final auth = request.headers['Authorization'] ?? '';
      final isA = auth == 'Bearer token-A';
      final isB = auth == 'Bearer token-B';
      if (path.endsWith('/auth/login')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final email = '${body['email']}';
        if (email.startsWith('a@')) {
          return _json({'token': 'token-A', 'user': {'id': 'u-A', 'name': 'A', 'email': email}});
        }
        return _json({'token': 'token-B', 'user': {'id': 'u-B', 'name': 'B', 'email': email}});
      }
      if (path.endsWith('/auth/logout')) return _json({'ok': true});
      if (path.endsWith('/auth/me')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        return _json({
          'user': {
            'id': isA ? 'u-A' : (isB ? 'u-B' : 'guest'),
            'name': isA ? 'A' : 'B',
            'email': isA ? 'a@test.example' : 'b@test.example',
            'balance': isA ? 111 : (isB ? 222 : 0),
          },
        });
      }
      if (path.endsWith('/payments/transactions')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        return _json({'transactions': []});
      }
      if (path.endsWith('/settings')) return _json({});
      if (path.endsWith('/categories')) return _json([]);
      if (path.endsWith('/listings/featured')) return _json([]);
      if (path.endsWith('/listings') && !path.contains('/user/')) return _json([]);
      if (path.endsWith('/companies')) return _json([]);
      if (path.endsWith('/geography')) return _json({'regions': []});

      if (path.contains('/listings/user/')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        return _json([]);
      }
      if (path.endsWith('/favorites')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        if (isA) {
          return _json({
            'favorites': [
              {..._listingRow('favA', 'Серверное избранное A'), 'favorite_id': 'f-1'},
            ],
            'has_more': false,
          });
        }
        if (isB) {
          return _json({
            'favorites': [
              {..._listingRow('favB', 'Избранное B'), 'favorite_id': 'f-2'},
            ],
            'has_more': false,
          });
        }
        return _json({'favorites': [], 'has_more': false});
      }
      if (path.endsWith('/conversations')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        return _json({
          'conversations': [
            if (isA) {'id': 'convA', 'other_participant': {'id': 'x', 'name': 'A-собеседник'}},
            if (isB) {'id': 'convB', 'other_participant': {'id': 'y', 'name': 'B-собеседник'}},
          ],
        });
      }
      if (path.endsWith('/notifications')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        return _json({
          'notifications': [
            if (isA) {'id': 'nA', 'title': 'Уведомление A', 'message': 'A'},
            if (isB) {'id': 'nB', 'title': 'Уведомление B', 'message': 'B'},
          ],
        });
      }
      if (path.endsWith('/wallet')) {
        if (isA && delayA != null) await delayA.future;
        if (isB && delayB != null) await delayB.future;
        return _json({'balance': isA ? 111 : (isB ? 222 : 0), 'transactions': []});
      }
      if (path.contains('/favorites/') && request.method == 'POST') {
        if (failAddFavorite) return _json({'error': 'Сбой'}, status: 500);
        return _json({'message': 'Добавлено в избранное'}, status: 201);
      }
      if (path.contains('/favorites/') && request.method == 'DELETE') {
        return _json({'message': 'Удалено из избранного'});
      }
      if (path.endsWith('/auth/verify-email')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if ('${body['token']}' == 'good') {
          return _json({'message': 'Email подтверждён', 'email': 'user@test.example'});
        }
        return _json({'error': 'Ссылка недействительна или истекла'}, status: 400);
      }
      return _json({'error': 'not found'}, status: 404);
    }),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('FL-01/FL-02: избранное изолировано между аккаунтами и грузится с сервера', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: _api());
    await state.init();

    // Гость добавил объявление — оно сохраняется под гостевым ключом.
    await state.toggleFavorite('guest-1');
    expect(state.favorites, {'guest-1'});

    // Пользователь A получает серверное избранное (его нет в общей ленте),
    // гостевые отметки к нему не примешиваются.
    await state.signIn('a@test.example', 'password123');
    expect(state.user?.id, 'u-A');
    expect(state.favorites, {'favA'});
    expect(state.favoriteListings.map((l) => l.title).toList(), ['Серверное избранное A']);

    // Удаление на сервере.
    await state.toggleFavorite('favA');
    expect(state.favorites, isEmpty);
    expect(state.favoriteListings, isEmpty);

    // Выход возвращает гостевые отметки, но не избранное пользователя A.
    await state.signOut();
    expect(state.user, isNull);
    expect(state.favorites, {'guest-1'});

    // Пользователь B не видит ни избранного A, ни гостевых отметок.
    await state.signIn('b@test.example', 'password123');
    expect(state.user?.id, 'u-B');
    expect(state.favorites, {'favB'});
    expect(state.favoriteListings.map((l) => l.title).toList(), ['Избранное B']);
  });

  test('FL-03: неудачное добавление в избранное откатывается', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: _api(failAddFavorite: true));
    await state.init();
    await state.signIn('b@test.example', 'password123');
    expect(state.favorites, {'favB'});

    await state.toggleFavorite('new-fav');
    expect(state.favorites, {'favB'});
    expect(state.favorites.contains('new-fav'), isFalse);
    expect(state.favoriteListings.map((l) => l.id).toList(), ['favB']);
  });

  test('FL-10: ответы старой сессии после выхода не попадают в новую', () async {
    SharedPreferences.setMockInitialValues({});
    final gateA = Completer<void>();
    final state = AppState(api: _api(delayA: gateA));
    await state.init();

    final signInA = state.signIn('a@test.example', 'password123');
    // Даём A дойти до первого запроса данных кабинета.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(state.user?.id, 'u-A');

    await state.signOut();
    await state.signIn('b@test.example', 'password123');
    expect(state.user?.id, 'u-B');

    gateA.complete();
    await signInA;

    expect(state.user?.id, 'u-B');
    expect(state.favorites, {'favB'});
    expect(state.conversations.map((c) => c.id).toList(), ['convB']);
    expect(state.notifications.map((n) => n.id).toList(), ['nB']);
    expect(state.walletBalance, 222);
  });

  test('API-01: fetchFavorites проходит все страницы пагинации', () async {
    final offsets = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final offset = request.url.queryParameters['offset'] ?? '';
        offsets.add(offset);
        if (offset == '0') {
          return _json({
            'favorites': [
              {..._listingRow('f1', 'Первое'), 'favorite_id': '1'},
              {..._listingRow('f2', 'Второе'), 'favorite_id': '2'},
            ],
            'has_more': true,
          });
        }
        return _json({
          'favorites': [
            {..._listingRow('f3', 'Третье'), 'favorite_id': '3'},
          ],
          'has_more': false,
        });
      }),
    );
    final rows = await api.fetchFavorites();
    expect(rows.map((r) => r['id']).toList(), ['f1', 'f2', 'f3']);
    expect(offsets, ['0', '2']);
  });

  test('FL-06: веб-параметры поиска переводятся в аргументы мобильного поиска', () {
    final args = searchArgsFromQuery({
      'q': 'iphone',
      'price_min': '10000',
      'price_max': '30000',
      'company_only': '1',
      'city': 'Москва',
      'sort': 'cheap',
      'featured': 'true',
      'condition': 'used',
      'verified': '1',
    });
    expect(args['query'], 'iphone');
    expect(args['minPrice'], '10000');
    expect(args['maxPrice'], '30000');
    expect(args['companyOnly'], true);
    expect(args['city'], 'Москва');
    expect(args['sort'], 'cheap');
    expect(args['featured'], true);
    expect(args['condition'], 'used');
    expect(args['verifiedOnly'], true);

    // Старые мобильные имена продолжают работать.
    final legacy = searchArgsFromQuery({
      'minPrice': '500',
      'maxPrice': '900',
      'company': '1',
    });
    expect(legacy['minPrice'], '500');
    expect(legacy['maxPrice'], '900');
    expect(legacy['companyOnly'], true);

    // company=<id> — это фильтр по конкретной компании, а не «только компании».
    final byCompany = searchArgsFromQuery({'company': 'c-123'});
    expect(byCompany['companyId'], 'c-123');
    expect(byCompany.containsKey('companyOnly'), isFalse);
  });

  test('FL-04/FL-05/FL-08: deep links писем, оплаты и приглашений', () {
    expect(resolvePushLink('https://okiok.ru/#/reset-password?token=abc', ''), '/reset-password?token=abc');
    expect(resolvePushLink('https://okiok.ru/verify-email?token=xyz', ''), '/verify-email?token=xyz');
    expect(resolvePushLink('https://okiok.ru/payment-success', ''), '/payment-success');
    expect(resolvePushLink('https://okiok.ru/company/c1/join/code-1', ''), '/company/join/code-1');
  });

  testWidgets('Маршруты /reset-password, /verify-email, /payment error, /company join', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: _api());
    await state.init();
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(value: state, child: const OkiApp()));
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump(const Duration(milliseconds: 500));

    final nav = okiNavigatorKey.currentState!;

    // FL-04: форма нового пароля, а не «Забыли пароль?».
    nav.pushNamed('/reset-password?token=reset-token');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Новый пароль'), findsOneWidget);
    expect(find.text('Повторите пароль *'), findsOneWidget);
    expect(find.text('Сохранить'), findsOneWidget);
    nav.pop();
    await tester.pump(const Duration(milliseconds: 400));

    // FL-05: страница подтверждения email без токена показывает ручной ввод кода.
    nav.pushNamed('/verify-email');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Не удалось подтвердить email'), findsOneWidget);
    expect(find.text('Ввести код из письма'), findsOneWidget);

    // Токен из письма подтверждает email через API.
    nav.pushNamed('/verify-email?token=good');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Email подтверждён!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    // FL-09: экран ошибки оплаты.
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(value: state, child: const OkiApp()));
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump(const Duration(milliseconds: 500));
    okiNavigatorKey.currentState!.pushNamed('/payment-error');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ошибка оплаты'), findsOneWidget);
    expect(find.text('Попробовать снова'), findsOneWidget);

    // FL-08: веб-ссылка приглашения /company/:id/join/:code.
    okiNavigatorKey.currentState!.pushNamed('/company/company-1/join/invite-code');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Приглашение в компанию'), findsOneWidget);
    expect(find.text('Войдите в аккаунт, чтобы принять приглашение'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  test('Listing.fromJson читает избранное и поля компании для фильтров', () {
    final l = Listing.fromJson({
      ..._listingRow('x', 'Товар', companyId: 'c-1'),
      'condition': 'used',
      'company_is_verified': true,
    });
    expect(l.companyId, 'c-1');
    expect(l.condition, 'used');
    expect(l.companyIsVerified, isTrue);
  });

  test('Поиск: серверные фильтры и пагинация уходят в /listings', () async {
    Uri? captured;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        captured = request.url;
        return _json({
          'listings': [_listingRow('a1', 'Товар')],
          'total': 37,
          'page': 2,
          'totalPages': 2,
        });
      }),
    );
    final res = await api.fetchListingsPage(
      query: 'iphone',
      categorySlug: 'phones',
      city: 'Москва',
      priceMin: 1000,
      priceMax: 5000,
      condition: 'used',
      sellerType: 'private',
      verifiedOnly: true,
      categoryFilters: {
        'brand': ['apple', 'samsung'],
        'storage': {'min': '64', 'max': '512'},
        'warranty': true,
      },
      page: 2,
      limit: 20,
    );
    expect(res['total'], 37);
    expect((res['listings'] as List), hasLength(1));
    final qp = captured!.queryParameters;
    expect(qp['priceMin'], '1000');
    expect(qp['priceMax'], '5000');
    expect(qp['condition'], 'used');
    expect(qp['sellerType'], 'private');
    expect(qp['verified'], '1');
    expect(qp['page'], '2');
    expect(qp['limit'], '20');
    expect(captured!.queryParametersAll['filters[brand]'], ['apple', 'samsung']);
    expect(qp['filters[storage_min]'], '64');
    expect(qp['filters[storage_max]'], '512');
    expect(qp['filters[warranty]'], 'true');
  });

  test('Черновики: /listings/current сохраняет, читает и удаляет черновик', () async {
    final calls = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        calls.add('${request.method} $path');
        if (request.method == 'GET' && path.endsWith('/listings/current')) {
          return _json({
            'draft': {
              'id': 'd1',
              'payload': {'title': 'Черновик', 'price': '100'},
              'step': 'details',
            },
          });
        }
        if (request.method == 'PUT' && path.endsWith('/listings/current')) {
          return _json({'draft': {'id': 'd1'}});
        }
        if (request.method == 'DELETE' && path.endsWith('/listings/current')) {
          return _json({'ok': true});
        }
        return _json({'error': 'not found'}, status: 404);
      }),
    );
    final draft = await api.fetchListingDraft();
    expect(draft?['id'], 'd1');
    await api.saveListingDraft(payload: {'title': 'Черновик'}, step: 'details');
    await api.deleteListingDraft();
    expect(calls, [
      'GET /api/listings/current',
      'PUT /api/listings/current',
      'DELETE /api/listings/current',
    ]);
  });

  test('AppState: condition по умолчанию пустой, пустой телефон очищается при правке', () async {
    final bodies = <String, Map<String, dynamic>>{};
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST' && path.endsWith('/listings')) {
          bodies['create'] = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(_listingRow('new-1', 'Новое'));
        }
        if (request.method == 'PATCH' && path.contains('/listings/')) {
          bodies['update'] = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(_listingRow('l-1', 'Обновлённое'));
        }
        if (path.endsWith('/settings')) return _json({});
        if (path.endsWith('/categories')) return _json([]);
        if (path.endsWith('/listings/featured')) return _json([]);
        if (path.endsWith('/listings')) return _json([]);
        if (path.endsWith('/companies')) return _json([]);
        if (path.endsWith('/geography')) return _json({'regions': []});
        return _json({'error': 'not found'}, status: 404);
      }),
    );
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: api);
    await state.init();
    final cat = Category(id: 'cat-1', name: 'Электроника', slug: 'electronics');

    await state.createListing(
      title: 'Новое',
      description: 'Описание',
      price: 1000,
      category: cat,
      city: 'Москва',
    );
    expect(bodies['create']?['condition'], '');
    expect(bodies['create']?['type'], 'regular');
    expect(bodies['create']?['price'], 1000);

    await state.updateListing(
      'l-1',
      title: 'Обновлённое',
      description: 'Описание',
      price: 1000,
      category: cat,
      city: 'Москва',
      phone: null,
    );
    expect(bodies['update']?['condition'], '');
    expect(bodies['update']?['phone'], '');
  });
}
