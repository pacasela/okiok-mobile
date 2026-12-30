import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/formatters.dart';
import '../data/api_client.dart';

/// Рекламная кампания слота (`GET /api/ads/active`).
class AdCampaign {
  const AdCampaign({
    required this.id,
    required this.slotId,
    this.name = '',
    this.title = '',
    this.description = '',
    this.ctaText = '',
    this.imageUrl = '',
    this.mobileImageUrl = '',
    this.targetUrl = '',
    this.devices = const [],
    this.regions = const [],
    this.priority = 0,
    this.autoRotate = false,
    this.rotationIntervalMs = 5000,
    this.maxImpressions,
    this.impressionCount = 0,
    this.startsAt,
    this.endsAt,
    this.isActive = true,
  });

  final String id;
  final String slotId;
  final String name;
  final String title;
  final String description;
  final String ctaText;
  final String imageUrl;
  final String mobileImageUrl;
  final String targetUrl;
  final List<String> devices;
  final List<String> regions;
  final int priority;
  final bool autoRotate;
  final int rotationIntervalMs;
  final int? maxImpressions;
  final int impressionCount;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool isActive;

  static List<String> _strList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => '$e'.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  factory AdCampaign.fromJson(Map<String, dynamic> j) {
    final maxImp = j['max_impressions'];
    return AdCampaign(
      id: '${j['id'] ?? ''}',
      slotId: '${j['slot_id'] ?? ''}',
      name: '${j['name'] ?? ''}',
      title: '${j['title'] ?? ''}',
      description: '${j['description'] ?? ''}',
      ctaText: '${j['cta_text'] ?? j['ctaText'] ?? ''}',
      imageUrl: '${j['image_url'] ?? j['imageUrl'] ?? ''}'.trim(),
      mobileImageUrl: '${j['mobile_image_url'] ?? j['mobileImageUrl'] ?? ''}'
          .trim(),
      targetUrl:
          '${j['target_url'] ?? j['targetUrl'] ?? j['url'] ?? j['link'] ?? ''}'
              .trim(),
      devices: _strList(j['devices']),
      regions: _strList(j['regions']),
      priority: asInt(j['priority']),
      autoRotate: asBool(j['auto_rotate'] ?? j['autoRotate']),
      rotationIntervalMs: asInt(
        j['rotation_interval_ms'] ?? j['rotationIntervalMs'],
        5000,
      ),
      maxImpressions: maxImp == null || '$maxImp'.isEmpty
          ? null
          : asInt(maxImp),
      impressionCount: asInt(j['impression_count'] ?? j['impressionCount']),
      startsAt: _parseDate(j['starts_at'] ?? j['startsAt']),
      endsAt: _parseDate(j['ends_at'] ?? j['endsAt']),
      isActive: j['is_active'] != false && j['isActive'] != false,
    );
  }

  /// Картинка для текущего типа устройства (как `pickImage` в вебе).
  String imageFor(String device) {
    if (device == 'mobile' && mobileImageUrl.isNotEmpty) return mobileImageUrl;
    return imageUrl.isNotEmpty ? imageUrl : mobileImageUrl;
  }

  bool isVisible({
    required String device,
    required String region,
    required DateTime now,
  }) {
    if (id.isEmpty || !isActive) return false;
    if (imageFor(device).isEmpty) return false;
    if (startsAt != null && now.isBefore(startsAt!)) return false;
    if (endsAt != null && now.isAfter(endsAt!)) return false;
    if (devices.isNotEmpty && !devices.contains(device.toLowerCase())) {
      return false;
    }
    if (region.isNotEmpty &&
        regions.isNotEmpty &&
        !regions.contains(region.toLowerCase())) {
      return false;
    }
    final max = maxImpressions;
    if (max != null && max > 0 && impressionCount >= max) return false;
    return true;
  }

  String get ctaOrDefault => ctaText.trim().isNotEmpty
      ? ctaText.trim()
      : (targetUrl.isNotEmpty ? 'Подробнее' : '');
}

