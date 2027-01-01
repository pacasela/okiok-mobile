import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/api_cache.dart';
import '../core/app_config.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// REST-клиент OkiOk. Базовый адрес задаётся при сборке:
/// `--dart-define=API_BASE_URL=https://your-cms.example/api`.
class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
      : _http = client ?? http.Client(),
        baseUrl = (baseUrl ?? AppConfig.apiBaseUrl).replaceAll(RegExp(r'/+$'), '');

  final http.Client _http;
  final String baseUrl;
  String? token;

  /// true, если последний запрос не дошёл до сервера (нет сети, таймаут,
  /// обрыв соединения). Любой полученный HTTP-ответ (даже 4xx/5xx) сбрасывает
  /// флаг: сервер доступен. Используется баннером «Нет подключения».
  final ValueNotifier<bool> offline = ValueNotifier<bool>(false);

  static const _timeout = Duration(seconds: 9);

  void _setOffline(bool value) {
    if (offline.value != value) offline.value = value;
  }

  /// Внеочередная проверка связи (кнопка «Повторить» и автоопроба баннера):
  /// лёгкий GET `/settings` мимо кэша с коротким таймаутом. При ответе
  /// сервера сбрасывает [offline] и возвращает true.
  Future<bool> ping() async {
    if (baseUrl.isEmpty) return false;
    try {
      await _http
          .get(Uri.parse('$baseUrl/settings'), headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 4));
      _setOffline(false);
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final clean = <String, dynamic>{};
    query?.forEach((k, v) {
      if (v == null) return;
      if (v is Iterable) {
        final values = v.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
        if (values.isNotEmpty) clean[k] = values;
        return;
      }
      final s = v.toString();
      if (s.isEmpty) return;
      clean[k] = s;
    });
    final uri = Uri.parse('$baseUrl$path');
    return clean.isEmpty ? uri : uri.replace(queryParameters: {...uri.queryParameters, ...clean});
  }

  Future<dynamic> send(String method, String path, {Map<String, dynamic>? query, Object? body, Duration? timeout}) async {
    if (baseUrl.isEmpty) {
      throw ApiException(
        'Не задан адрес API. Соберите приложение с '
        '--dart-define=API_BASE_URL=https://your-cms.example/api',
      );
    }
    final uri = _uri(path, query);
    final cacheKey = method == 'GET' && _isCacheablePath(path)
        ? '${apiCacheNamespace(token)}:$uri'
        : null;
    try {
      late http.Response res;
      final encoded = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'GET':
          res = await _http.get(uri, headers: _headers).timeout(timeout ?? _timeout);
          break;
        case 'POST':
          res = await _http.post(uri, headers: _headers, body: encoded).timeout(timeout ?? _timeout);
          break;
        case 'PATCH':
          res = await _http.patch(uri, headers: _headers, body: encoded).timeout(timeout ?? _timeout);
          break;
        case 'PUT':
          res = await _http.put(uri, headers: _headers, body: encoded).timeout(timeout ?? _timeout);
          break;
        case 'DELETE':
          res = await _http.delete(uri, headers: _headers, body: encoded).timeout(timeout ?? _timeout);
          break;
        default:
          throw ApiException('Неподдерживаемый метод $method');
      }
      // Ответ получен — сервер доступен, даже если это 4xx/5xx.
      _setOffline(false);
      final decoded = await _decode(res);
      if (cacheKey != null) unawaited(ApiCache.write(cacheKey, decoded));
      return decoded;
    } on ApiException catch (e) {
      if (cacheKey != null && (e.statusCode == null || e.statusCode! >= 500)) {
        final cached = await ApiCache.read(cacheKey);
        if (cached != null) return cached;
      }
      rethrow;
    } on TimeoutException {
      _setOffline(true);
      final cached = cacheKey == null ? null : await ApiCache.read(cacheKey);
      if (cached != null) return cached;
      throw ApiException('Сервер не отвечает. Проверьте подключение к интернету.');
    } on SocketException {
      _setOffline(true);
      final cached = cacheKey == null ? null : await ApiCache.read(cacheKey);
      if (cached != null) return cached;
      throw ApiException('Нет подключения к интернету.');
    } on http.ClientException catch (e) {
      _setOffline(true);
      final cached = cacheKey == null ? null : await ApiCache.read(cacheKey);
      if (cached != null) return cached;
      throw ApiException('Ошибка сети: ${e.message}');
    } on FormatException {
      final cached = cacheKey == null ? null : await ApiCache.read(cacheKey);
      if (cached != null) return cached;
      throw ApiException('Некорректный ответ сервера.');
    }
  }

  /// Кэшируем только публичные «витринные» GET-запросы: их можно показать
  /// без сети, а приватные разделы (чаты, профиль, уведомления) — нельзя.
  static bool _isCacheablePath(String path) {
    const exact = {
      '/settings',
      '/categories',
      '/home-config',
      '/geography',
      '/modules/active',
      '/listings',
      '/listings/featured',
      '/services/shop-companies',
      '/services/premium-companies',
      '/ads/active',
    };
    if (exact.contains(path)) return true;
    return path.startsWith('/seo-landings/') && !path.contains('/admin/');
  }

  /// Крупные JSON-ответы (например, дерево категорий ~400 КБ) декодируем в
  /// отдельном изоляте, чтобы не ронять кадры на UI-потоке.
  Future<dynamic> _decode(http.Response res) async {
    dynamic json;
    if (res.bodyBytes.isNotEmpty) {
      try {
        final bytes = res.bodyBytes;
        if (bytes.length >= 64 * 1024) {
          json = await Isolate.run(() => jsonDecode(utf8.decode(bytes)));
        } else {
          json = jsonDecode(utf8.decode(bytes));
        }
      } catch (_) {
        json = null;
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return json;
    String? message;
    if (json is Map) {
      message = (json['message'] ?? json['error'] ?? json['detail'])?.toString();
    }
    throw ApiException(message?.isNotEmpty == true ? message! : _defaultError(res.statusCode), statusCode: res.statusCode);
  }

  String _defaultError(int code) {
    switch (code) {
      case 400:
        return 'Некорректный запрос.';
      case 401:
        return 'Требуется авторизация.';
      case 403:
        return 'Доступ запрещён.';
      case 404:
        return 'Не найдено.';
      case 409:
        return 'Пользователь с такими данными уже существует.';
      case 429:
        return 'Слишком много попыток. Попробуйте позже.';
      case 502:
      case 503:
      case 504:
        return 'Сервер временно недоступен. Попробуйте ещё раз через несколько секунд.';
      default:
        return 'Ошибка сервера ($code). Попробуйте ещё раз.';
    }
  }

  static Map<String, dynamic> asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return const {};
  }

  static List<Map<String, dynamic>> asList(dynamic json) {
    dynamic src = json;
    if (src is Map) {
      for (final key in [
        'data',
        'items',
        'listings',
        'results',
        'rows',
        'notifications',
        'conversations',
        'favorites',
        'transactions',
        'categories',
        'companies',
        'regions',
      ]) {
        if (src[key] is List) {
          src = src[key];
          break;
        }
      }
      // Одиночная обёртка (`{favorites: [...]}`, `{notifications: [...]}` и т.п.).
      if (identical(src, json) && src.length == 1 && src.values.first is List) {
        src = src.values.first;
      }
    }
    if (src is List) return src.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    return const [];
  }

  // ─────────────────────────── Публичные методы ───────────────────────────

  Future<Map<String, dynamic>> fetchSettings() async {
    final map = asMap(await send('GET', '/settings'));
    return map['settings'] is Map ? asMap(map['settings']) : map;
  }

  /// `GET /geography` — регионы и города.
  Future<List<Map<String, dynamic>>> fetchGeography() async {
    final json = await send('GET', '/geography');
    if (json is Map && json['regions'] is List) return asList(json['regions']);
    return asList(json);
  }

  Future<List<Map<String, dynamic>>> fetchCategories() async => asList(await send('GET', '/categories'));

  /// Лёгкий список только корневых категорий для главной (`?root=1`):
  /// не тянет ~400 КБ полного дерева на старте. Полное дерево догружается
  /// в фоне после главной и нужно каталогу/поиску/форме объявления.
  Future<List<Map<String, dynamic>>> fetchRootCategories() async =>
      asList(await send('GET', '/categories', query: {'root': '1'}));

  // ─────────────────────────── Модули и реклама (modules/ads) ───────────────────────────

  /// `GET /modules/active` — реально включённые runtime-модули.
  Future<List<Map<String, dynamic>>> fetchActiveModules() async {
    final json = asMap(await send('GET', '/modules/active'));
    if (json['modules'] is List) return asList(json['modules']);
    return const [];
  }

  /// `GET /ads/active?slot=&device=&region=` — активные кампании слота.
  /// Возвращает `null`, если ответ не похож на контракт модуля рекламы
  /// (например, stub-заглушка выключенного модуля).
  Future<Map<String, dynamic>?> fetchAdsActive({
    required String slot,
    String device = 'mobile',
    String region = '',
  }) async {
    final json = await send('GET', '/ads/active', query: {
      'slot': slot,
      'device': device,
      if (region.trim().isNotEmpty) 'region': region.trim(),
    });
    if (json is! Map || json['campaigns'] is! List || !json.containsKey('slot')) return null;
    return asMap(json);
  }

  /// `GET /ads/popups?device=&region=` — активные всплывающие уведомления.
  Future<List<Map<String, dynamic>>?> fetchAdsPopups({
    String device = 'mobile',
    String region = '',
  }) async {
    final json = await send('GET', '/ads/popups', query: {
      'device': device,
      if (region.trim().isNotEmpty) 'region': region.trim(),
    });
    if (json is! Map || json['popups'] is! List) return null;
    return asList(json['popups']);
  }

  /// `GET /ads/shops/promoted` — продвигаемые магазины.
  Future<List<Map<String, dynamic>>?> fetchAdsPromotedShops() async {
    final json = await send('GET', '/ads/shops/promoted');
    if (json is! Map || (json['promotions'] is! List && json['shops'] is! List && json['items'] is! List)) {
      return null;
    }
    final raw = json['promotions'] ?? json['shops'] ?? json['items'];
    return asList(raw);
  }

  /// `POST /ads/events` — показ/клик/закрытие рекламы.
  Future<void> sendAdEvent({
    required String eventId,
    required String type,
    String? campaignId,
    String? popupId,
    String? slotId,
    String deviceType = 'mobile',
    String? sessionId,
  }) async {
    await send('POST', '/ads/events', body: {
      'eventId': eventId,
      'type': type,
      if (campaignId != null && campaignId.isNotEmpty) 'campaignId': campaignId,
      if (popupId != null && popupId.isNotEmpty) 'popupId': popupId,
      if (slotId != null && slotId.isNotEmpty) 'slotId': slotId,
      'deviceType': deviceType,
      if (sessionId != null && sessionId.isNotEmpty) 'sessionId': sessionId,
    });
  }

  /// `GET /seo-landings/:slug` — публичная SEO-посадочная (`/l/:slug`).
  Future<Map<String, dynamic>?> fetchSeoLanding(String slug) async {
    try {
      final json = asMap(await send('GET', '/seo-landings/${Uri.encodeComponent(slug)}'));
      final landing = json['landing'];
      return landing is Map ? asMap(landing) : (json['id'] != null ? json : null);
    } catch (_) {
      return null;
    }
  }

  Future<void> trackSeoLandingView(String slug) async {
    try {
      await send('POST', '/seo-landings/${Uri.encodeComponent(slug)}/view', body: const {});
    } catch (_) {
      // Счётчик просмотров не критичен для страницы.
    }
  }

  /// `GET /home-config` — настройки блоков главной из админки (конструктор).
  Future<Map<String, dynamic>> fetchHomeConfig() async =>
      asMap(await send('GET', '/home-config'));

  /// `GET /services/shop-companies` — блок «Шопы» на главной (с ротацией).
  Future<List<Map<String, dynamic>>> fetchShopCompanies({int limit = 12}) async {
    final json = asMap(await send('GET', '/services/shop-companies', query: {'limit': limit}));
    return asList(json['companies'] ?? json);
  }

  /// `GET /services/premium-companies` — премиум-магазины для главной.
  Future<List<Map<String, dynamic>>> fetchPremiumCompanies() async {
    final json = asMap(await send('GET', '/services/premium-companies'));
    return asList(json['companies'] ?? json);
  }

  /// `GET /listings` с серверной фильтрацией и пагинацией: возвращает
  /// `{listings, total, page, totalPages}`. Параметры категории уходят как
  /// `filters[key]`, `filters[key_min]`, `filters[key_max]` (как в вебе).
  Future<Map<String, dynamic>> fetchListingsPage({
    String? query,
    String? categorySlug,
    String? city,
    String? region,
    String? sort,
    bool? featured,
    bool excludeFeatured = false,
    num? priceMin,
    num? priceMax,
    String condition = '',
    String companyId = '',
    bool companyOnly = false,
    String sellerType = '',
    bool verifiedOnly = false,
    Map<String, dynamic> categoryFilters = const {},
    String sortBy = '',
    String sortDir = 'desc',
    int page = 1,
    int limit = 20,
  }) async {
    final params = <String, dynamic>{
      'q': query,
      'search': query,
      'categorySlug': categorySlug,
      'city': city,
      'region': region,
      'sort': sort,
      'featured': featured == true ? 'true' : null,
      if (excludeFeatured) 'excludeFeatured': 'true',
      if (priceMin != null) 'priceMin': priceMin,
      if (priceMax != null) 'priceMax': priceMax,
      if (condition.trim().isNotEmpty) 'condition': condition.trim(),
      if (companyId.trim().isNotEmpty) 'companyId': companyId.trim(),
      if (companyOnly) 'companyOnly': 'true',
      if (sellerType.trim().isNotEmpty) 'sellerType': sellerType.trim(),
      if (verifiedOnly) 'verified': '1',
      if (sortBy.trim().isNotEmpty) 'sortBy': sortBy.trim(),
      if (sortBy.trim().isNotEmpty) 'sortDir': sortDir,
      'page': page,
      'limit': limit,
    };
    for (final entry in categoryFilters.entries) {
      final key = entry.key;
      final raw = entry.value;
      if (key.isEmpty || raw == null || raw == '') continue;
      if (raw is bool) {
        if (raw) params['filters[$key]'] = 'true';
        continue;
      }
      if (raw is Iterable) {
        final values = raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
        if (values.isNotEmpty) params['filters[$key]'] = values;
        continue;
      }
      if (raw is Map) {
        final min = raw['min']?.toString() ?? '';
        final max = raw['max']?.toString() ?? '';
        if (min.isNotEmpty) params['filters[${key}_min]'] = min;
        if (max.isNotEmpty) params['filters[${key}_max]'] = max;
        continue;
      }
      final value = raw.toString().trim();
      if (value.isEmpty || value == 'false') continue;
      params['filters[$key]'] = value;
    }
    final raw = await send('GET', '/listings', query: params);
    final rows = raw is List ? asList(raw) : asList(asMap(raw)['listings'] ?? raw);
    final json = raw is Map ? asMap(raw) : <String, dynamic>{'total': rows.length, 'page': page};
    return <String, dynamic>{
      'listings': rows,
      'total': int.tryParse('${json['total']}') ?? rows.length,
      'page': int.tryParse('${json['page']}') ?? page,
      'totalPages': int.tryParse('${json['totalPages']}') ?? 1,
    };
  }

  Future<List<Map<String, dynamic>>> fetchListings({
    String? query,
    String? categorySlug,
    String? city,
    String? sort,
    bool? featured,
    bool excludeFeatured = false,
    int page = 1,
    int limit = 24,
  }) async {
    final result = await fetchListingsPage(
      query: query,
      categorySlug: categorySlug,
      city: city,
      sort: sort,
      featured: featured,
      excludeFeatured: excludeFeatured,
      page: page,
      limit: limit,
    );
    return (result['listings'] as List).cast<Map<String, dynamic>>();
  }

  /// `GET /classification/categories/:id/attributes` — определения
  /// характеристик категории (для фильтров поиска).
  Future<List<Map<String, dynamic>>> fetchCategoryAttributes(String categoryId) async {
    final json = asMap(await send('GET', '/classification/categories/${Uri.encodeComponent(categoryId)}/attributes'));
    return asList(json['attributes'] ?? json);
  }

  /// `GET /listings/current` — сохранённый черновик (общий или для объявления).
  Future<Map<String, dynamic>?> fetchListingDraft({String? listingId}) async {
    final json = asMap(await send('GET', '/listings/current', query: {
      if (listingId != null && listingId.isNotEmpty) 'listing_id': listingId,
    }));
    final draft = json['draft'];
    return draft is Map ? asMap(draft) : null;
  }

  /// `PUT /listings/current` — автосохранение черновика.
  Future<Map<String, dynamic>?> saveListingDraft({
    required Map<String, dynamic> payload,
    required String step,
    String? listingId,
    String? companyId,
  }) async {
    final json = asMap(await send('PUT', '/listings/current', body: {
      'payload': payload,
      'step': step,
      'listing_id': listingId,
      'company_id': companyId,
    }));
    final draft = json['draft'];
    return draft is Map ? asMap(draft) : null;
  }

  /// `DELETE /listings/current` — очистить черновик после публикации.
  Future<void> deleteListingDraft({String? listingId}) async {
    await send('DELETE', '/listings/current', query: {
      if (listingId != null && listingId.isNotEmpty) 'listing_id': listingId,
    });
  }

  /// `GET /listings/user/:userId` — объявления пользователя.
  Future<List<Map<String, dynamic>>> fetchUserListings(String userId) async {
    final json = await send('GET', '/listings/user/${Uri.encodeComponent(userId)}');
    if (json is Map && json['listings'] is List) return asList(json['listings']);
    return asList(json);
  }

  Future<List<Map<String, dynamic>>> fetchFeatured({int limit = 8}) async =>
      asList(await send('GET', '/listings/featured', query: {'limit': limit}));

  Future<Map<String, dynamic>?> fetchListingBySlug(String slug) async {
    final json = await send('GET', '/listings/${Uri.encodeComponent(slug)}');
    dynamic source = json;
    if (json is Map) {
      for (final key in const ['listing', 'data', 'product']) {
        if (json[key] is Map) {
          source = json[key];
          break;
        }
      }
    }
    final map = asMap(source);
    return map.isEmpty ? null : map;
  }

  /// `GET /listings/by-id/:id` — объявление по id (обновление после покупки услуги).
  Future<Map<String, dynamic>?> fetchListingById(String id) async {
    final json = await send('GET', '/listings/by-id/${Uri.encodeComponent(id)}');
    dynamic source = json;
    if (json is Map) {
      for (final key in const ['listing', 'data', 'product']) {
        if (json[key] is Map) {
          source = json[key];
          break;
        }
      }
    }
    final map = asMap(source);
    return map.isEmpty ? null : map;
  }

  /// `GET /listings/:slug/similar` — похожие объявления (как в веб-версии).
  Future<List<Map<String, dynamic>>> fetchSimilarListings(String slug) async =>
      asList(await send('GET', '/listings/${Uri.encodeComponent(slug)}/similar'));

  Future<void> incrementViews(String id) async {
    try {
      await send('POST', '/listings/$id/views');
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> fetchCompanies({int limit = 24}) async =>
      asList(await send('GET', '/companies', query: {'limit': limit}));

  Future<List<Map<String, dynamic>>> fetchAllCompanies() async {
    final json = await send('GET', '/companies/all');
    if (json is Map && json['companies'] is List) return asList(json['companies']);
    return asList(json);
  }

  Future<Map<String, dynamic>> createCompany(Map<String, dynamic> payload) async {
    final json = await send('POST', '/companies', body: payload);
    final map = asMap(json);
    return map['company'] is Map ? asMap(map['company']) : map;
  }

  Future<Map<String, dynamic>> updateCompany(String id, Map<String, dynamic> payload) async {
    final json = await send('PATCH', '/companies/${Uri.encodeComponent(id)}', body: payload);
    final map = asMap(json);
    return map['company'] is Map ? asMap(map['company']) : map;
  }

  /// `POST /companies/join/:code` — принять приглашение в компанию.
  Future<Map<String, dynamic>> joinCompany(String code) async =>
      asMap(await send('POST', '/companies/join/${Uri.encodeComponent(code)}'));

  Future<void> subscribeCompany(String id) async {
    await send('POST', '/companies/${Uri.encodeComponent(id)}/subscribe', body: const {});
  }

  Future<void> unsubscribeCompany(String id) async {
    await send('DELETE', '/companies/${Uri.encodeComponent(id)}/subscribe');
  }

  /// `GET /profiles/:id` — карточка продавца (+ subscribers_count, subscribed).
  Future<Map<String, dynamic>> fetchProfile(String id) async =>
      asMap(await send('GET', '/profiles/${Uri.encodeComponent(id)}'));

  /// `POST /profiles/:id/subscribe` — подписка на пользователя (миграция 136).
  Future<Map<String, dynamic>> subscribeUser(String id) async =>
      asMap(await send('POST', '/profiles/${Uri.encodeComponent(id)}/subscribe', body: const {}));

  Future<Map<String, dynamic>> unsubscribeUser(String id) async =>
      asMap(await send('DELETE', '/profiles/${Uri.encodeComponent(id)}/subscribe'));

  Future<Map<String, dynamic>?> fetchCompanyBySlug(String slug) async {
    final json = await send('GET', '/companies/${Uri.encodeComponent(slug)}');
    final map = asMap(json is Map && json['data'] is Map ? json['data'] : json);
    final company = map['company'] is Map ? asMap(map['company']) : map;
    return company.isEmpty ? null : company;
  }

  /// `GET /profiles/:id` — публичный профиль (имя, аватар, дата регистрации).
  Future<Map<String, dynamic>> fetchPublicProfile(String userId) async {
    final map = asMap(await send('GET', '/profiles/${Uri.encodeComponent(userId)}'));
    return map['profile'] is Map ? asMap(map['profile']) : map;
  }

  // ─────────────────────────────── Авторизация ───────────────────────────────

  Future<Map<String, dynamic>> login(String email, String password) async {
    final json = await send('POST', '/auth/login', body: {'email': email.trim(), 'password': password});
    final map = asMap(json);
    return map['data'] is Map ? asMap(map['data']) : map;
  }

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
    String? phone,
    String? accountType,
    Map<String, dynamic>? company,
  }) async {
    final json = await send('POST', '/auth/register', body: {
      'name': name.trim(),
      'email': email.trim(),
      'password': password,
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (accountType != null && accountType.isNotEmpty) 'account_type': accountType,
      if (company != null && company.isNotEmpty) 'company': company,
    });
    final map = asMap(json);
    return map['data'] is Map ? asMap(map['data']) : map;
  }

  Future<Map<String, dynamic>> verifyEmail(String email, String code) async {
    final json = await send('POST', '/auth/verify-email', body: {'email': email.trim(), 'code': code.trim()});
    final map = asMap(json);
    return map['data'] is Map ? asMap(map['data']) : map;
  }

  Future<Map<String, dynamic>> verifyEmailToken(String token) async {
    final json = await send('POST', '/auth/verify-email', body: {'token': token.trim()});
    final map = asMap(json);
    return map['data'] is Map ? asMap(map['data']) : map;
  }

  Future<void> resendCode(String email) async {
    await send('POST', '/auth/resend-code', body: {'email': email.trim()});
  }

  Future<void> forgotPassword(String email) async {
    await send('POST', '/auth/forgot-password', body: {'email': email.trim()});
  }

  Future<void> resetPassword(String token, String password) async {
    await send('POST', '/auth/reset-password', body: {'token': token.trim(), 'password': password});
  }

  Future<Map<String, dynamic>> me() async {
    final json = await send('GET', '/auth/me');
    final map = asMap(json);
    return map['user'] is Map ? asMap(map['user']) : (map['data'] is Map ? asMap(map['data']) : map);
  }

  Future<void> logout() async {
    try {
      await send('POST', '/auth/logout');
    } catch (_) {}
  }

  // ──────────────────────────────── Избранное ────────────────────────────────

  /// Полные записи избранных объявлений (сервер возвращает `l.*` вместе с
  /// `favorite_id` / `favorited_at`), чтобы список не зависел от общей ленты.
  Future<List<Map<String, dynamic>>> fetchFavorites() async {
    final all = <Map<String, dynamic>>[];
    var offset = 0;
    const limit = 200;
    for (var page = 0; page < 50; page += 1) {
      final json = asMap(await send('GET', '/favorites', query: {'limit': limit, 'offset': offset}));
      final list = asList(json['favorites'] ?? json);
      all.addAll(list.map(asMap).where((m) => (m['id'] ?? m['listing_id']) != null));
      if (json['has_more'] != true || list.isEmpty) break;
      offset += list.length;
    }
    return all;
  }

  Future<void> addFavorite(String listingId) async {
    await send('POST', '/favorites/$listingId');
  }

  Future<void> removeFavorite(String listingId) async {
    await send('DELETE', '/favorites/$listingId');
  }

  // ─────────────────────────────── Объявления ───────────────────────────────

  Future<Map<String, dynamic>> createListing(Map<String, dynamic> payload) async {
    final json = await send('POST', '/listings', body: payload);
    final map = asMap(json);
    if (map['listing'] is Map) return asMap(map['listing']);
    if (map['data'] is Map) return asMap(map['data']);
    return map;
  }

  Future<Map<String, dynamic>> updateListing(String id, Map<String, dynamic> payload) async {
    final json = await send('PATCH', '/listings/$id', body: payload);
    final map = asMap(json);
    if (map['listing'] is Map) return asMap(map['listing']);
    if (map['data'] is Map) return asMap(map['data']);
    return map;
  }

  Future<void> deleteListing(String id) async {
    await send('DELETE', '/listings/$id');
  }

  /// Видео объявления (`POST /listings/:id/media`, как `saveListingVideo` из веб-версии).
  Future<void> saveListingVideo(String listingId, String url) async {
    await send('POST', '/listings/$listingId/media', body: {
      'kind': 'video',
      'url': url,
      'sort_order': 0,
    });
  }

  // ─────────────────────── Классификатор (характеристики) ───────────────────────

  /// Схема категории: атрибуты и сценарий публикации
  /// (`GET /classification/categories/:id/schema`).
  Future<Map<String, dynamic>> fetchCategorySchema(String categoryId, {bool includeArchived = false}) async {
    final data = await send('GET', '/classification/categories/${Uri.encodeComponent(categoryId)}/schema', query: {
      if (includeArchived) 'include_archived': '1',
    });
    return asMap(data);
  }

  /// `GET /classification/dicts/:key/items` — элементы справочника
  /// (марки авто, модели, бренды техники и т.п.).
  Future<List<Map<String, dynamic>>> fetchDictItems(
    String dictKey, {
    String? search,
    String? parentId,
    int limit = 50,
  }) async {
    final json = await send('GET', '/classification/dicts/${Uri.encodeComponent(dictKey)}/items', query: {
      // Контракт сервера: q — поиск, parent — id родительского элемента.
      if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
      if (parentId != null && parentId.isNotEmpty) 'parent': parentId,
      'limit': limit,
    });
    final map = asMap(json);
    return map['items'] is List ? asList(map['items']) : asList(json);
  }

  // ─────────────────────────────── Сообщения ───────────────────────────────

  Future<List<Map<String, dynamic>>> fetchConversations() async =>
      asList(await send('GET', '/conversations'));

  /// Полные данные диалога (включая `listing.category_name` для быстрых ответов).
  Future<Map<String, dynamic>> fetchConversation(String conversationId) async {
    final json = await send('GET', '/conversations/${Uri.encodeComponent(conversationId)}');
    final map = asMap(json);
    return map['conversation'] is Map ? asMap(map['conversation']) : map;
  }

  Future<List<Map<String, dynamic>>> fetchMessages(String conversationId) async {
    final json = await send('GET', '/conversations/$conversationId/messages');
    if (json is Map && json['messages'] is List) return asList(json['messages']);
    return asList(json);
  }

  /// `GET /api/quick-messages` — шаблоны поддержки.
  Future<List<Map<String, dynamic>>> fetchQuickMessages() async {
    final json = await send('GET', '/quick-messages');
    if (json is Map && json['quickMessages'] is List) return asList(json['quickMessages']);
    return asList(json);
  }

  Future<Map<String, dynamic>> editMessage(String conversationId, String messageId, String text) async {
    final json = await send(
      'PATCH',
      '/conversations/${Uri.encodeComponent(conversationId)}/messages/${Uri.encodeComponent(messageId)}',
      body: {'body': text},
    );
    final map = asMap(json);
    return map['message'] is Map ? asMap(map['message']) : map;
  }

  Future<void> deleteMessage(String conversationId, String messageId) async {
    await send(
      'DELETE',
      '/conversations/${Uri.encodeComponent(conversationId)}/messages/${Uri.encodeComponent(messageId)}',
    );
  }

  /// Скачать приватное вложение с Bearer-токеном (для документа/аудио).
  Future<List<int>> fetchBytes(String path) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '${AppConfig.siteUrl}$path');
    final request = http.Request('GET', uri);
    if (token != null && token!.isNotEmpty) request.headers['Authorization'] = 'Bearer $token';
    final streamed = await _http.send(request).timeout(const Duration(seconds: 20));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(_decodeErrorMessage(res), statusCode: res.statusCode);
    }
    return res.bodyBytes;
  }

  String _decodeErrorMessage(http.Response res) {
    try {
      final m = jsonDecode(res.body);
      if (m is Map && m['error'] != null) return m['error'].toString();
    } catch (_) {}
    return _defaultError(res.statusCode);
  }

  Future<Map<String, dynamic>> sendMessage(String conversationId, String text) async {
    final json = await send('POST', '/conversations/$conversationId/messages', body: {'body': text});
    final map = asMap(json);
    return map['message'] is Map ? asMap(map['message']) : map;
  }

  /// `POST /conversations/:id/messages` (multipart, поле `file`) — сообщение
  /// с вложением (картинка, документ, аудио или голосовое с длительностью).
  Future<Map<String, dynamic>> sendMessageWithAttachment(
    String conversationId, {
    String body = '',
    required List<int> bytes,
    required String filename,
    String? mimeType,
    int? durationSeconds,
  }) async {
    final request = http.MultipartRequest('POST', _uri('/conversations/$conversationId/messages'));
    request.headers.addAll({for (final e in _headers.entries) if (e.key.toLowerCase() != 'content-type') e.key: e.value});
    request.fields['body'] = body;
    if (durationSeconds != null && durationSeconds > 0) {
      request.fields['duration_seconds'] = '${durationSeconds.clamp(1, 600)}';
    }
    http.MediaType? media;
    if (mimeType != null && mimeType.isNotEmpty) {
      try {
        media = http.MediaType.parse(mimeType);
      } catch (_) {}
    }
    request.files.add(http.MultipartFile.fromBytes(
      'file',
      bytes,
      filename: filename.isEmpty ? 'file' : filename,
      contentType: media,
    ));
    try {
      final streamed = await _http.send(request).timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 30));
      final map = asMap(_decode(res));
      return map['message'] is Map ? asMap(map['message']) : map;
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('Сервер не отвечает. Проверьте подключение к интернету.');
    } on SocketException {
      throw ApiException('Нет подключения к интернету.');
    } on http.ClientException catch (e) {
      throw ApiException('Ошибка сети: ${e.message}');
    }
  }

  /// `POST /conversations` — личный диалог.
  ///
  /// Сервер ждёт `{listing_id, seller_id}`; `sellerId` (или `userId` для
  /// совместимости) уходит именно в `seller_id` — иначе сервер отвечал 400
  /// «listing_id и seller_id обязательны».
  Future<String?> findOrCreateConversation({String? listingId, String? userId, String? sellerId}) async {
    final seller = sellerId ?? userId;
    final json = await send('POST', '/conversations', body: {
      if (listingId != null) 'listing_id': listingId,
      if (seller != null && seller.isNotEmpty) 'seller_id': seller,
    });
    final map = asMap(json);
    final conv = map['conversation'] is Map ? asMap(map['conversation']) : (map['data'] is Map ? asMap(map['data']) : map);
    return (conv['id'] ?? map['id'] ?? map['conversation_id'])?.toString();
  }

  Future<void> markConversationRead(String conversationId) async {
    try {
      await send('PATCH', '/conversations/$conversationId/read');
    } catch (_) {}
  }

  // ─────────────────────────────── Уведомления ───────────────────────────────

  /// Страница уведомлений: `GET /notifications?limit=&offset=` возвращает
  /// `{notifications, unread}`; `unread` — общее число непрочитанных, включая
  /// ещё не загруженные страницы (если сервер его не прислал — null).
  Future<({List<Map<String, dynamic>> items, int? unread})> fetchNotificationsPage({
    int limit = 50,
    int offset = 0,
  }) async {
    final json = await send('GET', '/notifications', query: {'limit': limit, 'offset': offset});
    final items = asList(json);
    final unreadRaw = json is Map ? (json['unread'] ?? json['unread_count']) : null;
    final unread = unreadRaw is num ? unreadRaw.toInt() : int.tryParse('${unreadRaw ?? ''}');
    return (items: items, unread: unread);
  }

  Future<List<Map<String, dynamic>>> fetchNotifications({int limit = 50, int offset = 0}) async =>
      (await fetchNotificationsPage(limit: limit, offset: offset)).items;

  Future<void> markNotificationRead(String id) async {
    await send('POST', '/notifications/$id/read');
  }

  Future<void> markAllNotificationsRead() async {
    await send('POST', '/notifications/read-all');
  }

  // ──────────────────────────────── Отзывы ────────────────────────────────

  /// `GET /reviews/:targetType/:targetId` (`getReviews` из веб-версии).
  Future<List<Map<String, dynamic>>> fetchReviews(String targetType, String targetId) async {
    final json = await send('GET', '/reviews/${Uri.encodeComponent(targetType)}/${Uri.encodeComponent(targetId)}');
    if (json is Map && json['reviews'] is List) return asList(json['reviews']);
    return asList(json);
  }

  /// `GET /reviews/:targetType/:targetId/aggregate` — реальный рейтинг и число отзывов.
  Future<Map<String, dynamic>> fetchRatingAggregate(String targetType, String targetId) async {
    final map = asMap(await send('GET', '/reviews/${Uri.encodeComponent(targetType)}/${Uri.encodeComponent(targetId)}/aggregate'));
    return map['aggregate'] is Map ? asMap(map['aggregate']) : map;
  }

  /// `POST /reviews` — оставить отзыв о пользователе, компании или объявлении.
  Future<Map<String, dynamic>> createReview({
    required String targetType,
    required String targetId,
    required int rating,
    String title = '',
    String comment = '',
  }) async {
    final map = asMap(await send('POST', '/reviews', body: {
      'target_type': targetType,
      'target_id': targetId,
      'rating': rating,
      if (title.trim().isNotEmpty) 'title': title.trim(),
      'comment': comment.trim(),
    }));
    return map['review'] is Map ? asMap(map['review']) : map;
  }

  /// `PATCH /reviews/:id` — редактирование своего отзыва.
  Future<Map<String, dynamic>> updateReview(
    String reviewId, {
    required int rating,
    String title = '',
    String comment = '',
  }) async {
    final map = asMap(await send('PATCH', '/reviews/${Uri.encodeComponent(reviewId)}', body: {
      'rating': rating,
      'title': title.trim(),
      'comment': comment.trim(),
    }));
    return map['review'] is Map ? asMap(map['review']) : map;
  }

  /// `DELETE /reviews/:id` — удалить свой отзыв (или администратор).
  Future<void> deleteReview(String reviewId) async {
    await send('DELETE', '/reviews/${Uri.encodeComponent(reviewId)}');
  }

  /// `POST /reviews/:id/complain` — пожаловаться на отзыв.
  Future<void> complainReview(String reviewId, String reason, {String comment = ''}) async {
    await send('POST', '/reviews/${Uri.encodeComponent(reviewId)}/complain', body: {
      'reason': reason.trim(),
      if (comment.trim().isNotEmpty) 'comment': comment.trim(),
    });
  }

  /// `POST /reviews/:id/respond` — ответ компании на отзыв
  /// (owner/moderator с правом «Отзывы»).
  Future<Map<String, dynamic>> respondToReview(String reviewId, String response) async {
    final map = asMap(await send(
      'POST',
      '/reviews/${Uri.encodeComponent(reviewId)}/respond',
      body: {'response': response.trim()},
    ));
    return map['review'] is Map ? asMap(map['review']) : map;
  }

  /// `DELETE /reviews/:id/respond` — удалить ответ компании.
  Future<void> deleteReviewResponse(String reviewId) async {
    await send('DELETE', '/reviews/${Uri.encodeComponent(reviewId)}/respond');
  }

  // ──────────────────────────────── Шопсы ────────────────────────────────

  /// `POST /stories/:type/:id/like` (`toggleStoryLike` из веб-версии).
  Future<Map<String, dynamic>> toggleStoryLike(String type, String storyId) async =>
      asMap(await send('POST', '/stories/$type/${Uri.encodeComponent(storyId)}/like'));

  /// `GET /stories/:type/:id/likes` — счётчик лайков и лайкнул ли зритель.
  Future<Map<String, dynamic>> fetchStoryLikes(String type, String storyId) async =>
      asMap(await send('GET', '/stories/$type/${Uri.encodeComponent(storyId)}/likes'));

  /// `POST /stories/:id/views` — просмотр магазинного шопса.
  ///
  /// Сервер считает просмотр уникальным для авторизованного зрителя
  /// (`story_views` + UNIQUE) и не накручивает счётчик автору. Возвращает
  /// актуальное число просмотров.
  Future<int> recordCompanyStoryView(String storyId) async {
    final map = asMap(await send('POST', '/stories/${Uri.encodeComponent(storyId)}/views'));
    return _intValue(map['views']);
  }

  /// `POST /stories/users/:id/views` — просмотр личного шопса.
  Future<int> recordUserStoryView(String storyId) async {
    final map = asMap(await send('POST', '/stories/users/${Uri.encodeComponent(storyId)}/views'));
    return _intValue(map['views']);
  }

  /// `GET /stories/:type/:id/replies` — ответы на шопс.
  Future<List<Map<String, dynamic>>> fetchStoryReplies(String type, String storyId) async {
    final json = await send('GET', '/stories/$type/${Uri.encodeComponent(storyId)}/replies');
    if (json is Map && json['replies'] is List) return asList(json['replies']);
    return asList(json);
  }

  /// `POST /stories/:type/:id/replies` — комментарий или ответ на комментарий.
  ///
  /// `parentId` прикрепляет ответ к ветке (сервер сам склеивает ответ на
  /// ответ с корнем), `asCompany` доступен только владельцу/модератору
  /// магазина, которому принадлежит шопс.
  Future<Map<String, dynamic>> sendStoryReply(
    String type,
    String storyId,
    String message, {
    String? parentId,
    bool asCompany = false,
  }) async =>
      asMap(await send('POST', '/stories/$type/${Uri.encodeComponent(storyId)}/replies', body: {
        'message': message,
        if (parentId != null && parentId.isNotEmpty) 'parent_id': parentId,
        if (asCompany) 'as_company': true,
      }));

  /// `PATCH /stories/:type/:id/replies/:replyId` — редактировать свой ответ.
  Future<Map<String, dynamic>> updateStoryReply(String type, String storyId, String replyId, String message) async {
    final map = asMap(await send(
      'PATCH',
      '/stories/$type/${Uri.encodeComponent(storyId)}/replies/${Uri.encodeComponent(replyId)}',
      body: {'message': message},
    ));
    return map['reply'] is Map ? asMap(map['reply']) : map;
  }

  /// `DELETE /stories/:type/:id/replies/:replyId` — удалить свой комментарий.
  /// Ответы в ветке удаляются каскадом; возвращается число удалённых строк.
  Future<int> deleteStoryReply(String type, String storyId, String replyId) async {
    final map = asMap(await send(
      'DELETE',
      '/stories/$type/${Uri.encodeComponent(storyId)}/replies/${Uri.encodeComponent(replyId)}',
    ));
    final deleted = _intValue(map['deleted']);
    return deleted > 0 ? deleted : 1;
  }

  /// `GET /stories/shops/feed` (`fetchShopsFeed` из веб-версии).
  ///
  /// Возвращает страницу целиком: `stories`, `has_more`, `next_offset`.
  /// `viewerCity` — выбранный город зрителя: это не фильтр, а сигнал
  /// ранжирования «рядом со мной»; `city`/`categoryId` фильтруют по товару.
  Future<Map<String, dynamic>> fetchShopsFeedPage({
    String tab = 'foryou',
    String? city,
    String? categoryId,
    String? viewerCity,
    int offset = 0,
    int limit = 10,
  }) async {
    final json = asMap(await send('GET', '/stories/shops/feed', query: {
      'tab': tab,
      'city': city,
      'category_id': categoryId,
      'viewer_city': viewerCity,
      'offset': offset,
      'limit': limit,
    }));
    final stories = asList(json['stories']);
    final rawNext = json['next_offset'];
    final next = rawNext is num ? rawNext.toInt() : int.tryParse('${rawNext ?? ''}') ?? (offset + stories.length);
    return {
      'stories': stories,
      'has_more': json['has_more'] == true,
      'next_offset': next,
    };
  }

  /// Совместимая обёртка: только список шопсов.
  Future<List<Map<String, dynamic>>> fetchShopsFeed({String tab = 'foryou', String? city, String? categoryId, String? viewerCity}) async {
    final page = await fetchShopsFeedPage(tab: tab, city: city, categoryId: categoryId, viewerCity: viewerCity);
    return asList(page['stories']);
  }

  int _intValue(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  // ──────────────────────────────── Поддомен магазина ────────────────────────────────

  /// `GET /companies/by-user` — компании текущего пользователя (auth).
  /// `GET /companies/my` — компании, где пользователь владелец или участник
  /// с правами (can_manage_listings/products/stories, can_respond_reviews).
  Future<List<Map<String, dynamic>>> fetchUserCompanies() async =>
      asList(await send('GET', '/companies/my'));

  // ───────────────────────────── Кабинет компании ─────────────────────────────

  /// `GET /companies/:id/shop` — агрегированная витрина одним запросом:
  /// компания, категории, статистика, контакты и первая страница товаров.
  Future<Map<String, dynamic>> fetchCompanyShop(
    String companyId, {
    String? category,
    String? search,
    String? sort,
    int limit = 12,
    int offset = 0,
  }) async =>
      asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/shop', query: {
        'category': category,
        'search': search,
        'sort': sort,
        'limit': limit,
        'offset': offset,
      }));

  /// `GET /companies/:id/products?category=&search=&sort=&limit=&offset=`
  /// Возвращает `{listings, total}`.
  Future<Map<String, dynamic>> fetchCompanyProducts(
    String companyId, {
    String? category,
    String? search,
    String? sort,
    int limit = 50,
    int offset = 0,
  }) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/products', query: {
      'category': category,
      'search': search,
      'sort': sort,
      'limit': limit,
      'offset': offset,
    }));
    final listings = asList(map['listings']);
    final rawTotal = map['total'];
    final total = rawTotal is num ? rawTotal.toInt() : int.tryParse('${rawTotal ?? ''}') ?? listings.length;
    return {'listings': listings, 'total': total};
  }

  /// `GET /listings/company/:companyId` — активные объявления компании
  /// (без товаров витрины).
  Future<List<Map<String, dynamic>>> fetchCompanyListings(String companyId) async {
    final json = await send('GET', '/listings/company/${Uri.encodeComponent(companyId)}');
    if (json is Map && json['listings'] is List) return asList(json['listings']);
    return asList(json);
  }

  /// `GET /companies/:id/categories` — внутренние категории витрины.
  /// Владелец/модератор с правом «Товары» может запросить и неактивные (`all=true`).
  Future<List<Map<String, dynamic>>> fetchCompanyCategories(String companyId, {bool includeInactive = false}) async {
    final map = asMap(await send(
      'GET',
      '/companies/${Uri.encodeComponent(companyId)}/categories',
      query: {if (includeInactive) 'all': 'true'},
    ));
    return map['categories'] is List ? asList(map['categories']) : asList(map);
  }

  /// `GET /companies/:id/subscribers/count`.
  Future<int> fetchCompanySubscriberCount(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/subscribers/count'));
    final raw = map['count'];
    return raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;
  }

  /// `GET /companies/:id/verification` — статус верификации; владельцу и
  /// модератору сервер дополнительно отдаёт последнюю заявку.
  Future<Map<String, dynamic>> fetchCompanyVerification(String companyId) async =>
      asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/verification'));

  /// `GET /companies/:id/activity` — лента активности компании (для участников).
  Future<List<Map<String, dynamic>>> fetchCompanyActivity(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/activity'));
    return asList(map['events']);
  }

  /// `GET /companies/:id/members` — участники компании (owner/admin).
  Future<List<Map<String, dynamic>>> fetchCompanyMembers(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/members'));
    return asList(map['members']);
  }

  /// `PATCH /companies/:id/members/:memberId` — роль и флаги прав модератора.
  Future<Map<String, dynamic>> updateCompanyMember(String companyId, String memberId, Map<String, dynamic> payload) async {
    final map = asMap(await send(
      'PATCH',
      '/companies/${Uri.encodeComponent(companyId)}/members/${Uri.encodeComponent(memberId)}',
      body: payload,
    ));
    return map['member'] is Map ? asMap(map['member']) : map;
  }

  /// `DELETE /companies/:id/members/:memberId`.
  Future<void> removeCompanyMember(String companyId, String memberId) async {
    await send('DELETE', '/companies/${Uri.encodeComponent(companyId)}/members/${Uri.encodeComponent(memberId)}');
  }

  /// `GET /companies/:id/invites` — приглашения компании (owner).
  Future<List<Map<String, dynamic>>> fetchCompanyInvites(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/invites'));
    return asList(map['invites']);
  }

  /// `POST /companies/:id/invites` — приглашение по email (owner).
  Future<Map<String, dynamic>> inviteCompanyMember(String companyId, {required String email, String role = 'moderator'}) async =>
      asMap(await send('POST', '/companies/${Uri.encodeComponent(companyId)}/invites', body: {
        'email': email.trim(),
        'role': role,
      }));

  /// `DELETE /companies/:id/invites/:inviteId`.
  Future<void> revokeCompanyInvite(String companyId, String inviteId) async {
    await send('DELETE', '/companies/${Uri.encodeComponent(companyId)}/invites/${Uri.encodeComponent(inviteId)}');
  }

  /// `GET /services/analytics/:companyId?period=week|month|quarter` —
  /// аналитика компании (нужна активная услуга «Аналитика»).
  Future<Map<String, dynamic>> fetchCompanyAnalytics(String companyId, {String period = 'month'}) async =>
      asMap(await send('GET', '/services/analytics/${Uri.encodeComponent(companyId)}', query: {'period': period}));

  /// `GET /companies/:id/paid-services` — активные и ожидающие услуги (owner).
  Future<List<Map<String, dynamic>>> fetchCompanyPaidServices(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/paid-services'));
    return asList(map['orders']);
  }

  /// `GET /companies/:companyId/posts` — посты компании.
  Future<List<Map<String, dynamic>>> fetchCompanyPosts(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/posts'));
    return asList(map['posts']);
  }

  /// `POST /companies/:companyId/posts` — создать пост (владелец или
  /// модератор с `can_manage_stories`).
  Future<Map<String, dynamic>> createCompanyPost(String companyId, Map<String, dynamic> payload) async {
    final map = asMap(await send('POST', '/companies/${Uri.encodeComponent(companyId)}/posts', body: payload));
    return map['post'] is Map ? asMap(map['post']) : map;
  }

  /// `PATCH /companies/:companyId/posts/:postId` — изменить пост.
  Future<Map<String, dynamic>> updateCompanyPost(String companyId, String postId, Map<String, dynamic> payload) async {
    final map = asMap(await send(
      'PATCH',
      '/companies/${Uri.encodeComponent(companyId)}/posts/${Uri.encodeComponent(postId)}',
      body: payload,
    ));
    return map['post'] is Map ? asMap(map['post']) : map;
  }

  /// `PATCH /companies/:companyId/posts/:postId/pin` — закрепить/открепить.
  Future<Map<String, dynamic>> toggleCompanyPostPin(String companyId, String postId) async {
    final map = asMap(await send(
      'PATCH',
      '/companies/${Uri.encodeComponent(companyId)}/posts/${Uri.encodeComponent(postId)}/pin',
    ));
    return map['post'] is Map ? asMap(map['post']) : map;
  }

  /// `DELETE /companies/:companyId/posts/:postId`.
  Future<void> deleteCompanyPost(String companyId, String postId) async {
    await send('DELETE', '/companies/${Uri.encodeComponent(companyId)}/posts/${Uri.encodeComponent(postId)}');
  }

  /// `GET /companies/:companyId/stories` — активные шопсы компании.
  Future<List<Map<String, dynamic>>> fetchCompanyStories(String companyId) async {
    final map = asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/stories'));
    return asList(map['stories']);
  }

  /// `POST /companies/:companyId/stories` — опубликовать шопс магазина.
  ///
  /// Сервер принимает только видео (URL с видео-расширением), сам ставит
  /// срок жизни 24 часа и цену первых 3 шопсов в месяц бесплатно.
  /// Возвращает `{story, balance, charged, free_remaining}`.
  Future<Map<String, dynamic>> createCompanyStory(String companyId, Map<String, dynamic> payload) async =>
      asMap(await send('POST', '/companies/${Uri.encodeComponent(companyId)}/stories', body: payload));

  /// `DELETE /stories/:id` — удалить шопс магазина (владелец/модератор).
  /// Вместе с шопсом сервер удаляет созданный вместе с ним товар.
  Future<void> deleteCompanyStory(String storyId) async {
    await send('DELETE', '/stories/${Uri.encodeComponent(storyId)}');
  }

  /// `PATCH /companies/:companyId/stories/:storyId/availability` —
  /// пометка «Нет в наличии» у товара под шопсом.
  Future<Map<String, dynamic>> setCompanyStoryAvailability(String companyId, String storyId, bool outOfStock) async {
    final map = asMap(await send(
      'PATCH',
      '/companies/${Uri.encodeComponent(companyId)}/stories/${Uri.encodeComponent(storyId)}/availability',
      body: {'is_out_of_stock': outOfStock},
    ));
    return map['story'] is Map ? asMap(map['story']) : map;
  }

  Future<Map<String, dynamic>> checkShopDomain(String name) async =>
      asMap(await send('GET', '/services/domain/check', query: {'name': name}));

  Future<Map<String, dynamic>> buyShopDomain({required String name, required String mode, required String companyId}) async =>
      asMap(await send('POST', '/services/domain/buy', body: {'name': name, 'mode': mode, 'company_id': companyId}));

  // ──────────────────────────────── Платные услуги ────────────────────────────────

  /// Коды услуг, которые не показываем в приложении (свой домен магазина убран).
  static const _hiddenServiceCodes = {'co_domain_rent', 'co_domain_buy'};

  /// `GET /services` — каталог платных услуг (без услуг своего домена).
  Future<List<Map<String, dynamic>>> fetchServices() async {
    final json = await send('GET', '/services');
    final list = json is Map && json['services'] is List ? asList(json['services']) : asList(json);
    return list.where((s) => !_hiddenServiceCodes.contains('${s['code'] ?? ''}')).toList();
  }

  /// `POST /services/buy` — покупка услуги физлица с баланса.
  Future<Map<String, dynamic>> buyService(String serviceId, {String? listingId}) async {
    return asMap(await send('POST', '/services/buy', body: {
      'service_id': serviceId,
      'listing_id': listingId,
    }));
  }

  /// `POST /services/buy-company` — покупка услуги/пакета для компании с баланса.
  Future<Map<String, dynamic>> buyCompanyService(String serviceId, String companyId, {String? listingId, String? seoSlug}) async {
    return asMap(await send('POST', '/services/buy-company', body: {
      'service_id': serviceId,
      'company_id': companyId,
      if (listingId != null) 'listing_id': listingId,
      if (seoSlug != null && seoSlug.isNotEmpty) 'seo_slug': seoSlug,
    }));
  }

  /// `GET /services/company/:companyId` — активные услуги компании и пакет.
  Future<Map<String, dynamic>> fetchCompanyServices(String companyId) async =>
      asMap(await send('GET', '/services/company/${Uri.encodeComponent(companyId)}'));

  // ──────────────────────────────── AI-помощник ────────────────────────────────

  /// `GET /companies/:id/ai-bot` — настройки, подписка и статистика.
  Future<Map<String, dynamic>> fetchAiBot(String companyId) async =>
      asMap(await send('GET', '/companies/${Uri.encodeComponent(companyId)}/ai-bot'));

  /// `PATCH /companies/:id/ai-bot` — сохранить настройки (только владелец).
  Future<Map<String, dynamic>> saveAiBot(String companyId, Map<String, dynamic> payload) async {
    final map = asMap(await send('PATCH', '/companies/${Uri.encodeComponent(companyId)}/ai-bot', body: payload));
    return map['bot'] is Map ? asMap(map['bot']) : map;
  }

  /// `POST /companies/:id/ai-bot/test` — пробный ответ модели (до 10/час).
  Future<String> testAiBot(String companyId, String message) async {
    final map = asMap(await send('POST', '/companies/${Uri.encodeComponent(companyId)}/ai-bot/test', body: {'message': message}));
    return '${map['reply'] ?? ''}';
  }

  // ──────────────────────────────── Кошелёк и промокоды ────────────────────────────────

  /// `POST /promos/apply` — применение промокода.
  Future<Map<String, dynamic>> applyPromo(String code) async =>
      asMap(await send('POST', '/promos/apply', body: {'code': code}));

  /// `POST /payments/topup` — создание платежа на пополнение кошелька.
  ///
  /// 502/503 от nginx означают, что запрос не дошёл до API (например, сервис
  /// перезапускается), поэтому такой запрос безопасно повторить. Таймаут
  /// больше серверного ожидания Т-Банка (15 с), чтобы не оборвать уже
  /// создаваемый платёж.
  Future<Map<String, dynamic>> topUpWallet(double amount, {String provider = 'tbank', String currency = 'RUB'}) async {
    const retryDelays = [
      Duration(milliseconds: 600),
      Duration(milliseconds: 1000),
      Duration(milliseconds: 1600),
    ];
    for (var attempt = 0; ; attempt++) {
      try {
        return asMap(await send(
          'POST',
          '/payments/topup',
          body: {'provider': provider, 'amount': amount, 'currency': currency},
          timeout: const Duration(seconds: 25),
        ));
      } on ApiException catch (e) {
        final transient = e.statusCode == 502 || e.statusCode == 503;
        if (!transient) rethrow;
        if (attempt >= retryDelays.length) {
          throw ApiException(
            'Платёжный сервис временно недоступен. Попробуйте ещё раз через несколько секунд.',
            statusCode: e.statusCode,
          );
        }
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  /// `GET /payments/providers` — доступные платёжные системы.
  Future<List<Map<String, dynamic>>> fetchPaymentProviders() async {
    final json = await send('GET', '/payments/providers');
    if (json is Map && json['providers'] is List) return asList(json['providers']);
    return asList(json);
  }

  // ────────────────────────── Личные шопсы (сторис) ──────────────────────────

  Future<List<Map<String, dynamic>>> fetchUserStories() async {
    final json = await send('GET', '/stories/users');
    if (json is Map && json['stories'] is List) return asList(json['stories']);
    return asList(json);
  }

  Future<Map<String, dynamic>> createUserStory(Map<String, dynamic> payload) async {
    final json = await send('POST', '/stories/users', body: payload);
    final map = asMap(json);
    if (map['story'] is Map) return asMap(map['story']);
    return map;
  }

  Future<void> deleteUserStory(String id) async {
    await send('DELETE', '/stories/users/${Uri.encodeComponent(id)}');
  }

  Future<Map<String, dynamic>> extendUserStory(String id) async {
    return asMap(await send('POST', '/stories/users/${Uri.encodeComponent(id)}/extend', body: const {}));
  }

  Future<List<Map<String, dynamic>>> fetchMyServices() async {
    final json = await send('GET', '/services/my');
    if (json is Map && json['orders'] is List) return asList(json['orders']);
    return asList(json);
  }

  Future<Map<String, dynamic>> fetchStoryQuota() async => asMap(await send('GET', '/stories/quota'));

  // ──────────────────────────────── Кошелёк ────────────────────────────────

  /// Кошелёк: баланс из `/auth/me` (профиль) + операции из `/payments/transactions`.
  /// Отдельного маршрута `/wallet` на сервере нет.
  Future<Map<String, dynamic>> fetchWallet() async {
    final me = asMap(await send('GET', '/auth/me'));
    final user = me['user'] is Map ? asMap(me['user']) : me;
    List<Map<String, dynamic>> transactions = const [];
    try {
      transactions = asList(await send('GET', '/payments/transactions'));
    } catch (_) {
      // История операций не критична для баланса.
    }
    return {
      ...user,
      'balance': user['balance'] ?? user['wallet_balance'],
      'transactions': transactions,
    };
  }

  Future<void> patchProfile(Map<String, dynamic> payload) async {
    await send('PATCH', '/profiles/me', body: payload);
  }

  // ──────────────────────────────── MAX ────────────────────────────────

  /// `POST /max/auth/init` — сессия входа через MAX-бота.
  Future<Map<String, dynamic>> maxAuthInit({String platform = 'android'}) async =>
      asMap(await send('POST', '/max/auth/init', body: {'platform': platform}));

  /// `GET /max/auth/status/:id` — статус сессии (опрос).
  Future<Map<String, dynamic>> maxAuthStatus(String id) async =>
      asMap(await send('GET', '/max/auth/status/${Uri.encodeComponent(id)}'));

  /// `POST /max/auth/complete` — завершение входа и выдача сессии OkiOk.
  Future<Map<String, dynamic>> maxAuthComplete(String id, String token) async =>
      asMap(await send('POST', '/max/auth/complete', body: {'id': id, 'token': token}));

  /// `POST /max/auth/link/init` — привязка MAX к текущему аккаунту.
  Future<Map<String, dynamic>> maxAuthLinkInit({String platform = 'android'}) async =>
      asMap(await send('POST', '/max/auth/link/init', body: {'platform': platform}));

  /// `DELETE /max/auth/link` — отвязка MAX.
  Future<void> maxAuthUnlink() async {
    await send('DELETE', '/max/auth/link');
  }

  /// `GET /max/link-status` — привязан ли MAX к аккаунту.
  Future<Map<String, dynamic>> maxLinkStatus() async => asMap(await send('GET', '/max/link-status'));

  // ──────────────────────────────── Уведомления ────────────────────────────────

  Future<Map<String, dynamic>> fetchNotificationSettings() async {
    final map = asMap(await send('GET', '/notifications/settings'));
    return map['settings'] is Map ? asMap(map['settings']) : map;
  }

  Future<Map<String, dynamic>> updateNotificationSettings(Map<String, bool> settings) async {
    final map = asMap(await send('PUT', '/notifications/settings', body: settings));
    return map['settings'] is Map ? asMap(map['settings']) : map;
  }

  /// `GET /export/:type` (CSV) — выгрузка объявлений или сделок.
  Future<String> downloadExport(String type) async {
    final uri = _uri('/export/$type');
    final res = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(_defaultError(res.statusCode), statusCode: res.statusCode);
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  // ─────────────────────────────── Жалобы ───────────────────────────────

  /// `POST /complaints` (`createComplaint` из веб-версии).
  Future<Map<String, dynamic>> createComplaint({
    required String targetType,
    required String targetId,
    required String reason,
    String? details,
  }) async {
    final payload = <String, dynamic>{
      'target_type': targetType,
      'reason': reason,
      if (details != null && details.isNotEmpty) 'details': details,
    };
    if (targetType == 'listing') payload['listing_id'] = targetId;
    if (targetType == 'user') payload['target_user_id'] = targetId;
    if (targetType == 'store') payload['store_id'] = targetId;
    if (targetType == 'story') payload['story_id'] = targetId;
    if (targetType == 'story_reply') payload['story_reply_id'] = targetId;
    if (targetType == 'review') payload['review_id'] = targetId;
    if (targetType == 'message') payload['message_id'] = targetId;
    if (targetType == 'conversation') payload['conversation_id'] = targetId;
    return asMap(await send('POST', '/complaints', body: payload));
  }

  // ─────────────────────────────── Загрузка файлов ───────────────────────────────

  /// `POST /upload` (multipart, поле `file`) — как `uploadFile` из `src/lib/api.ts`.
  /// Возвращает абсолютный URL загруженного файла.
  Future<String> uploadFile({
    required List<int> bytes,
    required String filename,
    String? mimeType,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final request = http.MultipartRequest('POST', _uri('/upload'));
    // Content-Type выставляет сам MultipartRequest (multipart/form-data с boundary).
    request.headers.addAll({for (final e in _headers.entries) if (e.key.toLowerCase() != 'content-type') e.key: e.value});
    request.files.add(http.MultipartFile.fromBytes(
      'file',
      bytes,
      filename: filename.isEmpty ? 'file' : filename,
      contentType: mimeType == null || mimeType.isEmpty ? null : http.MediaType.parse(mimeType),
    ));
    try {
      final streamed = await _http.send(request).timeout(timeout);
      final res = await http.Response.fromStream(streamed).timeout(timeout);
      final data = await _decode(res);
      dynamic raw;
      if (data is Map) {
        raw = data['url'] ?? data['path'] ?? data['file_url'];
        if (raw == null && data['file'] is Map) raw = (data['file'] as Map)['url'];
      }
      final url = raw?.toString().trim() ?? '';
      if (url.isEmpty) throw ApiException('Сервер не вернул ссылку на загруженный файл.');
      if (RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) return url;
      final base = baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
      return '$base${url.startsWith('/') ? '' : '/'}$url';
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('Сервер не отвечает. Проверьте подключение к интернету.');
    } on SocketException {
      throw ApiException('Нет подключения к интернету.');
    } on http.ClientException catch (e) {
      throw ApiException('Ошибка сети: ${e.message}');
    } on FormatException {
      throw ApiException('Некорректный тип файла.');
    }
  }

  // ──────────────────────────────── Админка ────────────────────────────────

  Map<String, dynamic> _pagedList(Map<String, dynamic> map, String key) {
    final items = asList(map[key]);
    final raw = map['total'];
    final total = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? items.length;
    return {key: items, 'total': total};
  }

  Map<String, dynamic> _pagedRequests(Map<String, dynamic> map) {
    final items = asList(map['requests']);
    final rawTotal = map['total'];
    final total = rawTotal is num ? rawTotal.toInt() : int.tryParse('${rawTotal ?? ''}') ?? items.length;
    final rawPages = map['pages'];
    final pages = rawPages is num ? rawPages.toInt() : int.tryParse('${rawPages ?? ''}') ?? 0;
    final rawPage = map['page'];
    final page = rawPage is num ? rawPage.toInt() : int.tryParse('${rawPage ?? ''}') ?? 1;
    return {'requests': items, 'total': total, 'pages': pages, 'page': page};
  }

  /// `GET /admin/dashboard` — сводные счётчики.
  Future<Map<String, dynamic>> fetchAdminDashboard() async {
    final map = asMap(await send('GET', '/admin/dashboard'));
    return map['dashboard'] is Map ? asMap(map['dashboard']) : map;
  }

  /// `GET /admin/stats` — расширенная статистика и очереди.
  Future<Map<String, dynamic>> fetchAdminStats() async => asMap(await send('GET', '/admin/stats'));

  /// `GET /admin/users?q=&role=&limit=&offset=` — пользователи + total.
  Future<Map<String, dynamic>> fetchAdminUsers({
    String? q,
    String? role,
    bool? blocked,
    int limit = 50,
    int offset = 0,
  }) async {
    final map = asMap(await send('GET', '/admin/users', query: {
      'q': q,
      'role': role,
      'blocked': blocked == null ? null : (blocked ? 'true' : 'false'),
      'limit': limit,
      'offset': offset,
    }));
    return _pagedList(map, 'users');
  }

  /// `PATCH /admin/users/:id` — роль / блокировка / подтверждения.
  Future<Map<String, dynamic>> updateAdminUser(String id, Map<String, dynamic> payload) async {
    final map = asMap(await send('PATCH', '/admin/users/${Uri.encodeComponent(id)}', body: payload));
    return map['user'] is Map ? asMap(map['user']) : map;
  }

  /// `POST /admin/users/:id/block` — заблокировать/разблокировать.
  Future<Map<String, dynamic>> blockAdminUser(String id, bool blocked) async {
    final map = asMap(await send('POST', '/admin/users/${Uri.encodeComponent(id)}/block', body: {'blocked': blocked}));
    return map['user'] is Map ? asMap(map['user']) : map;
  }

  /// `GET /admin/listings?status=&q=&limit=&offset=` — все объявления и товары шопов.
  Future<Map<String, dynamic>> fetchAdminListings({
    String? status,
    String? q,
    int limit = 50,
    int offset = 0,
  }) async {
    final map = asMap(await send('GET', '/admin/listings', query: {
      'status': status,
      'q': q,
      'limit': limit,
      'offset': offset,
    }));
    return _pagedList(map, 'listings');
  }

  /// `PATCH /admin/listings/:id` — смена статуса (для rejected нужна причина).
  Future<Map<String, dynamic>> updateAdminListing(String id, {required String status, String? reason}) async {
    final map = asMap(await send('PATCH', '/admin/listings/${Uri.encodeComponent(id)}', body: {
      'status': status,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    }));
    return map['listing'] is Map ? asMap(map['listing']) : map;
  }

  Future<void> deleteAdminListing(String id) async {
    await send('DELETE', '/admin/listings/${Uri.encodeComponent(id)}');
  }

  Future<Map<String, dynamic>> featureAdminListing(String id) async {
    final map = asMap(await send('POST', '/admin/listings/${Uri.encodeComponent(id)}/feature', body: const {}));
    return map['listing'] is Map ? asMap(map['listing']) : map;
  }

  /// `GET /admin/companies?status=&q=&limit=&offset=` — компании + total.
  Future<Map<String, dynamic>> fetchAdminCompanies({
    String? status,
    String? q,
    int limit = 50,
    int offset = 0,
  }) async {
    final map = asMap(await send('GET', '/admin/companies', query: {
      'status': status,
      'q': q,
      'limit': limit,
      'offset': offset,
    }));
    return _pagedList(map, 'companies');
  }

  /// `GET /admin/companies/pending` — компании на модерации.
  Future<List<Map<String, dynamic>>> fetchAdminPendingCompanies() async {
    final map = asMap(await send('GET', '/admin/companies/pending'));
    return asList(map['companies']);
  }

  /// `PATCH /admin/companies/:id` — модерация/реквизиты компании.
  Future<Map<String, dynamic>> updateAdminCompany(String id, Map<String, dynamic> payload) async {
    final map = asMap(await send('PATCH', '/admin/companies/${Uri.encodeComponent(id)}', body: payload));
    return map['company'] is Map ? asMap(map['company']) : map;
  }

  Future<void> deleteAdminCompany(String id) async {
    await send('DELETE', '/admin/companies/${Uri.encodeComponent(id)}');
  }

  // Верификация компаний
  Future<Map<String, dynamic>> fetchAdminVerificationPending({int page = 1, int limit = 20}) async =>
      _pagedRequests(asMap(await send('GET', '/admin/companies/verification/pending', query: {'page': page, 'limit': limit})));

  Future<Map<String, dynamic>> fetchAdminVerificationHistory({int page = 1, int limit = 20, String? status}) async =>
      _pagedRequests(asMap(await send('GET', '/admin/companies/verification/history', query: {'page': page, 'limit': limit, 'status': status})));

  Future<Map<String, dynamic>> fetchAdminVerificationDetail(String companyId) async {
    final map = asMap(await send('GET', '/admin/companies/verification/${Uri.encodeComponent(companyId)}'));
    return {'company': asMap(map['company']), 'requests': asList(map['requests'])};
  }

  Future<Map<String, dynamic>> approveAdminVerification(String companyId) async =>
      asMap(await send('POST', '/admin/companies/verification/${Uri.encodeComponent(companyId)}/approve', body: const {}));

  Future<Map<String, dynamic>> rejectAdminVerification(String companyId, String reason) async =>
      asMap(await send('POST', '/admin/companies/verification/${Uri.encodeComponent(companyId)}/reject', body: {'reason': reason}));

  // Домены магазинов
  Future<Map<String, dynamic>> fetchAdminDomainsPending({int page = 1, int limit = 20, String? q}) async =>
      _pagedRequests(asMap(await send('GET', '/admin/domains/pending', query: {'page': page, 'limit': limit, 'q': q})));

  Future<Map<String, dynamic>> fetchAdminDomainsHistory({int page = 1, int limit = 20, String? status, String? q}) async =>
      _pagedRequests(asMap(await send('GET', '/admin/domains/history', query: {'page': page, 'limit': limit, 'status': status, 'q': q})));

  Future<Map<String, dynamic>> fetchAdminDomainDetail(String id) async =>
      asMap(await send('GET', '/admin/domains/${Uri.encodeComponent(id)}'));

  Future<Map<String, dynamic>> approveAdminDomain(String id) async =>
      asMap(await send('POST', '/admin/domains/${Uri.encodeComponent(id)}/approve', body: const {}));

  Future<Map<String, dynamic>> rejectAdminDomain(String id, String reason) async =>
      asMap(await send('POST', '/admin/domains/${Uri.encodeComponent(id)}/reject', body: {'reason': reason}));

  // Жалобы и отзывы
  Future<List<Map<String, dynamic>>> fetchAdminComplaints({String? status}) async {
    final map = asMap(await send('GET', '/admin/complaints', query: {'status': status, 'limit': 200}));
    return asList(map['complaints']);
  }

  Future<Map<String, dynamic>> resolveAdminComplaint(String id, {required String action, String? moderatorComment}) async =>
      asMap(await send('POST', '/admin/complaints/${Uri.encodeComponent(id)}/resolve', body: {
        'action': action,
        if (moderatorComment != null && moderatorComment.trim().isNotEmpty) 'moderator_comment': moderatorComment.trim(),
      }));

  Future<List<Map<String, dynamic>>> fetchAdminReviewComplaints({String? status}) async {
    final map = asMap(await send('GET', '/admin/review-complaints', query: {'status': status, 'limit': 200}));
    return asList(map['complaints']);
  }

  Future<Map<String, dynamic>> resolveAdminReviewComplaint(String id, {required String decision, String? moderationReason}) async =>
      asMap(await send('POST', '/admin/review-complaints/${Uri.encodeComponent(id)}/resolve', body: {
        'decision': decision,
        if (moderationReason != null && moderationReason.trim().isNotEmpty) 'moderation_reason': moderationReason.trim(),
      }));

  Future<List<Map<String, dynamic>>> fetchAdminReviews({String? type, String? status, int limit = 50, int offset = 0}) async {
    final map = asMap(await send('GET', '/admin/reviews', query: {
      'type': type,
      'status': status,
      'limit': limit,
      'offset': offset,
    }));
    return asList(map['reviews']);
  }

  // Поддержка (доступно админу/оператору; в приложении — админ)
  Future<List<Map<String, dynamic>>> fetchAdminSupportTickets({String? status}) async {
    final json = await send('GET', '/conversations/support', query: {'status': status, 'limit': 200});
    if (json is Map && json['conversations'] is List) return asList(json['conversations']);
    return asList(json);
  }

  Future<Map<String, dynamic>> setSupportTicketStatus(String id, String status) async {
    final map = asMap(await send('PATCH', '/conversations/${Uri.encodeComponent(id)}/status', body: {'ticket_status': status}));
    return map['conversation'] is Map ? asMap(map['conversation']) : map;
  }

  Future<Map<String, dynamic>> setSupportTicketPriority(String id, String priority) async {
    final map = asMap(await send('PATCH', '/conversations/support/${Uri.encodeComponent(id)}/priority', body: {'priority': priority}));
    return map['conversation'] is Map ? asMap(map['conversation']) : map;
  }

  // Шопсы (сторис пользователей) — админский режим include_all
  Future<Map<String, dynamic>> fetchAdminStories({String? search, int limit = 20, int offset = 0}) async {
    final map = asMap(await send('GET', '/stories/users', query: {
      'include_all': 'true',
      'search': search,
      'limit': limit,
      'offset': offset,
    }));
    final stories = asList(map['stories']);
    final rawNext = map['next_offset'];
    final nextOffset = rawNext is num ? rawNext.toInt() : int.tryParse('${rawNext ?? ''}') ?? (offset + stories.length);
    return {'stories': stories, 'has_more': map['has_more'] == true, 'next_offset': nextOffset};
  }

  Future<void> deleteAdminStory(String id) async {
    await send('DELETE', '/stories/users/${Uri.encodeComponent(id)}');
  }

  /// `POST /conversations/support` (multipart: `subject`, `body`) — создание
  /// обращения в поддержку, как `createSupportTicket` из веб-версии.
  Future<Map<String, dynamic>> createSupportTicket({required String subject, required String body}) async {
    final request = http.MultipartRequest('POST', _uri('/conversations/support'));
    request.headers.addAll({for (final e in _headers.entries) if (e.key.toLowerCase() != 'content-type') e.key: e.value});
    request.fields['subject'] = subject;
    request.fields['body'] = body;
    try {
      final streamed = await _http.send(request).timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 30));
      return asMap(_decode(res));
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('Сервер не отвечает. Проверьте подключение к интернету.');
    } on SocketException {
      throw ApiException('Нет подключения к интернету.');
    } on http.ClientException catch (e) {
      throw ApiException('Ошибка сети: ${e.message}');
    }
  }

  // ───────────────────────── Подписки на поиск ─────────────────────────

  Future<List<Map<String, dynamic>>> fetchSavedSearches() async {
    final map = asMap(await send('GET', '/saved-searches'));
    return asList(map['searches']);
  }

  Future<Map<String, dynamic>> createSavedSearch({
    required String title,
    required Map<String, dynamic> params,
    bool notify = true,
  }) async {
    final map = asMap(await send('POST', '/saved-searches', body: {
      'title': title,
      'params': params,
      'notify': notify,
    }));
    return asMap(map['search']);
  }

  Future<Map<String, dynamic>> updateSavedSearch(String id, {bool? notify, String? title}) async {
    final map = asMap(await send('PATCH', '/saved-searches/${Uri.encodeComponent(id)}', body: {
      if (notify != null) 'notify': notify,
      if (title != null) 'title': title,
    }));
    return asMap(map['search']);
  }

  Future<void> deleteSavedSearch(String id) async {
    await send('DELETE', '/saved-searches/${Uri.encodeComponent(id)}');
  }

  // ─────────────────────────────── ИИ ───────────────────────────────

  Future<Map<String, dynamic>> generateListingText({
    required String title,
    required String description,
    String? categoryName,
  }) async =>
      asMap(await send('POST', '/ai/listing-text', body: {
        'title': title,
        'description': description,
        if (categoryName != null && categoryName.isNotEmpty) 'categoryName': categoryName,
      }));

  Future<List<Map<String, dynamic>>> suggestCategory({
    required String title,
    required String description,
  }) async {
    final map = asMap(await send('POST', '/ai/suggest-category', body: {
      'title': title,
      'description': description,
    }));
    return asList(map['suggestions']);
  }

  // ──────────────────────── Удаление аккаунта ────────────────────────

  Future<String?> requestAccountDeletion() async {
    final map = asMap(await send('POST', '/profiles/me/delete-request'));
    return map['deletion_requested_at']?.toString();
  }

  Future<void> cancelAccountDeletion() async {
    await send('POST', '/profiles/me/delete-cancel');
  }

  // ─────────────────── История изменений объявления ───────────────────

  Future<List<Map<String, dynamic>>> fetchListingChanges(String id) async {
    final map = asMap(await send('GET', '/listings/${Uri.encodeComponent(id)}/changes'));
    return asList(map['changes']);
  }

  // ────────────────────────── Матрица тарифов ──────────────────────────

  Future<Map<String, dynamic>> fetchPackageMatrix() async =>
      asMap(await send('GET', '/services/packages/matrix'));
}
