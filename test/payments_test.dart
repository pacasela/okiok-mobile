import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:okiok_mobile/data/api_client.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Ответ nginx, когда API временно недоступен (перезапуск сервиса).
http.Response _nginx502() => http.Response(
      '<html><head><title>502 Bad Gateway</title></head><body><center><h1>502 Bad Gateway</h1></center><hr><center>nginx</center></body></html>',
      502,
      headers: {'content-type': 'text/html'},
    );

void main() {
  test('topUpWallet: 10 ₽ создаёт платёж, если API ответил 200', () async {
    final bodies = <Map<String, dynamic>>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        expect(request.url.path, '/api/payments/topup');
        return _json({
          'payment': {'id': 'p1', 'amount': 10, 'status': 'pending'},
          'payment_url': 'https://securepay.tinkoff.ru/new/abc',
          'payment_id': 'p1',
        });
      }),
    );

    final res = await api.topUpWallet(10, provider: 'tbank');
    expect(res['payment_url'], 'https://securepay.tinkoff.ru/new/abc');
    expect(bodies, hasLength(1));
    expect(bodies.single['provider'], 'tbank');
    expect(bodies.single['amount'], 10);
    expect(bodies.single['currency'], 'RUB');
  });

  test('topUpWallet: кратковременные 502/503 (перезапуск API) повторяются прозрачно', () async {
    var attempts = 0;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        attempts++;
        if (attempts == 1) return _nginx502();
        if (attempts == 2) return http.Response('{"error":"Service Unavailable"}', 503);
        return _json({
          'payment': {'id': 'p2', 'amount': 10, 'status': 'pending'},
          'payment_url': 'https://securepay.tinkoff.ru/new/ok',
          'payment_id': 'p2',
        });
      }),
    );

    final res = await api.topUpWallet(10);
    expect(res['payment_url'], 'https://securepay.tinkoff.ru/new/ok');
    expect(attempts, 3);
  });

  test('topUpWallet: если API так и не поднялся — понятная ошибка вместо «502»', () async {
    var attempts = 0;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        attempts++;
        return _nginx502();
      }),
    );

    await expectLater(
      api.topUpWallet(10),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 502)
          .having((e) => e.message, 'message', contains('временно недоступен'))),
    );
    expect(attempts, 4);
  });

  test('topUpWallet: бизнес-ошибка 400 не повторяется', () async {
    var attempts = 0;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        attempts++;
        return _json({'error': 'Некорректная сумма'}, 400);
      }),
    );

    await expectLater(
      api.topUpWallet(-5),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 400)
          .having((e) => e.message, 'message', 'Некорректная сумма')),
    );
    expect(attempts, 1);
  });

  test('ApiClient: 502 без JSON даёт понятное сообщение о недоступности сервера', () async {
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => _nginx502()),
    );

    await expectLater(
      api.fetchSettings(),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 502)
          .having((e) => e.message, 'message', contains('временно недоступен'))),
    );
  });
}