/// Всплывающее рекламное уведомление (`GET /api/ads/popups`).
class AdPopup {
  const AdPopup({
    required this.id,
    this.title = '',
    this.body = '',
    this.imageUrl = '',
    this.ctaText = '',
    this.targetUrl = '',
    this.priority = 0,
    this.startAt,
    this.endAt,
    this.delaySeconds = 0,
    this.visibleSeconds = 8,
    this.logic = 'AND',
    this.conditions = const {},
    this.frequency = const {},
    this.devices = const [],
    this.regions = const [],
    this.isActive = true,
  });

  final String id;
  final String title;
  final String body;
  final String imageUrl;
  final String ctaText;
  final String targetUrl;
  final int priority;
  final DateTime? startAt;
  final DateTime? endAt;
  final int delaySeconds;
  final int visibleSeconds;
  final String logic;
  final Map<String, dynamic> conditions;
  final Map<String, dynamic> frequency;
  final List<String> devices;
  final List<String> regions;
  final bool isActive;

  static Map<String, dynamic> _jsonMap(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return const {};
  }

  factory AdPopup.fromJson(Map<String, dynamic> j) => AdPopup(
    id: '${j['id'] ?? ''}',
    title: '${j['title'] ?? ''}',
    body: '${j['body'] ?? j['description'] ?? ''}',
    imageUrl: '${j['image_url'] ?? j['imageUrl'] ?? ''}'.trim(),
    ctaText: '${j['cta_text'] ?? j['ctaText'] ?? ''}'.trim(),
    targetUrl:
        '${j['target_url'] ?? j['targetUrl'] ?? j['url'] ?? j['link'] ?? ''}'
            .trim(),
    priority: asInt(j['priority']),
    startAt: _parseDate(j['start_at'] ?? j['startAt']),
    endAt: _parseDate(j['end_at'] ?? j['endAt']),
    delaySeconds: asInt(j['delay_seconds'] ?? j['delaySeconds']),
    visibleSeconds: max(
      1,
      asInt(j['visible_seconds'] ?? j['visibleSeconds'], 8),
    ),
    logic: '${j['logic'] ?? 'AND'}'.toUpperCase() == 'OR' ? 'OR' : 'AND',
    conditions: _jsonMap(j['conditions']),
    frequency: _jsonMap(j['frequency']),
    devices: AdCampaign._strList(j['devices']),
    regions: AdCampaign._strList(j['regions']),
    isActive: j['is_active'] != false && j['isActive'] != false,
  );

  bool isVisible({
    required String device,
    required String region,
    required DateTime now,
  }) {
    if (id.isEmpty || !isActive) return false;
    if (startAt != null && now.isBefore(startAt!)) return false;
    if (endAt != null && now.isAfter(endAt!)) return false;
    if (devices.isNotEmpty && !devices.contains(device.toLowerCase())) {
      return false;
    }
    if (region.isNotEmpty &&
        regions.isNotEmpty &&
        !regions.contains(region.toLowerCase())) {
      return false;
    }
    return true;
  }
}

/// Продвигаемый магазин (`GET /api/ads/shops/promoted`).
class AdPromotion {
  const AdPromotion({
    required this.companyId,
    this.ownerUserId = '',
    this.badgeText = 'Продвигаемый магазин',
    this.priority = 0,
  });

  final String companyId;
  final String ownerUserId;
  final String badgeText;
  final int priority;

  factory AdPromotion.fromJson(Map<String, dynamic> j) {
    final company = j['company'] is Map
        ? Map<String, dynamic>.from(j['company'] as Map)
        : const <String, dynamic>{};
    return AdPromotion(
      companyId: '${j['company_id'] ?? j['companyId'] ?? company['id'] ?? ''}',
      ownerUserId:
          '${j['owner_user_id'] ?? j['ownerUserId'] ?? company['user_id'] ?? ''}',
      badgeText: '${j['badge_text'] ?? j['badgeText'] ?? ''}'.trim().isNotEmpty
          ? '${j['badge_text'] ?? j['badgeText']}'.trim()
          : 'Продвигаемый магазин',
      priority: asInt(j['priority']),
    );
  }
}

DateTime? _parseDate(dynamic raw) {
  if (raw == null) return null;
  final text = '$raw'.trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toLocal();
}

