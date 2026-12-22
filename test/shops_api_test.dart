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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fetchShopsFeedPage передаёт viewer_city, offset, limit и фильтры', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request;
        return _json({
          'stories': [
            {'id': 's1', 'media_type': 'video'},
          ],
          'has_more': true,
          'next_offset': 11,
        });
      }),
    );

    final page = await api.fetchShopsFeedPage(
      tab: 'following',
      city: 'Москва',
      categoryId: 'cat-1',
      viewerCity: 'Казань',
      offset: 10,
      limit: 10,
    );

    expect(seen.url.path, '/api/stories/shops/feed');
    expect(seen.url.queryParameters['tab'], 'following');
    expect(seen.url.queryParameters['city'], 'Москва');
    expect(seen.url.queryParameters['category_id'], 'cat-1');
    expect(seen.url.queryParameters['viewer_city'], 'Казань');
    expect(seen.url.queryParameters['offset'], '10');
    expect(seen.url.queryParameters['limit'], '10');
    expect((page['stories'] as List).single['id'], 's1');
    expect(page['has_more'], isTrue);
    expect(page['next_offset'], 11);
  });

  test('просмотры шопсов идут на реальные маршруты', () async {
    final paths = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        paths.add('${request.method} ${request.url.path}');
        return _json({'views': 7});
      }),
    );

    expect(await api.recordCompanyStoryView('c-1'), 7);
    expect(await api.recordUserStoryView('u-1'), 7);
    expect(paths, ['POST /api/stories/c-1/views', 'POST /api/stories/users/u-1/views']);
  });

  test('sendStoryReply передаёт parent_id и as_company', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request;
        return _json({
          'reply': {'id': 'r1', 'message': 'Да', 'parent_id': 'root'},
        }, 201);
      }),
    );

    final res = await api.sendStoryReply('company', 's1', 'Да', parentId: 'root', asCompany: true);

    expect(seen.url.path, '/api/stories/company/s1/replies');
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['message'], 'Да');
    expect(body['parent_id'], 'root');
    expect(body['as_company'], isTrue);
    expect((res['reply'] as Map)['id'], 'r1');
  });

  test('updateStoryReply и deleteStoryReply используют PATCH/DELETE', () async {
    final calls = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.method == 'DELETE') return _json({'ok': true, 'deleted': 3});
        return _json({'reply': {'id': 'r1', 'message': 'Новый текст'}});
      }),
    );

    final updated = await api.updateStoryReply('user', 's1', 'r1', 'Новый текст');
    final deleted = await api.deleteStoryReply('user', 's1', 'r1');

    expect(updated['message'], 'Новый текст');
    expect(deleted, 3);
    expect(calls, [
      'PATCH /api/stories/user/s1/replies/r1',
      'DELETE /api/stories/user/s1/replies/r1',
    ]);
  });

  test('жалоба на комментарий заполняет story_reply_id', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request;
        return _json({'complaint': {'id': 'x'}}, 201);
      }),
    );

    await api.createComplaint(targetType: 'story_reply', targetId: 'r1', reason: 'Спам');

    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['target_type'], 'story_reply');
    expect(body['story_reply_id'], 'r1');
  });

  test('findOrCreateConversation отправляет seller_id (контракт сервера)', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request;
        return _json({
          'conversation': {'id': 'conv-1'},
        }, 201);
      }),
    );

    final id = await api.findOrCreateConversation(listingId: 'l1', sellerId: 'u2');

    expect(id, 'conv-1');
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['listing_id'], 'l1');
    expect(body['seller_id'], 'u2');
    expect(body.containsKey('user_id'), isFalse);
  });

  test('createCompanyStory вызывает POST /companies/:id/stories', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request;
        return _json({
          'story': {'id': 's1', 'media_type': 'video'},
          'charged': 0,
          'free_remaining': 2,
        }, 201);
      }),
    );

    final res = await api.createCompanyStory('c1', {
      'media_url': '/uploads/a.mp4',
      'media_type': 'video',
      'caption': 'Новый товар',
      'listing_id': 'l1',
      'city': 'Москва',
    });

    expect(seen.method, 'POST');
    expect(seen.url.path, '/api/companies/c1/stories');
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['media_url'], '/uploads/a.mp4');
    expect(body['media_type'], 'video');
    expect(body['listing_id'], 'l1');
    expect((res['story'] as Map)['id'], 's1');
    expect(res['free_remaining'], 2);
  });

  test('deleteCompanyStory удаляет шопс по id', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        seen = request;
        return _json({'message': 'Шопс удалён'});
      }),
    );

    await api.deleteCompanyStory('s1');

    expect(seen.method, 'DELETE');
    expect(seen.url.path, '/api/stories/s1');
  });

  test('CRUD постов компании: реальные маршруты и тела', () async {
    final calls = <String>[];
    final bodies = <String>[];
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        bodies.add(request.body);
        if (request.method == 'DELETE') return _json({'message': 'Пост удалён'});
        return _json({
          'post': {'id': 'p1', 'title': 'Заголовок', 'is_pinned': request.url.path.endsWith('/pin')},
        });
      }),
    );

    await api.createCompanyPost('c1', {'title': 'Заголовок', 'content': 'Текст', 'media_urls': ['/uploads/a.jpg']});
    await api.updateCompanyPost('c1', 'p1', {'title': 'Новый', 'content': 'Текст 2'});
    await api.toggleCompanyPostPin('c1', 'p1');
    await api.deleteCompanyPost('c1', 'p1');

    expect(calls, [
      'POST /api/companies/c1/posts',
      'PATCH /api/companies/c1/posts/p1',
      'PATCH /api/companies/c1/posts/p1/pin',
      'DELETE /api/companies/c1/posts/p1',
    ]);
    final created = jsonDecode(bodies.first) as Map<String, dynamic>;
    expect(created['content'], 'Текст');
    expect(created['media_urls'], ['/uploads/a.jpg']);
  });
}
