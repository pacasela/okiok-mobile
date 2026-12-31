import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/api_cache.dart';
import 'package:okiok_mobile/data/api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('apiCacheNamespace: разделяет аккаунты и не хранит токен', () {
    expect(apiCacheNamespace(null), 'guest');
    expect(apiCacheNamespace(''), 'guest');
    final a = apiCacheNamespace('token-A');
    final b = apiCacheNamespace('token-B');
    expect(a, isNot('guest'));
    expect(a, isNot(b));
    expect(a.contains('token'), isFalse);
  });

  test('ApiClient: при пропадании сети отдаёт кэш публичного GET', () async {
    SharedPreferences.setMockInitialValues({});
    var offline = false;
    final client = MockClient((request) async {
      if (offline) throw const SocketException('no network');
      return http.Response.bytes(
        utf8.encode(jsonEncode({'site_name': 'OkiOk', 'v': 1})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(baseUrl: 'https://cms.example.test/api', client: client);

    final first = await api.send('GET', '/settings');
    expect((first as Map)['site_name'], 'OkiOk');
    await Future<void>.delayed(const Duration(milliseconds: 30));

    offline = true;
    final cached = await api.send('GET', '/settings');
    expect((cached as Map)['site_name'], 'OkiOk');
    expect(cached['v'], 1);
  });

  test('ApiClient: приватные GET не кэшируются и без сети отдают ошибку', () async {
    SharedPreferences.setMockInitialValues({});
    var offline = false;
    final client = MockClient((request) async {
      if (offline) throw const SocketException('no network');
      return http.Response.bytes(utf8.encode(jsonEncode({'ok': true})), 200);
    });
    final api = ApiClient(baseUrl: 'https://cms.example.test/api', client: client);
    await api.send('GET', '/notifications');
    await Future<void>.delayed(const Duration(milliseconds: 30));

    offline = true;
    await expectLater(
      api.send('GET', '/notifications'),
      throwsA(isA<ApiException>()),
    );
  });
}