String _weekKey(DateTime date) {
  final d = DateTime.utc(date.year, date.month, date.day);
  final day = d.weekday == 7 ? 7 : d.weekday;
  final thursday = d.add(Duration(days: 4 - day));
  final yearStart = DateTime.utc(thursday.year, 1, 1);
  final week = ((thursday.difference(yearStart).inDays) / 7).floor() + 1;
  return '${thursday.year}-W$week';
}

/// Контроллер рекламного модуля `ads` (порт `modules/ads/public/frontend.js`).
///
/// Показывает рекламу только если в `/api/modules/active` реально есть модуль
/// `ads` и ответы `/api/ads/*` соответствуют его контракту. Stub-заглушка
/// выключенного модуля и ошибки сети никогда не приводят к показу рекламы.
class AdsController extends ChangeNotifier {
  AdsController(this.api);

  static const String moduleId = 'ads';

  final ApiClient api;
  SharedPreferences? _prefs;

  /// Приложение — мобильный клиент; на планшетах веб тоже отдаёт `tablet`,
  /// но мобильная вёрстка и `mobile_image_url` для нас приоритетны.
  String device = 'mobile';

  String _region = '';
  String get region => _region;

  bool _checked = false;
  bool _moduleEnabled = false;
  bool get moduleEnabled => _moduleEnabled;
  Future<bool>? _checkFuture;

  final Map<String, List<AdCampaign>> _slotCache = {};
  final Map<String, Future<List<AdCampaign>>> _slotInflight = {};

  List<AdPopup>? _popupsCache;
  String _popupsKey = '';

  List<AdPromotion> promotions = const [];
  bool _promotedLoaded = false;
  Future<void>? _promotedFuture;
  bool get promotedLoaded => _promotedLoaded;

  // ── Состояние сессии (аналог sessionStorage/localStorage веба) ──
  DateTime mountedAt = DateTime.now();
  DateTime routeChangedAt = DateTime.now();
  int pageViews = 0;
  int routeChanges = 0;
  final Set<String> _sections = <String>{};
  int get sectionVisits => _sections.length;
  int scrollPercent = 0;
  bool returningVisitor = false;
  int activeSeconds = 0;
  final Set<String> _popupSession = <String>{};
  String _fallbackSessionId = '';

  // ── Промо-магазины ──

  void attachPrefs(SharedPreferences prefs) {
    _prefs = prefs;
    final keys = prefs.getStringList('okiok_ad_sections') ?? const <String>[];
    _sections
      ..clear()
      ..addAll(keys);
    final wasVisited = prefs.getBool('okiok_ad_visited') ?? false;
    returningVisitor = wasVisited;
    // Отмечаем визит после чтения: при следующем запуске пользователь уже
    // «вернувшийся».
    unawaited(prefs.setBool('okiok_ad_visited', true));
    pageViews = (prefs.getInt('okiok_ad_page_views') ?? 0) + 1;
    unawaited(prefs.setInt('okiok_ad_page_views', pageViews));
    activeSeconds = prefs.getInt('okiok_ad_active_seconds') ?? 0;
    mountedAt = DateTime.now();
    routeChangedAt = mountedAt;
    _recordSection('/');
  }

  String get sessionId {
    final prefs = _prefs;
    if (prefs == null) {
      if (_fallbackSessionId.isEmpty) _fallbackSessionId = _uuid();
      return _fallbackSessionId;
    }
    var id = prefs.getString('okiok_ad_session');
    if (id == null || id.length < 8) {
      id = _uuid();
      unawaited(prefs.setString('okiok_ad_session', id));
    }
    return id;
  }

  static String _uuid() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void _recordSection(String path) {
    final clean = path.split('?').first;
    final first = clean.split('/').where((s) => s.isNotEmpty).toList();
    final section = first.isEmpty ? 'home' : first.first;
    if (_sections.add(section)) {
      unawaited(_prefs?.setStringList('okiok_ad_sections', _sections.toList()));
    }
  }

  /// Навигация по приложению: счётчики условий показа попапов и сброс
  /// таймера «секунд с последней смены экрана».
  void onRouteChanged(String? routeName) {
    routeChangedAt = DateTime.now();
    routeChanges += 1;
    _recordSection((routeName ?? '/').replaceFirst(RegExp(r'^#'), ''));
  }

  void setScrollPercent(int percent) {
    scrollPercent = percent.clamp(0, 100);
  }

  void tickActive({bool visible = true}) {
    if (!visible) return;
    activeSeconds += 1;
    // Пишем на диск не каждый тик, чтобы не нагружать хранилище.
    if (activeSeconds % 5 == 0) {
      unawaited(_prefs?.setInt('okiok_ad_active_seconds', activeSeconds));
    }
  }

  void updateRegion(String city) {
    final next = city.trim();
    if (next == _region) return;
    _region = next;
    _slotCache.clear();
    _slotInflight.clear();
    _popupsCache = null;
    _popupsKey = '';
    notifyListeners();
  }

  // ── Модуль ──

  /// Проверяет `/api/modules/active`. `force` — при обновлении главной.
  Future<bool> checkModule({bool force = false}) {
    if (_checked && !force) return Future.value(_moduleEnabled);
    if (_checkFuture != null) return _checkFuture!;
    final fut = () async {
      var enabled = false;
      try {
        final modules = await api.fetchActiveModules();
        enabled = modules.any((m) => '${m['id'] ?? ''}' == moduleId);
      } catch (_) {
        enabled = false;
      }
      _checked = true;
      _moduleEnabled = enabled;
      _checkFuture = null;
      if (enabled) {
        unawaited(refreshPromoted());
      } else {
        _slotCache.clear();
        _popupsCache = null;
        promotions = const [];
        _promotedLoaded = false;
      }
      notifyListeners();
      return enabled;
    }();
    _checkFuture = fut;
    return fut;
  }

  // ── Слоты ──

  Future<List<AdCampaign>> campaignsForSlot(
    String slotId, {
    bool refresh = false,
  }) async {
    final enabled = await checkModule();
    if (!enabled) return const [];
    final key = '$slotId|$device|$_region';
    if (!refresh && _slotCache.containsKey(key)) return _slotCache[key]!;
    final inflight = _slotInflight[key];
    if (inflight != null) return inflight;
    final fut = () async {
      try {
        final data = await api.fetchAdsActive(
          slot: slotId,
          device: device,
          region: _region,
        );
        if (data == null) return const <AdCampaign>[];
        final now = DateTime.now();
        final list = ApiClient.asList(data['campaigns'])
            .map(AdCampaign.fromJson)
            .where(
              (c) => c.isVisible(device: device, region: _region, now: now),
            )
            .toList();
        // Сервер уже сортирует по priority/sort_order/created_at — сохраняем
        // порядок, только стабильно поднимаем приоритет на клиенте.
        final indexed = list.asMap().entries.toList()
          ..sort((a, b) {
            final byPriority = b.value.priority.compareTo(a.value.priority);
            return byPriority != 0 ? byPriority : a.key.compareTo(b.key);
          });
        final sorted = indexed.map((e) => e.value).toList();
        _slotCache[key] = sorted;
        return sorted;
      } catch (_) {
        // Ошибки не кэшируем: при следующем монтировании слота повторим.
        return const <AdCampaign>[];
      } finally {
        _slotInflight.remove(key);
      }
    }();
    _slotInflight[key] = fut;
    return fut;
  }

  // ── Продвигаемые магазины ──

  Future<void> refreshPromoted() {
    if (!_moduleEnabled) return Future.value();
    final existing = _promotedFuture;
    if (existing != null) return existing;
    final fut = _doRefreshPromoted();
    _promotedFuture = fut;
    fut.whenComplete(() {
      if (identical(_promotedFuture, fut)) _promotedFuture = null;
    });
    return fut;
  }

  Future<void> _doRefreshPromoted() async {
    try {
      final rows = await api.fetchAdsPromotedShops();
      if (rows == null || !_moduleEnabled) return;
      promotions = rows
          .map(AdPromotion.fromJson)
          .where((p) => p.companyId.isNotEmpty)
          .toList();
      _promotedLoaded = true;
      notifyListeners();
    } catch (_) {
      // Не ломаем основной интерфейс, если модуль рекламы недоступен.
    }
  }

  AdPromotion? promotionFor({
    required String companyId,
    String ownerUserId = '',
  }) {
    for (final p in promotions) {
      if (companyId.isNotEmpty && p.companyId == companyId) return p;
      if (ownerUserId.isNotEmpty &&
          p.ownerUserId.isNotEmpty &&
          p.ownerUserId == ownerUserId) {
        return p;
      }
    }
    return null;
  }

  // ── События ──

  Future<void> sendEvent({
    required String eventId,
    required String type,
    String? campaignId,
    String? popupId,
    String? slotId,
  }) async {
    if (!_moduleEnabled) return;
    try {
      await api.sendAdEvent(
        eventId: eventId,
        type: type,
        campaignId: campaignId,
        popupId: popupId,
        slotId: slotId,
        deviceType: device,
        sessionId: sessionId,
      );
    } catch (_) {
      // Аналитика не должна влиять на работу приложения.
    }
  }

  void trackCampaign({
    required String eventId,
    required String type,
    required String campaignId,
    required String slotId,
  }) {
    unawaited(
      sendEvent(
        eventId: eventId,
        type: type,
        campaignId: campaignId,
        slotId: slotId,
      ),
    );
  }

  void trackPopup({
    required String eventId,
    required String type,
    required String popupId,
  }) {
    unawaited(
      sendEvent(
        eventId: eventId,
        type: type,
        popupId: popupId,
        slotId: 'global.popup',
      ),
    );
  }

  // ── Попапы ──

  Future<List<AdPopup>> loadPopups({bool force = false}) async {
    final enabled = await checkModule();
    if (!enabled) return const [];
    final key = '$device|$_region';
    if (!force && _popupsCache != null && _popupsKey == key) {
      return _popupsCache!;
    }
    try {
      final rows = await api.fetchAdsPopups(device: device, region: _region);
      if (rows == null) return const [];
      final now = DateTime.now();
      final list =
          rows
              .map(AdPopup.fromJson)
              .where(
                (p) => p.isVisible(device: device, region: _region, now: now),
              )
              .toList()
            ..sort((a, b) => b.priority.compareTo(a.priority));
      _popupsCache = list;
      _popupsKey = key;
      return list;
    } catch (_) {
      return const [];
    }
  }

  Map<String, dynamic> _freqStore() {
    final raw = _prefs?.getString('okiok_ad_popup_freq');
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  void _saveFreqStore(Map<String, dynamic> store) {
    unawaited(_prefs?.setString('okiok_ad_popup_freq', jsonEncode(store)));
  }

  bool popupFrequencyAllows(AdPopup popup, DateTime now) {
    final id = popup.id;
    if (id.isEmpty) return false;
    final f = popup.frequency;
    final disable = asBool(f['disableFrequency'] ?? f['disable_frequency']);
    if (disable) return true;

    final onceSession = asBool(f['oncePerSession'] ?? f['once_per_session']);
    if (onceSession && _popupSession.contains(id)) return false;

    final store = _freqStore();
    final rec = store[id] is Map
        ? Map<String, dynamic>.from(store[id] as Map)
        : <String, dynamic>{};
    final nowMs = now.millisecondsSinceEpoch;

    final oncePerHours = asInt(f['oncePerHours'] ?? f['once_per_hours']);
    final lastShown = asInt(rec['lastShownAt']);
    if (oncePerHours > 0 &&
        lastShown > 0 &&
        nowMs - lastShown < oncePerHours * 3600000) {
      return false;
    }

    final suppressHours = asInt(
      f['suppressAfterCloseHours'] ?? f['suppress_after_close_hours'],
    );
    final lastClosed = asInt(rec['lastClosedAt']);
    if (suppressHours > 0 &&
        lastClosed > 0 &&
        nowMs - lastClosed < suppressHours * 3600000) {
      return false;
    }

    final maxPerWeek = asInt(f['maxPerWeek'] ?? f['max_per_week']);
    if (maxPerWeek > 0) {
      final wk = _weekKey(now);
      final count = '${rec['weekKey'] ?? ''}' == wk
          ? asInt(rec['weekCount'])
          : 0;
      if (count >= maxPerWeek) return false;
    }
    return true;
  }

  void markPopupShown(AdPopup popup, DateTime now) {
    final id = popup.id;
    if (asBool(
      popup.frequency['oncePerSession'] ?? popup.frequency['once_per_session'],
    )) {
      _popupSession.add(id);
    }
    final store = _freqStore();
    final rec = store[id] is Map
        ? Map<String, dynamic>.from(store[id] as Map)
        : <String, dynamic>{};
    final nowMs = now.millisecondsSinceEpoch;
    final wk = _weekKey(now);
    final sameWeek = '${rec['weekKey'] ?? ''}' == wk;
    rec['lastShownAt'] = nowMs;
    rec['weekKey'] = wk;
    rec['weekCount'] = (sameWeek ? asInt(rec['weekCount']) : 0) + 1;
    store[id] = rec;
    _saveFreqStore(store);
  }

  void markPopupClosed(AdPopup popup, DateTime now) {
    final store = _freqStore();
    final id = popup.id;
    final rec = store[id] is Map
        ? Map<String, dynamic>.from(store[id] as Map)
        : <String, dynamic>{};
    rec['lastClosedAt'] = now.millisecondsSinceEpoch;
    store[id] = rec;
    _saveFreqStore(store);
  }

  bool popupConditionsMatch(AdPopup popup, DateTime now) {
    final c = popup.conditions;
    dynamic pick(List<String> keys) {
      for (final k in keys) {
        if (c.containsKey(k) && c[k] != null) return c[k];
      }
      return null;
    }

    final checks = <(String, dynamic)>[];
    final delay = pick(['delaySeconds', 'delay_seconds']);
    if (delay != null) checks.add(('delaySeconds', delay));
    final sinceRoute = pick([
      'secondsSinceRouteChange',
      'seconds_since_route_change',
    ]);
    if (sinceRoute != null) checks.add(('secondsSinceRouteChange', sinceRoute));
    final views = pick(['afterPageViews', 'after_page_views']);
    if (views != null) checks.add(('afterPageViews', views));
    final changes = pick(['afterRouteChanges', 'after_route_changes']);
    if (changes != null) checks.add(('afterRouteChanges', changes));
    final sections = pick(['afterSectionVisits', 'after_section_visits']);
    if (sections != null) checks.add(('afterSectionVisits', sections));
    final scroll = pick(['scrollPercent', 'scroll_percent']);
    if (scroll != null) checks.add(('scrollPercent', scroll));
    final returning = pick(['returningVisitor', 'returning_visitor']);
    if (returning != null) checks.add(('returningVisitor', returning));
    final active = pick(['activeMinutes', 'active_minutes']);
    if (active != null) checks.add(('activeMinutes', active));
    if (c['hours'] is List && (c['hours'] as List).isNotEmpty) {
      checks.add(('hours', c['hours']));
    }
    if (c['weekdays'] is List && (c['weekdays'] as List).isNotEmpty) {
      checks.add(('weekdays', c['weekdays']));
    }

    final secondsSinceOpen = now.difference(mountedAt).inMilliseconds / 1000.0;
    if (checks.isEmpty) return secondsSinceOpen >= popup.delaySeconds;

    final secondsSinceRoute =
        now.difference(routeChangedAt).inMilliseconds / 1000.0;
    bool result(String key, dynamic cond) {
      switch (key) {
        case 'delaySeconds':
          return secondsSinceOpen >= asInt(cond);
        case 'secondsSinceRouteChange':
          return secondsSinceRoute >= asInt(cond);
        case 'afterPageViews':
          return pageViews >= asInt(cond);
        case 'afterRouteChanges':
          return routeChanges >= asInt(cond);
        case 'afterSectionVisits':
          return sectionVisits >= asInt(cond);
        case 'scrollPercent':
          return scrollPercent >= asInt(cond);
        case 'returningVisitor':
          return asBool(cond) == returningVisitor;
        case 'activeMinutes':
          return (activeSeconds / 60.0) >= asDouble(cond);
        case 'hours':
          if (cond is! List || cond.isEmpty) return true;
          return cond.map((v) => asInt(v, -1)).contains(now.hour);
        case 'weekdays':
          if (cond is! List || cond.isEmpty) return true;
          final jsDay =
              now.weekday % 7; // Dart: Mon=1..Sun=7 → JS: Sun=0..Sat=6
          return cond.map((v) => asInt(v, -1)).contains(jsDay);
        default:
          return true;
      }
    }

    final results = checks.map((p) => result(p.$1, p.$2)).toList();
    return popup.logic == 'OR'
        ? results.any((x) => x)
        : results.every((x) => x);
  }
}
