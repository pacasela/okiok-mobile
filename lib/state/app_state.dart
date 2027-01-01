import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/foundation.dart' show ChangeNotifier, visibleForTesting;
import 'package:flutter/widgets.dart' show ImageProvider, WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/formatters.dart';
import '../core/oki_images.dart';
import '../core/motion.dart';
import '../core/rustore_review.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../theme/tokens.dart';
import 'ads_state.dart';

/// Результат покупки платной услуги (`ok=false` — показываем как ошибку).
class BuyServiceResult {
  const BuyServiceResult(this.ok, this.message);
  final bool ok;
  final String message;
}

/// Глобальное состояние приложения: тема, регион, каталог, объявления,
/// авторизация, избранное, чаты, уведомления. Работает с реальным API OkiOk
/// (адрес задаётся при сборке), без демо-данных и заглушек.
class AppState extends ChangeNotifier {
  AppState({ApiClient? api}) : api = api ?? ApiClient() {
    this.api.offline.addListener(_onApiConnectivityChanged);
  }

  final ApiClient api;

  // ── Сеть ──
  /// Последний запрос к API не дошёл из-за сети/таймаута — показываем баннер
  /// «Нет подключения к интернету» и пробуем переподключиться.
  bool networkOffline = false;
  bool retryingConnection = false;

  void _onApiConnectivityChanged() {
    final offline = api.offline.value;
    if (offline == networkOffline) return;
    final wasOffline = networkOffline;
    networkOffline = offline;
    if (wasOffline && !offline && isAuthed) {
      // Связь вернулась — обновляем уведомления и счётчик в шапке.
      unawaited(refreshNotifications());
    }
    notifyListeners();
  }

  /// Внеочередная проверка связи (кнопка «Повторить» и автоопроба баннера).
  Future<void> retryConnection() async {
    if (retryingConnection) return;
    retryingConnection = true;
    notifyListeners();
    try {
      await api.ping();
    } finally {
      if (!disposed) {
        retryingConnection = false;
        notifyListeners();
      }
    }
  }

  bool get disposed => _disposed;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _wsReconnect?.cancel();
    api.offline.removeListener(_onApiConnectivityChanged);
    super.dispose();
  }
  /// Рекламный модуль `ads`: активность, слоты, попапы, продвигаемые магазины.
  late final AdsController ads = AdsController(api);
  SharedPreferences? _prefs;

  bool _initialized = false;
  bool get initialized => _initialized;
  final Completer<void> _initCompleter = Completer<void>();
  Future<void>? _restoreFuture;

  /// Номер текущей сессии. Увеличивается при входе и выходе; ответы запросов,
  /// начатых в старой сессии, сверяют его и не попадают в состояние новой.
  int _sessionGeneration = 0;

  /// Завершается после загрузки локальных настроек (тема, токен).
  Future<void> get initializedFuture => _initCompleter.future;

  /// Завершается после восстановления профиля по сохранённому токену.
  Future<void> get sessionRestored => _restoreFuture ?? Future<void>.value();

  bool loadingHome = true;
  /// Первая загрузка главной завершилась (успешно или с ошибкой).
  /// Сплэш ждёт её, чтобы после исчезновения экрана загрузки не показывать
  /// скелетоны объявлений/магазинов.
  bool _homeLoadedOnce = false;
  bool get homeLoadedOnce => _homeLoadedOnce;

  /// Первые картинки главной (обложки магазинов, лента, VIP) уже
  /// декодированы в ImageCache. Сплэш ждёт этот флаг, чтобы после него на
  /// главной не подгружались картинки «с нуля».
  bool _homeImagesReady = false;
  bool get homeImagesReady => _homeImagesReady;

  String? homeError;

  // ── Настройки интерфейса ──
  ThemeVariant _theme = ThemeVariant.light;
  ThemeVariant get theme => _theme;
  /// Анимации фиксированные: настройка убрана из меню профиля.
  /// Вкладки — «Пружинный отскок», реакция «Нравится» — «Мягкий отскок».
  OkiTabMotionVariant get tabMotion => OkiTabMotionVariant.bounce;
  OkiLikeMotionVariant get likeMotion => OkiLikeMotionVariant.bounce;
  String _city = '';
  String get city => _city;
  List<String> cities = const [];

  SiteSettings settings = const SiteSettings();

  List<Category> _categories = const [];
  List<Category>? _rootCategories;

  /// Полное дерево категорий (для каталога, поиска и формы объявления).
  List<Category> get categories => _categories;
  set categories(List<Category> value) {
    _categories = value;
    _rootCategories = null;
  }

  /// Корневые категории для главной. На старте приходят лёгким запросом
  /// `?root=1`, полное дерево догружается в фоне и обновляет этот список.
  List<Category> get rootCategories =>
      _rootCategories ?? _categories.where((c) => c.parentId == null).toList();

  Future<void>? _categoriesFuture;

  List<Listing> listings = const [];
  List<Listing> featured = const [];
  List<Company> companies = const [];
  List<Company> homeShops = const [];
  List<Company> premiumCompanies = const [];
  Map<String, dynamic> homeConfig = const {};
  int homeTotal = 0;
  int _homePage = 1;
  int _homeLoadedCount = 0;
  bool loadingMoreHome = false;
  bool get homeHasMore => _homeLoadedCount < homeTotal;

  /// ID, которые пришли в прошлой успешной загрузке главной. Нужны, чтобы
  /// при обновлении отличить удалённое объявление от записи, загруженной
  /// из другого раздела (магазин, поиск).
  Set<String> _lastHomeFeedIds = <String>{};

  // ── Авторизация ──
  String? token;
  User? user;
  bool get isLoggedIn => user != null;

  /// Есть токен авторизации (запросы к защищённым методам API).
  bool get isAuthed => token != null && token!.isNotEmpty;
  String? pendingEmail;
  String? _pendingPassword;

  /// Push-токен устройства, зарегистрированный на сервере. Нужен, чтобы
  /// отвязать его при выходе, пока сессия ещё действительна.
  String? pushToken;

  // ── Избранное ──
  /// ID избранных объявлений текущего владельца (пользователя или гостя).
  Set<String> favorites = <String>{};
  /// Полные записи избранных объявлений с сервера (`GET /favorites` отдаёт
  /// `l.*`), чтобы список не зависел от того, какие объявления попали в ленту.
  List<Listing> _favoriteListings = const [];
  int _favoritesRevision = 0;
  bool isFavorite(String id) => favorites.contains(id);

  List<Listing> get favoriteListings {
    if (favorites.isEmpty) return const [];
    final fresh = <String, Listing>{
      for (final l in listings) l.id: l,
      for (final l in featured) l.id: l,
      for (final l in _favoriteListings) l.id: l,
    };
    final out = <Listing>[];
    final seen = <String>{};
    for (final l in _favoriteListings) {
      if (favorites.contains(l.id) && seen.add(l.id)) out.add(fresh[l.id] ?? l);
    }
    for (final l in listings) {
      if (favorites.contains(l.id) && seen.add(l.id)) out.add(l);
    }
    for (final l in featured) {
      if (favorites.contains(l.id) && seen.add(l.id)) out.add(l);
    }
    return out;
  }

  /// Ключ хранения избранного: у каждого аккаунта свой, у гостя — общий
  /// анонимный. Так избранное не перетекает между пользователями устройства.
  String get _favoritesKey {
    final uid = user?.id;
    return uid != null && uid.isNotEmpty ? 'okiok_favorites_$uid' : 'okiok_favorites';
  }

  Future<void> _loadFavoritesForCurrentUser() async {
    _favoritesRevision += 1;
    final saved = _prefs?.getStringList(_favoritesKey) ?? const <String>[];
    favorites = saved.toSet();
    _favoriteListings = _favoriteListings.where((l) => favorites.contains(l.id)).toList();
  }

  Future<void> _persistFavorites() async {
    await _prefs?.setStringList(_favoritesKey, favorites.toList());
  }

  Listing? _findListingById(String id) {
    for (final l in _favoriteListings) {
      if (l.id == id) return l;
    }
    for (final l in listings) {
      if (l.id == id) return l;
    }
    for (final l in featured) {
      if (l.id == id) return l;
    }
    return null;
  }

  // ── Сообщения ──
  List<Conversation> conversations = const [];
  bool conversationsLoaded = false;
  final Map<String, List<ChatMessage>> _messages = {};
  int get unreadMessagesCount => conversations.fold(0, (sum, c) => sum + c.unreadCount);

  /// WebSocket-соединение для реального времени (new_message / updated / deleted).
  io.WebSocket? _ws;
  Timer? _wsReconnect;
  int _wsAttempt = 0;
  String? _activeConversationId;

  // Индикатор «печатает…»: событие приходит по WS в комнату диалога и
  // живёт 4 секунды; отправка сигналов ограничена разом в 2 секунды.
  final Set<String> _typingConversations = {};
  final Map<String, Timer> _typingTimers = {};
  final Map<String, DateTime> _typingSentAt = {};

  bool isTyping(String conversationId) => _typingConversations.contains(conversationId);

  /// Сообщить серверу, что пользователь печатает в диалоге (вызывается из
  /// строки ввода, не чаще раза в 2 секунды на диалог).
  void notifyTyping(String conversationId) {
    if (!isAuthed || conversationId.isEmpty || _ws == null) return;
    final now = DateTime.now();
    final last = _typingSentAt[conversationId];
    if (last != null && now.difference(last) < const Duration(seconds: 2)) return;
    _typingSentAt[conversationId] = now;
    _wsSend({'type': 'typing', 'conversationId': conversationId});
  }

  void _clearTyping(String conversationId) {
    _typingTimers.remove(conversationId)?.cancel();
    _typingConversations.remove(conversationId);
  }

  void _onTypingEvent(String conversationId) {
    if (conversationId.isEmpty || _activeConversationId != conversationId) return;
    _typingConversations.add(conversationId);
    _typingTimers.remove(conversationId)?.cancel();
    _typingTimers[conversationId] = Timer(const Duration(seconds: 4), () {
      _typingTimers.remove(conversationId);
      if (_typingConversations.remove(conversationId) && !_disposed) notifyListeners();
    });
    if (!_disposed) notifyListeners();
  }

  @visibleForTesting
  void debugHandleWsMessage(String raw) => _onWsMessage(raw);

  // ── Уведомления ──
  static const int notificationsPageSize = 50;
  static const int notificationsMorePageSize = 30;
  List<AppNotification> notifications = const [];
  bool notificationsLoaded = false;
  /// На сервере есть ещё уведомления — можно догрузить следующую страницу.
  bool notificationsHasMore = false;
  bool loadingMoreNotifications = false;
  /// Общее число непрочитанных из ответа сервера `{notifications, unread}`
  /// (учитывает и ещё не загруженные страницы). null — считаем по списку.
  int? _notificationsUnreadTotal;
  int get unreadNotificationsCount =>
      _notificationsUnreadTotal ?? notifications.where((n) => !n.isRead).length;

  // ── Кошелёк ──
  /// Применение промокода (`POST /promos/apply`).
  Future<String> applyPromo(String code) async {
    final c = code.trim();
    if (c.isEmpty) return 'Введите промокод';
    if (!isAuthed) return 'Войдите, чтобы применить промокод';
    try {
      final r = await api.applyPromo(c);
      final message = nonEmpty(r['message']) ?? 'Промокод применён';
      try {
        final w = await api.fetchWallet();
        final balance = w['balance'] ?? w['wallet_balance'];
        walletBalance = asDouble(balance, walletBalance);
        walletLoaded = true;
        notifyListeners();
      } catch (_) {}
      return message;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return 'Промокод не применён: $e';
    }
  }

  /// Покупка платной услуги: физлицу — `POST /services/buy` (с `listing_id`),
  /// компании/пакет — `POST /services/buy-company` (с `company_id` и, для
  /// SEO-услуг и пакетов с SEO, `seo_slug`).
  Future<BuyServiceResult> buyService({
    required String name,
    required double price,
    String? listingId,
    String? serviceId,
    String? companyId,
    String? seoSlug,
    bool isPackage = false,
  }) async {
    if (!isAuthed) return const BuyServiceResult(false, 'Войдите, чтобы купить услугу');
    if (serviceId == null || serviceId.isEmpty) {
      return const BuyServiceResult(false, 'Услуга недоступна — обновите список услуг');
    }
    try {
      final forCompany = companyId != null && companyId.isNotEmpty;
      final r = forCompany
          ? await api.buyCompanyService(serviceId, companyId, listingId: listingId, seoSlug: seoSlug)
          : await api.buyService(serviceId, listingId: listingId);
      final balance = r['balance'];
      if (balance != null) walletBalance = asDouble(balance, walletBalance);
      walletLoaded = true;
      if (listingId != null && listingId.isNotEmpty) {
        // Сервер применяет услугу к объявлению (цвет, VIP, срочное, поднятие).
        // Сразу применяем присланные флаги, чтобы карточка не ждала перезапуска.
        final applied = _applyListingUpdate(listingId, r['listing']);
        if (!applied) await _refreshListingFromServer(listingId);
      }
      notifyListeners();
      return BuyServiceResult(
        true,
        isPackage
            ? 'Пакет «$name» активирован! Списано ${formatPrice(price)}'
            : 'Услуга «$name» активирована! Списано ${formatPrice(price)}',
      );
    } on ApiException catch (e) {
      final msg = e.message.trim();
      final noFunds = e.statusCode == 402 || msg.toLowerCase().contains('недостаточно средств');
      if (noFunds) {
        return BuyServiceResult(
          false,
          msg.toLowerCase().contains('недостаточно средств')
              ? '$msg. Пополните баланс в кошельке.'
              : 'Недостаточно средств на балансе — пополните кошелёк.',
        );
      }
      return BuyServiceResult(false, msg.isEmpty ? 'Не удалось купить услугу' : msg);
    } catch (e) {
      return BuyServiceResult(false, 'Не удалось купить услугу: $e');
    }
  }

  /// Применяет обновлённые флаги объявления из ответа покупки услуги
  /// (`listing` в `POST /services/buy|buy-company`). Возвращает false, если
  /// сервер не прислал данных и нужно перечитать объявление целиком.
  bool _applyListingUpdate(String id, dynamic raw) {
    if (raw is! Map) return false;
    final row = ApiClient.asMap(raw);
    if (row.isEmpty) return false;
    final idx = listings.indexWhere((l) => l.id == id);
    if (idx < 0) return false;
    final updated = listings[idx].copyWith(
      status: nonEmpty(row['status']),
      isFeatured: row.containsKey('is_featured') ? asBool(row['is_featured']) : null,
      isHighlighted: row.containsKey('is_highlighted') ? asBool(row['is_highlighted']) : null,
      isUrgent: row.containsKey('is_urgent') ? asBool(row['is_urgent']) : null,
    );
    listings = List<Listing>.of(listings)..[idx] = updated;
    _syncFeatured(updated);
    return true;
  }

  /// Перечитывает объявление с сервера (страховка, если ответ покупки не
  /// содержит обновлённых флагов).
  Future<bool> _refreshListingFromServer(String id) async {
    try {
      final row = await api.fetchListingById(id);
      if (row == null) return false;
      final fresh = Listing.fromJson(row);
      final idx = listings.indexWhere((l) => l.id == id);
      if (idx >= 0) {
        listings = List<Listing>.of(listings)..[idx] = fresh;
      } else {
        listings = [fresh, ...listings];
      }
      _syncFeatured(fresh);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Держит VIP-ленту в согласии с обновлённым объявлением.
  void _syncFeatured(Listing listing) {
    final has = featured.any((l) => l.id == listing.id);
    if (listing.isFeatured && !has) {
      featured = [listing, ...featured];
    } else if (!listing.isFeatured && has) {
      featured = featured.where((l) => l.id != listing.id).toList();
    } else if (has) {
      featured = featured.map((l) => l.id == listing.id ? listing : l).toList();
    }
  }

  // ── Кошелёк ──
  List<WalletTransaction> transactions = const [];
  double walletBalance = 0;
  bool walletLoaded = false;

  // ─────────────────────────────── Инициализация ───────────────────────────────

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _theme = ThemeVariantX.fromId(_prefs!.getString('board_theme'));
    _city = _prefs!.getString('board_city') ?? '';
    ads.attachPrefs(_prefs!);
    ads.updateRegion(_city);
    token = _prefs!.getString('board_token');
    api.token = token;
    // Пока профиль не восстановлен, не показываем избранное с чужого/старого
    // аккаунта: для авторизованного пользователя оно загрузится по его ключу.
    favorites = token == null ? (_prefs!.getStringList('okiok_favorites') ?? const []).toSet() : <String>{};
    _favoriteListings = const [];
    _initialized = true;
    if (!_initCompleter.isCompleted) _initCompleter.complete();
    notifyListeners();
    unawaited(ads.checkModule());
    if (token != null) {
      _restoreFuture = _restoreSession();
      unawaited(_restoreFuture);
    }
    await loadHomeData();
  }

  Future<void> _restoreSession() async {
    final generation = _sessionGeneration;
    final restoredToken = token;
    try {
      final me = await api.me();
      if (generation != _sessionGeneration || token != restoredToken) return;
      if (me.isNotEmpty && me['id'] != null) {
        final restoredUser = User.fromJson(me);
        // Пока ждали профиль, пользователь мог войти под другим аккаунтом
        // или выйти — тогда результат устарел.
        if (user != null && user!.id != restoredUser.id) return;
        user = restoredUser;
        await _loadFavoritesForCurrentUser();
        if (generation != _sessionGeneration || token != restoredToken) return;
        connectWs();
        notifyListeners();
        await _syncUserContent(generation, restoredUser.id);
      }
    } on ApiException catch (e) {
      if (generation != _sessionGeneration || token != restoredToken) return;
      // 401/403 — токен отозван, истёк или аккаунт заблокирован. Держать его
      // дальше бессмысленно: приложение оставалось «авторизованным» без
      // профиля и показывало вечный спиннер в админке.
      if (e.statusCode == 401 || e.statusCode == 403) {
        token = null;
        user = null;
        api.token = null;
        disconnectWs();
        await _prefs?.remove('board_token');
        if (generation != _sessionGeneration) return;
        await _loadFavoritesForCurrentUser();
        notifyListeners();
      }
    } catch (_) {
      // Сеть недоступна — остаёмся в гостевом режиме, токен не трогаем.
      if (generation == _sessionGeneration && user == null) {
        await _loadFavoritesForCurrentUser();
        notifyListeners();
      }
    }
  }

  Future<void> loadHomeData() async {
    loadingHome = true;
    homeError = null;
    notifyListeners();
    // Обновление главной — удобный момент перепроверить, включён ли модуль
    // рекламы на сервере (модуль могли включить/выключить в админке).
    unawaited(ads.checkModule(force: true));
    var loaded = false;
    try {
      Future<Map<String, dynamic>> homePage() async {
        try {
          return await api.fetchListingsPage(excludeFeatured: true, page: 1, limit: 20);
        } catch (_) {
          return <String, dynamic>{'listings': const <Map<String, dynamic>>[], 'total': 0};
        }
      }

      Future<Map<String, dynamic>> homeCfg() async {
        try {
          return await api.fetchHomeConfig();
        } catch (_) {
          return const <String, dynamic>{};
        }
      }

      Future<List<Map<String, dynamic>>> shopList() async {
        try {
          return await api.fetchShopCompanies(limit: 12);
        } catch (_) {
          return const <Map<String, dynamic>>[];
        }
      }

      Future<List<Map<String, dynamic>>> premiumList() async {
        try {
          return await api.fetchPremiumCompanies();
        } catch (_) {
          return const <Map<String, dynamic>>[];
        }
      }

      // Главной нужны только корневые категории (13 штук), а не всё дерево
      // на ~400 КБ. Полное дерево догружается в фоне после первой отрисовки.
      Future<Map<String, dynamic>> homeCategories() async {
        try {
          final roots = await api.fetchRootCategories();
          if (roots.isNotEmpty) {
            return {
              'tree': _flattenRemoteCategories(roots.map(Category.fromJson).toList()),
              'full': false,
            };
          }
        } catch (_) {
          // Старый сервер или ошибка — падаем обратно на полное дерево.
        }
        final all = await api.fetchCategories();
        return {
          'tree': _flattenRemoteCategories(all.map(Category.fromJson).toList()),
          'full': true,
        };
      }

      final results = await Future.wait<dynamic>([
        api.fetchSettings(),
        homeCategories(),
        // VIP показываются отдельной каруселью — в общей ленте не дублируем.
        homePage(),
        api.fetchFeatured(limit: 10),
        api.fetchCompanies(limit: 12),
        homeCfg(),
        shopList(),
        premiumList(),
      ]).timeout(const Duration(seconds: 14));

      final remoteSettings = SiteSettings.fromJson(ApiClient.asMap(results[0]));
      final categoryPack = ApiClient.asMap(results[1]);
      final remoteCategories = (categoryPack['tree'] as List?)?.cast<Category>() ?? const <Category>[];
      final categoriesAreFull = categoryPack['full'] == true;
      final firstPage = ApiClient.asMap(results[2]);
      final remoteListings = ApiClient.asList(firstPage['listings']).map(Listing.fromJson).toList();
      final remoteFeatured = ApiClient.asList(results[3]).map(Listing.fromJson).toList();
      final remoteCompanies = ApiClient.asList(results[4]).map(Company.fromJson).where((c) => c.name.isNotEmpty).toList();
      final remoteShops = ApiClient.asList(results[6]).map(Company.fromJson).where((c) => c.name.isNotEmpty).toList();
      final remotePremium = ApiClient.asList(results[7]).map(Company.fromJson).where((c) => c.name.isNotEmpty).toList();

      settings = remoteSettings;
      if (categoriesAreFull || _categories.isEmpty) {
        _rootCategories = remoteCategories;
      }
      if (categoriesAreFull) {
        _categories = remoteCategories;
      }
      homeConfig = ApiClient.asMap(results[5]);
      homeTotal = int.tryParse('${firstPage['total']}') ?? remoteListings.length;
      _homePage = 1;
      _homeLoadedCount = remoteListings.length;
      // Объединяем с уже загруженными объявлениями (например, своими из
      // восстановленной сессии), чтобы не потерять их при гонке запросов.
      // Но не воскрешаем удалённое: если объявление было в прошлой ленте и
      // исчезло с сервера, оно выбрасывается из памяти (кроме своих и
      // избранного). Записи, которых в ленте никогда не было (магазин,
      // поиск), сохраняются.
      final remoteIds = {for (final l in remoteListings) l.id, for (final l in remoteFeatured) l.id};
      final previousHome = _lastHomeFeedIds;
      listings = <String, Listing>{
        for (final l in remoteListings) l.id: l,
        for (final l in listings)
          if (!remoteIds.contains(l.id) &&
              (!previousHome.contains(l.id) || l.userId == user?.id || favorites.contains(l.id)))
            l.id: l,
      }.values.toList();
      _lastHomeFeedIds = remoteIds;
      featured = remoteFeatured.isNotEmpty ? remoteFeatured : remoteListings.where((l) => l.isFeatured).toList();
      companies = remoteCompanies;
      homeShops = remoteShops.isEmpty ? remoteCompanies : remoteShops;
      premiumCompanies = remotePremium;
      unawaited(loadGeography());
      if (!categoriesAreFull && _categories.isEmpty) {
        unawaited(_loadAllCategories());
      }
      loaded = true;
    } catch (e) {
      homeError = e is ApiException ? e.message : 'Не удалось загрузить данные. Проверьте подключение к интернету.';
    } finally {
      loadingHome = false;
      _homeLoadedOnce = true;
      notifyListeners();
    }
    if (!_homeImagesReady) {
      if (loaded) {
        await _preloadHomeImages();
      } else {
        _homeImagesReady = true;
        notifyListeners();
      }
    }
  }

  /// Фоновая загрузка полного дерева категорий: не задерживает сплэш и
  /// главную, но после завершения каталог/поиск/форма получают все разделы.
  Future<void> _loadAllCategories() {
    if (_categories.isNotEmpty) return Future<void>.value();
    final existing = _categoriesFuture;
    if (existing != null) return existing;
    final fut = () async {
      try {
        final rows = await api.fetchCategories();
        final tree = _flattenRemoteCategories(rows.map(Category.fromJson).toList());
        if (tree.isEmpty) return;
        _categories = tree;
        _rootCategories = tree;
        notifyListeners();
      } catch (_) {
        // Повторим при следующем обновлении главной / открытии каталога.
      } finally {
        _categoriesFuture = null;
      }
    }();
    _categoriesFuture = fut;
    return fut;
  }

  /// Публичная гарантия полного дерева категорий для экранов, которым нужны
  /// подкатегории (каталог, поиск, создание объявления).
  Future<void> ensureAllCategories() => _loadAllCategories();

  /// Предзагрузка картинок первого экрана главной в ImageCache с теми же
  /// ключами ResizeImage, что использует OkiImage. Вызывается после загрузки
  /// данных, пока ещё виден сплэш: когда он уходит, картинки уже на месте.
  Future<void> _preloadHomeImages() async {
    final providers = <ImageProvider>[];
    final seen = <String>{};
    try {
      final views = WidgetsBinding.instance.platformDispatcher.views;
      if (views.isNotEmpty) {
        final view = views.first;
        final dpr = view.devicePixelRatio;
        final screenWidth = view.physicalSize.width / dpr;
        final contentWidth = screenWidth - 2 * OkiMetrics.pagePadding;
        final itemWidth = (contentWidth - OkiMetrics.gridGap) / 2;
        if (contentWidth > 0 && itemWidth > 0) {
          final itemPx = okiDecodeWidthPx(itemWidth, dpr);
          final premiumPx = okiDecodeWidthPx(200, dpr);
          final logoPx = okiDecodeWidthPx(52, dpr);

          void add(String? raw, int px) {
            if (raw == null || raw.isEmpty) return;
            final resolved = okiResolveImageUrl(raw);
            if (!seen.add('$resolved|$px')) return;
            final headers = okiImageHeadersFor(resolved, token);
            final provider = okiNetworkImageProvider(raw, widthPx: px, headers: headers);
            if (provider != null) providers.add(provider);
          }

          // Лента на главной сортируется по createdAt desc — берём те же
          // первые карточки, что окажутся на экране.
          final feed = [...listings]
            ..sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
          for (final listing in feed.take(4)) {
            if (listing.images.isNotEmpty) add(listing.images.first, itemPx);
          }
          for (final listing in featured.take(4)) {
            if (listing.images.isNotEmpty) add(listing.images.first, itemPx);
          }
          final shops = homeShops.isNotEmpty ? homeShops : companies;
          for (final company in shops.take(2)) {
            add(company.coverImage, itemPx);
            add(company.logo, logoPx);
          }
          for (final company in premiumCompanies.take(2)) {
            add(company.coverImage, premiumPx);
            add(company.logo, logoPx);
          }
        }
      }
    } catch (_) {
      // Геометрия недоступна (например, в unit-тестах) — грузим как обычно.
    }

    if (providers.isNotEmpty) {
      try {
        await Future.wait(providers.map(okiPrecacheImageProvider))
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        // Таймаут/ошибка сети не должны держать сплэш дольше страховки.
      }
    }
    if (!_homeImagesReady) {
      _homeImagesReady = true;
      notifyListeners();
    }
  }

  /// Догрузка следующей страницы ленты «Новые объявления» на главной.
  Future<void> loadMoreHome() async {
    if (loadingMoreHome || !homeHasMore) return;
    loadingMoreHome = true;
    notifyListeners();
    try {
      final res = await api.fetchListingsPage(excludeFeatured: true, page: _homePage + 1, limit: 20);
      final rows = (res['listings'] as List).cast<Map<String, dynamic>>().map(Listing.fromJson).toList();
      final byId = {for (final l in listings) l.id: l};
      for (final l in rows) {
        byId[l.id] = l;
        _lastHomeFeedIds.add(l.id);
      }
      listings = byId.values.toList();
      _homePage += 1;
      _homeLoadedCount += rows.length;
      final total = int.tryParse('${res['total']}');
      if (total != null) homeTotal = total;
      if (rows.isEmpty) _homeLoadedCount = homeTotal;
    } catch (_) {
      // Повторим при следующем нажатии.
    } finally {
      loadingMoreHome = false;
      notifyListeners();
    }
  }

  /// Регионы и города (`GET /geography`) для выбора города.
  Future<void> loadGeography() async {
    try {
      final regions = await api.fetchGeography();
      final all = <String>{};
      for (final r in regions) {
        final cities = r['cities'];
        if (cities is List) {
          for (final c in cities) {
            if (c is Map) {
              final name = nonEmpty(c['name']);
              if (name != null) all.add(name);
            } else {
              final name = nonEmpty(c);
              if (name != null) all.add(name);
            }
          }
        }
      }
      if (all.isNotEmpty) {
        cities = all.toList()..sort();
        // Город, которого нет в базе (например, старый дефолт «Москва»),
        // не должен оставаться выбранным — иначе он всплывает в поиске.
        if (_city.isNotEmpty && !all.contains(_city)) {
          _city = '';
          _prefs?.remove('board_city');
        }
        notifyListeners();
      }
    } catch (_) {
      // Города подтянутся при следующей загрузке.
    }
  }

  /// API может вернуть плоский список категорий с parent_id — собираем дерево.
  /// Рекурсивно: дерево на сервере многоуровневое (сотни категорий), и
  /// раньше привязывался только один уровень вложенности.
  List<Category> _flattenRemoteCategories(List<Category> flat) {
    if (flat.isEmpty) return const [];
    final byParent = <String, List<Category>>{};
    for (final c in flat) {
      final key = (c.parentId ?? '').trim();
      byParent.putIfAbsent(key, () => []).add(c);
    }
    Category build(Category c) => Category(
          id: c.id,
          name: c.name,
          slug: c.slug,
          icon: c.icon,
          parentId: c.parentId,
          listingsCount: c.listingsCount,
          children: (byParent[c.id] ?? const []).map(build).toList(),
        );
    final roots = byParent[''] ?? const <Category>[];
    return roots.isEmpty ? flat : roots.map(build).toList();
  }

  /// Обход дерева категорий на любую глубину.
  Iterable<Category> _walkCategories(Iterable<Category> nodes) sync* {
    for (final c in nodes) {
      yield c;
      if (c.children.isNotEmpty) yield* _walkCategories(c.children);
    }
  }

  // ─────────────────────────────── Настройки ───────────────────────────────

  void setTheme(ThemeVariant variant) {
    if (_theme == variant) return;
    _theme = variant;
    _prefs?.setString('board_theme', variant.id);
    notifyListeners();
  }

  void setCity(String value) {
    if (value.trim().isEmpty || _city == value) return;
    _city = value.trim();
    _prefs?.setString('board_city', _city);
    ads.updateRegion(_city);
    notifyListeners();
  }

  // ─────────────────────────────── Каталог и поиск ───────────────────────────────

  List<Category> childrenOf(Category parent) {
    if (parent.children.isNotEmpty) return parent.children;
    final found = categories.where((c) => c.id == parent.id).toList();
    return found.isEmpty ? const [] : found.first.children;
  }

  Category? categoryBySlug(String? slug) {
    if (slug == null || slug.isEmpty) return null;
    for (final c in _walkCategories(categories)) {
      if (c.slug == slug) return c;
    }
    return null;
  }

  /// Поиск категории по id на любой глубине дерева.
  Category? categoryById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final c in _walkCategories(categories)) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Listing> filterListings({
    String? query,
    String? categorySlug,
    String? city,
    String sort = 'new',
    double? minPrice,
    double? maxPrice,
    bool onlyWithPhoto = false,
    bool onlyCompany = false,
    bool featuredOnly = false,
    String condition = '',
    String companyId = '',
    String seller = '',
    bool verifiedOnly = false,
    List<Listing>? source,
  }) {
    final q = (query ?? '').trim().toLowerCase();
    final cat = categoryBySlug(categorySlug);
    Iterable<Listing> items = source ?? listings;

    if (cat != null) {
      final slugs = <String>{cat.slug};
      for (final ch in childrenOf(cat)) {
        slugs.add(ch.slug);
      }
      final ids = <String>{cat.id};
      for (final ch in childrenOf(cat)) {
        ids.add(ch.id);
      }
      items = items.where((l) =>
          ids.contains(l.categoryId) || slugs.contains(l.categorySlug) || l.categorySlug == cat.slug);
    }
    if (city != null && city.trim().isNotEmpty && city != 'Все города') {
      items = items.where((l) => l.city.toLowerCase() == city.trim().toLowerCase());
    }
    if (q.isNotEmpty) {
      final words = q.split(RegExp(r'\s+'));
      items = items.where((l) {
        final hay = '${l.title} ${l.description} ${l.categoryName ?? ''} ${l.city} ${l.companyName ?? ''}'.toLowerCase();
        return words.every(hay.contains);
      });
    }
    if (minPrice != null) items = items.where((l) => l.price >= minPrice);
    if (maxPrice != null) items = items.where((l) => l.price <= maxPrice);
    if (onlyWithPhoto) items = items.where((l) => l.images.isNotEmpty);
    if (onlyCompany) items = items.where((l) => l.companyId != null);
    if (featuredOnly) items = items.where((l) => l.isFeatured);
    if (condition.isNotEmpty) items = items.where((l) => l.condition == condition);
    if (companyId.isNotEmpty) items = items.where((l) => l.companyId == companyId);
    if (verifiedOnly) items = items.where((l) => l.companyIsVerified);
    if (seller == 'private') {
      items = items.where((l) => l.companyId == null && l.sellerRole != 'business');
    } else if (seller == 'company') {
      items = items.where((l) => l.companyId != null || l.sellerRole == 'business');
    }

    final out = items.toList();
    switch (sort) {
      case 'cheap':
        out.sort((a, b) => (a.price <= 0 ? double.infinity : a.price).compareTo(b.price <= 0 ? double.infinity : b.price));
        break;
      case 'expensive':
        out.sort((a, b) => b.price.compareTo(a.price));
        break;
      case 'popular':
        out.sort((a, b) => b.viewsCount.compareTo(a.viewsCount));
        break;
      case 'new':
      default:
        out.sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
    }
    return out;
  }

  /// Поиск с серверной фильтрацией (цена, компания, проверенные, характеристики
  /// категории) и пагинацией. Возвращает страницу и общее число результатов.
  Future<({List<Listing> listings, int total})> searchListingsPage({
    String? query,
    String? categorySlug,
    String? city,
    String sort = 'new',
    double? minPrice,
    double? maxPrice,
    bool onlyWithPhoto = false,
    bool onlyCompany = false,
    bool featuredOnly = false,
    String condition = '',
    String companyId = '',
    String seller = '',
    bool verifiedOnly = false,
    Map<String, dynamic> categoryFilters = const {},
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final result = await api.fetchListingsPage(
        query: query,
        categorySlug: categorySlug,
        city: city,
        sort: sort,
        featured: featuredOnly,
        priceMin: minPrice,
        priceMax: maxPrice,
        condition: condition,
        companyId: companyId,
        companyOnly: onlyCompany,
        sellerType: seller,
        verifiedOnly: verifiedOnly,
        categoryFilters: categoryFilters,
        page: page,
        limit: limit,
      );
      final rows = (result['listings'] as List).cast<Map<String, dynamic>>();
      var parsed = rows.map(Listing.fromJson).toList();
      if (onlyWithPhoto) parsed = parsed.where((l) => l.images.isNotEmpty).toList();
      return (listings: parsed, total: asInt(result['total'], parsed.length));
    } catch (_) {
      // Сеть недоступна — фильтруем уже загруженные объявления.
      var local = filterListings(
        query: query, categorySlug: categorySlug, city: city, sort: sort,
        minPrice: minPrice, maxPrice: maxPrice, onlyWithPhoto: onlyWithPhoto,
        onlyCompany: onlyCompany, featuredOnly: featuredOnly,
        condition: condition, companyId: companyId, seller: seller, verifiedOnly: verifiedOnly,
      );
      final total = local.length;
      final start = (page - 1) * limit;
      final end = start + limit > local.length ? local.length : start + limit;
      final slice = start >= local.length ? <Listing>[] : local.sublist(start, end);
      return (listings: slice, total: total);
    }
  }

  Future<List<Listing>> searchListings({
    String? query,
    String? categorySlug,
    String? city,
    String sort = 'new',
    double? minPrice,
    double? maxPrice,
    bool onlyWithPhoto = false,
    bool onlyCompany = false,
    bool featuredOnly = false,
    String condition = '',
    String companyId = '',
    String seller = '',
    bool verifiedOnly = false,
    Map<String, dynamic> categoryFilters = const {},
  }) async {
    final page = await searchListingsPage(
      query: query,
      categorySlug: categorySlug,
      city: city,
      sort: sort,
      minPrice: minPrice,
      maxPrice: maxPrice,
      onlyWithPhoto: onlyWithPhoto,
      onlyCompany: onlyCompany,
      featuredOnly: featuredOnly,
      condition: condition,
      companyId: companyId,
      seller: seller,
      verifiedOnly: verifiedOnly,
      categoryFilters: categoryFilters,
      limit: 50,
    );
    return page.listings;
  }

  Future<Listing?> fetchListing(String slug) async {
    Listing? local;
    for (final l in listings) {
      if (l.slug == slug) {
        local = l;
        break;
      }
    }
    try {
      final row = await api.fetchListingBySlug(slug);
      if (row != null) return Listing.fromJson(row);
    } on ApiException catch (e) {
      // 404/410 от API — объявление удалено, заблокировано или скрыто.
      // Показывать его из локального кэша нельзя: именно из-за этого
      // удалённое объявление продолжало открываться в приложении.
      if (e.statusCode == 404 || e.statusCode == 410) {
        await forgetListing(local?.id, slug: slug);
        return null;
      }
    } catch (_) {
      // Сеть/5xx — отдаём локальную копию, чтобы страница не мигала ошибкой.
    }
    return local;
  }

  /// Убирает объявление из локальных списков (когда сервер сообщил, что его
  /// больше нет). Избранное чистится и сохраняется, чтобы удалённое
  /// объявление не висело в «Избранном» после перезапуска.
  Future<void> forgetListing(String? id, {String? slug}) async {
    bool matches(Listing l) =>
        (id != null && id.isNotEmpty && l.id == id) ||
        (slug != null && slug.isNotEmpty && l.slug == slug);
    final gone = <String>{
      for (final l in listings)
        if (matches(l)) l.id,
      for (final l in featured)
        if (matches(l)) l.id,
    };
    if (gone.isEmpty && id == null) return;
    if (gone.isNotEmpty) {
      listings = listings.where((l) => !gone.contains(l.id)).toList();
      featured = featured.where((l) => !gone.contains(l.id)).toList();
    }
    final removeFavorites = <String>{...gone, if (id != null && id.isNotEmpty) id};
    if (favorites.any(removeFavorites.contains)) {
      _favoritesRevision += 1;
      favorites = {...favorites}..removeAll(removeFavorites);
      _favoriteListings = _favoriteListings.where((l) => !removeFavorites.contains(l.id)).toList();
      await _persistFavorites();
    }
    notifyListeners();
  }

  List<Listing> similarListings(Listing listing) {
    final same = listings.where((l) => l.id != listing.id && l.categorySlug != null && l.categorySlug == listing.categorySlug).toList();
    if (same.length >= 4) return same.take(4).toList();
    final others = listings.where((l) => l.id != listing.id && l.categorySlug != listing.categorySlug).toList();
    return [...same, ...others].take(4).toList();
  }

  List<Listing> listingsOfCompany(String companyIdOrSlug) {
    return listings.where((l) => l.companyId == companyIdOrSlug || l.companySlug == companyIdOrSlug).toList();
  }

  Company? companyBySlug(String slug) {
    for (final c in companies) {
      if (c.slug == slug || c.id == slug) return c;
    }
    return null;
  }

  // ── Магазины: подписки и сохранение витрины ──
  final Set<String> subscribedCompanies = <String>{};
  bool isSubscribedTo(String companyId) => subscribedCompanies.contains(companyId);

  Future<int> toggleCompanySubscription(Company company) async {
    if (!isAuthed) throw ApiException('Войдите, чтобы подписаться на магазин');
    final subscribed = subscribedCompanies.contains(company.id);
    if (subscribed) {
      await api.unsubscribeCompany(company.id);
      subscribedCompanies.remove(company.id);
    } else {
      await api.subscribeCompany(company.id);
      subscribedCompanies.add(company.id);
    }
    final idx = companies.indexWhere((c) => c.id == company.id);
    var count = company.subscriberCount + (subscribedCompanies.contains(company.id) ? 1 : -1);
    if (count < 0) count = 0;
    if (idx >= 0) {
      companies = List<Company>.of(companies)..[idx] = companies[idx].copyWith(subscriberCount: count);
    }
    notifyListeners();
    return count;
  }

  /// Создание/редактирование магазина (витрины) через API
  /// (`POST /companies` / `PATCH /companies/:id`).
  Future<Company> saveCompany({
    String? id,
    required String name,
    required String category,
    required String description,
    String phone = '',
    String email = '',
    String website = '',
    String address = '',
    String city = '',
    String? logo,
    String? coverImage,
    Map<String, String> workingHours = const {},
  }) async {
    if (!isAuthed) throw ApiException('Войдите, чтобы управлять магазином');
    final trimmed = name.trim();
    final payload = <String, dynamic>{
      'name': trimmed,
      'slug': _slugify(trimmed.isEmpty ? 'shop' : trimmed),
      'description': description.trim(),
      if (category.trim().isNotEmpty) 'category': category.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'website': website.trim(),
      'address': address.trim(),
      'city': city.trim(),
      if (logo != null && logo.trim().isNotEmpty) 'logo': logo.trim(),
      if (coverImage != null && coverImage.trim().isNotEmpty) 'cover_image': coverImage.trim(),
      if (workingHours.isNotEmpty) 'working_hours': workingHours,
    };
    final row = id == null ? await api.createCompany(payload) : await api.updateCompany(id, payload);
    if (row['id'] == null) throw ApiException('Сервер не вернул данные магазина.');
    final saved = Company.fromJson(row);
    final idx = companies.indexWhere((c) => c.id == saved.id);
    if (idx >= 0) {
      companies = List<Company>.of(companies)..[idx] = saved;
    } else {
      companies = [saved, ...companies];
    }
    notifyListeners();
    return saved;
  }

  // ─────────────────────────────── Избранное ───────────────────────────────

  Future<void> toggleFavorite(String id) async {
    final was = favorites.contains(id);
    final generation = _sessionGeneration;
    final ownerId = user?.id;
    final prevFavorites = favorites;
    final prevListings = _favoriteListings;
    final next = Set<String>.of(favorites);
    List<Listing> nextList = List.of(_favoriteListings);
    if (was) {
      next.remove(id);
      nextList.removeWhere((l) => l.id == id);
    } else {
      next.add(id);
      final source = _findListingById(id);
      if (source != null) {
        nextList = [source, ...nextList.where((l) => l.id != id)];
      }
    }
    favorites = next;
    _favoriteListings = nextList;
    _favoritesRevision += 1;
    notifyListeners();
    await _persistFavorites();
    if (!was) unawaited(RuStoreReview.recordAction());
    if (isAuthed) {
      try {
        if (was) {
          await api.removeFavorite(id);
        } else {
          await api.addFavorite(id);
        }
      } catch (_) {
        // Сервер не принял изменение — откатываем оптимистичное состояние,
        // чтобы избранное в приложении совпадало с вебом и сервером.
        if (generation == _sessionGeneration && user?.id == ownerId) {
          favorites = prevFavorites;
          _favoriteListings = prevListings;
          _favoritesRevision += 1;
          notifyListeners();
          await _persistFavorites();
        }
      }
    }
  }

  // ─────────────────────────────── Авторизация ───────────────────────────────

  Future<void> signIn(String email, String password) async {
    final res = await api.login(email, password);
    final t = nonEmpty(res['token'] ?? res['access_token']);
    if (t == null) throw ApiException('Сервер не вернул токен авторизации.');
    final u = res['user'] is Map ? User.fromJson(ApiClient.asMap(res['user'])) : User(id: '', name: email, email: email);
    await _applyAuth(t, u);
  }

  /// Возвращает `true`, если требуется подтверждение e-mail кодом.
  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
    String? accountType,
    Map<String, dynamic>? company,
  }) async {
    final res = await api.register(name: name, email: email, password: password, phone: phone, accountType: accountType, company: company);
    final t = nonEmpty(res['token'] ?? res['access_token']);
    if (t != null) {
      final u = res['user'] is Map ? User.fromJson(ApiClient.asMap(res['user'])) : User(id: '', name: name, email: email, phone: phone);
      await _applyAuth(t, u);
      return false;
    }
    pendingEmail = email.trim();
    _pendingPassword = password;
    notifyListeners();
    return true;
  }

  Future<void> verifyEmail(String email, String code) async {
    final res = await api.verifyEmail(email, code);
    final t = nonEmpty(res['token'] ?? res['access_token']);
    if (t != null) {
      final u = res['user'] is Map ? User.fromJson(ApiClient.asMap(res['user'])) : User(id: '', name: email, email: email);
      await _applyAuth(t, u);
      return;
    }
    final pwd = _pendingPassword;
    if (pwd != null) {
      await signIn(email, pwd);
      return;
    }
    throw ApiException('E-mail подтверждён. Теперь войдите в аккаунт.');
  }

  Future<void> resendCode(String email) => api.resendCode(email);

  Future<void> forgotPassword(String email) => api.forgotPassword(email);

  Future<void> resetPassword(String token, String password) =>
      api.resetPassword(token, password);

  Future<void> _applyAuth(String t, User u) async {
    final generation = ++_sessionGeneration;
    token = t;
    api.token = t;
    user = u;
    pendingEmail = null;
    _pendingPassword = null;
    await _prefs?.setString('board_token', t);
    if (generation != _sessionGeneration) return;
    // У каждого аккаунта своё сохранённое избранное; затем его заменит
    // серверный список, чтобы удалённое в вебе не возвращалось.
    await _loadFavoritesForCurrentUser();
    if (generation != _sessionGeneration) return;
    connectWs();
    notifyListeners();
    await _syncUserContent(generation, u.id);
  }

  Future<void> signOut() async {
    final generation = ++_sessionGeneration;
    // Отвязываем push-токен ДО сброса сессии: иначе запрос уходит без
    // Authorization и устройство продолжает получать уведомления старого
    // аккаунта (актуально для общего устройства).
    final pt = pushToken;
    if (pt != null && pt.isNotEmpty && api.token != null) {
      unawaited(() async {
        try {
          await api.send('DELETE', '/auth/push-token', body: {'token': pt});
        } catch (_) {}
      }());
    }
    pushToken = null;
    if (token != null) {
      unawaited(api.logout());
    }
    token = null;
    user = null;
    api.token = null;
    disconnectWs();
    conversations = const [];
    conversationsLoaded = false;
    _messages.clear();
    notifications = const [];
    notificationsLoaded = false;
    notificationsHasMore = false;
    loadingMoreNotifications = false;
    _notificationsUnreadTotal = null;
    transactions = const [];
    walletLoaded = false;
    walletBalance = 0;
    favorites = <String>{};
    _favoriteListings = const [];
    _favoritesRevision += 1;
    if (generation != _sessionGeneration) return;
    await _prefs?.remove('board_token');
    if (generation != _sessionGeneration) return;
    // Возвращаем гостевые отметки этого устройства (если они были до входа).
    await _loadFavoritesForCurrentUser();
    if (generation != _sessionGeneration) return;
    notifyListeners();
  }

  Future<void> _syncUserContent(int generation, String userId) async {
    bool current() => generation == _sessionGeneration && token != null && user?.id == userId;
    if (!current()) return;
    try {
      final rows = await api.fetchUserListings(userId);
      if (!current()) return;
      final byId = {for (final l in listings) l.id: l};
      for (final l in rows.map(Listing.fromJson)) {
        byId[l.id] = l;
      }
      listings = byId.values.toList();
    } catch (_) {}
    if (!current()) return;
    final favRevision = _favoritesRevision;
    try {
      final rows = await api.fetchFavorites();
      if (!current()) return;
      // Если пользователь успел переключить избранное во время загрузки,
      // не затираем его свежий выбор устаревшим ответом.
      if (favRevision == _favoritesRevision) {
        final parsed = rows.map(Listing.fromJson).where((l) => l.id.isNotEmpty).toList();
        final byId = {for (final l in listings) l.id: l, for (final l in parsed) l.id: l};
        listings = byId.values.toList();
        _favoriteListings = parsed;
        favorites = parsed.map((l) => l.id).toSet();
        await _persistFavorites();
      }
    } catch (_) {}
    if (!current()) return;
    try {
      final rows = await api.fetchConversations();
      if (!current()) return;
      conversations = rows.map(Conversation.fromJson).toList();
      conversationsLoaded = true;
    } catch (_) {}
    if (!current()) return;
    try {
      final res = await api.fetchNotificationsPage(limit: notificationsPageSize, offset: 0);
      if (!current()) return;
      notifications = res.items.map(AppNotification.fromJson).toList();
      _notificationsUnreadTotal = res.unread;
      notificationsHasMore = res.items.length >= notificationsPageSize;
      notificationsLoaded = true;
    } catch (_) {}
    if (!current()) return;
    try {
      final w = await api.fetchWallet();
      if (!current()) return;
      final tx = w['transactions'] is List ? ApiClient.asList(w['transactions']) : ApiClient.asList(w);
      transactions = tx.map(WalletTransaction.fromJson).toList();
      walletBalance = asDouble(w['balance'] ?? w['wallet_balance'], 0);
      walletLoaded = true;
    } catch (_) {}
    if (!current()) return;
    notifyListeners();
  }

  Future<void> updateProfile({String? name, String? phone, String? city}) async {
    final current = user;
    if (current == null) return;
    final next = User(
      id: current.id, name: name ?? current.name, email: current.email, phone: phone ?? current.phone,
      role: current.role, city: city ?? current.city, avatar: current.avatar, isVerified: current.isVerified,
      companyId: current.companyId, companyName: current.companyName, createdAt: current.createdAt,
    );
    // Сначала сервер: при ошибке локальный профиль не должен выглядеть
    // сохранённым (раньше исключение проглатывалось и показывался успех).
    if (token != null) {
      await api.patchProfile({
        if (name != null) 'name': name,
        if (phone != null) 'phone': phone,
        if (city != null) 'city': city,
      });
    }
    user = next;
    notifyListeners();
  }

  // ─────────────────────────────── Сообщения ───────────────────────────────

  Future<void> ensureConversations() async {
    if (conversationsLoaded) return;
    if (token == null) {
      conversations = const [];
      conversationsLoaded = true;
      notifyListeners();
      return;
    }
    try {
      final rows = await api.fetchConversations();
      conversations = rows.map(Conversation.fromJson).toList();
    } catch (_) {
      conversations = const [];
    }
    conversationsLoaded = true;
    notifyListeners();
  }

  /// Повторно загрузить список диалогов с сервера.
  Future<void> reloadConversations() async {
    conversationsLoaded = false;
    await ensureConversations();
  }

  List<ChatMessage> messagesOf(String conversationId) => _messages[conversationId] ?? const [];

  Future<void> loadMessages(String conversationId) async {
    try {
      final rows = await api.fetchMessages(conversationId);
      _messages[conversationId] = rows.map((r) => ChatMessage.fromJson(r, currentUserId: user?.id)).toList();
      notifyListeners();
    } catch (_) {
      _messages.putIfAbsent(conversationId, () => const []);
    }
  }

  /// Полные данные диалога (`listing.category_name`, `listing.slug`, ...).
  Future<Conversation?> loadConversation(String id) async {
    try {
      final row = await api.fetchConversation(id);
      final conv = Conversation.fromJson(row);
      final idx = conversations.indexWhere((c) => c.id == conv.id);
      if (idx >= 0) {
        conversations = List<Conversation>.of(conversations)..[idx] = conv;
      } else {
        conversations = [conv, ...conversations];
      }
      notifyListeners();
      return conv;
    } catch (_) {
      return conversationById(id);
    }
  }

  List<Map<String, dynamic>> quickMessages = const [];

  Future<void> loadQuickMessages() async {
    try {
      quickMessages = await api.fetchQuickMessages();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> editMessage(String conversationId, String messageId, String text) async {
    final row = await api.editMessage(conversationId, messageId, text);
    final msg = ChatMessage.fromJson(row, currentUserId: user?.id);
    _messages[conversationId] = messagesOf(conversationId).map((m) => m.id == messageId ? msg : m).toList();
    notifyListeners();
  }

  Future<void> deleteMessage(String conversationId, String messageId) async {
    await api.deleteMessage(conversationId, messageId);
    _messages[conversationId] = messagesOf(conversationId).where((m) => m.id != messageId).toList();
    notifyListeners();
  }

  Future<void> sendMessage(
    String conversationId,
    String text, {
    List<int>? fileBytes,
    String? fileName,
    String? fileMime,
    int? durationSeconds,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && fileBytes == null) return;
    if (!isAuthed) throw ApiException('Войдите, чтобы отправить сообщение');
    final Map<String, dynamic> row = fileBytes != null
        ? await api.sendMessageWithAttachment(
            conversationId,
            body: trimmed,
            bytes: fileBytes,
            filename: fileName ?? 'file',
            mimeType: fileMime,
            durationSeconds: durationSeconds,
          )
        : await api.sendMessage(conversationId, trimmed);
    final msg = row['id'] != null
        ? ChatMessage.fromJson(row, currentUserId: user?.id)
        : ChatMessage(
            id: 'local-${DateTime.now().microsecondsSinceEpoch}',
            text: trimmed,
            isMine: true,
            createdAt: DateTime.now().toIso8601String(),
          );
    final list = List<ChatMessage>.of(messagesOf(conversationId))..add(msg);
    _messages[conversationId] = list;
    final preview = trimmed.isNotEmpty ? trimmed : (msg.hasVoice ? 'Голосовое сообщение' : (msg.attachments.isNotEmpty ? 'Вложение' : ''));
    conversations = conversations.map((c) => c.id == conversationId ? c.copyWith(preview: preview, updatedAt: msg.createdAt) : c).toList();
    notifyListeners();
  }

  Conversation? conversationById(String id) {
    for (final c in conversations) {
      if (c.id == id) return c;
    }
    return null;
  }

  void markConversationRead(String id) {
    conversations = conversations.map((c) => c.id == id ? c.copyWith(unreadCount: 0) : c).toList();
    notifyListeners();
    if (isAuthed) {
      unawaited(api.markConversationRead(id));
    }
  }

  // ─────────────────────────────── WebSocket ───────────────────────────────

  /// Адрес WS выводим из API_BASE_URL: `https://okiok.ru/api` → `wss://okiok.ru/ws`.
  String? get _wsUrl {
    final uri = Uri.tryParse(api.baseUrl);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$port/ws';
  }

  void connectWs() {
    if (!isAuthed || token == null) return;
    if (_ws != null || _wsReconnect?.isActive == true) return;
    final url = _wsUrl;
    if (url == null) return;
    // Токен передаём в Sec-WebSocket-Protocol, а не в query-строке:
    // сервер.accept только такой способ в проде.
    io.WebSocket.connect(url, protocols: ['access_token.$token']).then((socket) {
      if (!isAuthed || token == null) {
        socket.close();
        return;
      }
      _ws = socket;
      _wsAttempt = 0;
      _wsSend({'type': 'subscribe', 'channel': 'user', 'id': user?.id});
      if (_activeConversationId != null) _wsJoinConversation(_activeConversationId!);
      socket.listen(
        (raw) => _onWsMessage(raw.toString()),
        onError: (_) => _scheduleWsReconnect(),
        onDone: () {
          if (identical(_ws, socket)) _ws = null;
          _scheduleWsReconnect();
        },
        cancelOnError: true,
      );
    }).catchError((_) => _scheduleWsReconnect());
  }

  void _scheduleWsReconnect() {
    _ws = null;
    if (!isAuthed || token == null) return;
    _wsAttempt = (_wsAttempt + 1).clamp(1, 6);
    _wsReconnect?.cancel();
    _wsReconnect = Timer(Duration(seconds: 1 << (_wsAttempt - 1)), connectWs);
  }

  void disconnectWs() {
    _wsReconnect?.cancel();
    _wsReconnect = null;
    _ws?.close();
    _ws = null;
    _activeConversationId = null;
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _typingConversations.clear();
    _typingSentAt.clear();
  }

  void _wsSend(Map<String, dynamic> data) {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(data));
    } catch (_) {}
  }

  void _wsJoinConversation(String id) {
    _wsSend({'type': 'subscribe', 'channel': 'conversation', 'id': id});
  }

  void _wsLeaveConversation(String id) {
    _wsSend({'type': 'unsubscribe', 'channel': 'conversation', 'id': id});
  }

  /// Экран чата вызывает при открытии/закрытии: WS подписывается только
  /// на текущий диалог, не держа все комнаты сразу.
  void setActiveConversation(String? id) {
    final prev = _activeConversationId;
    if (prev == id) return;
    _activeConversationId = id;
    if (prev != null) {
      _wsLeaveConversation(prev);
      _clearTyping(prev);
    }
    if (id != null) _wsJoinConversation(id);
  }

  void _onWsMessage(String raw) {
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      data = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    final type = data['type'] ?? '';
    final convId = (data['conversationId'] ?? '').toString();
    if (convId.isEmpty) return;
    final uid = user?.id;
    if (type == 'typing') {
      final from = (data['userId'] ?? '').toString();
      if (from.isNotEmpty && from != (uid ?? '')) _onTypingEvent(convId);
      return;
    }
    if (type == 'new_message' && data['message'] is Map) {
      final msg = ChatMessage.fromJson(Map<String, dynamic>.from(data['message'] as Map), currentUserId: uid);
      final list = List<ChatMessage>.of(messagesOf(convId));
      if (!list.any((m) => m.id == msg.id)) {
        list.add(msg);
        _messages[convId] = list;
        final fromOther = msg.senderName != null || !msg.isMine;
        conversations = conversations.map((c) => c.id == convId
            ? c.copyWith(
                preview: msg.text.isNotEmpty ? msg.text : (msg.hasVoice ? 'Голосовое сообщение' : 'Вложение'),
                updatedAt: msg.createdAt,
                unreadCount: fromOther && _activeConversationId != convId ? c.unreadCount + 1 : c.unreadCount,
              )
            : c).toList();
        if (fromOther && _activeConversationId == convId) {
          unawaited(api.markConversationRead(convId));
        }
        notifyListeners();
      }
    } else if (type == 'message_updated' && data['message'] is Map) {
      final msg = ChatMessage.fromJson(Map<String, dynamic>.from(data['message'] as Map), currentUserId: uid);
      _messages[convId] = messagesOf(convId).map((m) => m.id == msg.id ? msg : m).toList();
      notifyListeners();
    } else if (type == 'message_deleted') {
      final id = (data['messageId'] ?? '').toString();
      _messages[convId] = messagesOf(convId).where((m) => m.id != id).toList();
      notifyListeners();
    }
  }

  /// Открыть чат по объявлению; возвращает id диалога.
  Future<String> startConversation(Listing listing) async {
    final existing = conversations.where((c) => c.listingId == listing.id).toList();
    if (existing.isNotEmpty) return existing.first.id;
    if (!isAuthed) throw ApiException('Войдите, чтобы написать продавцу');
    final remoteId = await api.findOrCreateConversation(listingId: listing.id, sellerId: listing.userId);
    if (remoteId == null) throw ApiException('Не удалось создать диалог. Попробуйте ещё раз.');
    final rows = await api.fetchConversations();
    conversations = rows.map(Conversation.fromJson).toList();
    conversationsLoaded = true;
    notifyListeners();
    unawaited(RuStoreReview.recordAction());
    return remoteId;
  }

  // ─────────────────────────────── Уведомления ───────────────────────────────

  Future<void> ensureNotifications() async {
    if (notificationsLoaded) return;
    if (token == null) {
      notifications = const [];
      _notificationsUnreadTotal = null;
      notificationsHasMore = false;
      notificationsLoaded = true;
      notifyListeners();
      return;
    }
    try {
      final res = await api.fetchNotificationsPage(limit: notificationsPageSize, offset: 0);
      notifications = res.items.map(AppNotification.fromJson).toList();
      _notificationsUnreadTotal = res.unread;
      notificationsHasMore = res.items.length >= notificationsPageSize;
    } catch (_) {
      notifications = const [];
      notificationsHasMore = false;
    }
    notificationsLoaded = true;
    notifyListeners();
  }

  /// Догрузить следующую страницу уведомлений (ленивый список).
  Future<void> loadMoreNotifications() async {
    if (loadingMoreNotifications || !notificationsHasMore || !isAuthed) return;
    final offset = notifications.length;
    loadingMoreNotifications = true;
    notifyListeners();
    try {
      final res = await api.fetchNotificationsPage(limit: notificationsMorePageSize, offset: offset);
      // Пока шёл запрос, список могли сбросить (выход/обновление) — не
      // приклеиваем старую страницу к новому списку.
      if (notifications.length != offset) return;
      final known = notifications.map((n) => n.id).toSet();
      final next = res.items.map(AppNotification.fromJson).where((n) => n.id.isEmpty || known.add(n.id));
      notifications = [...notifications, ...next];
      if (res.unread != null) _notificationsUnreadTotal = res.unread;
      if (res.items.length < notificationsMorePageSize) notificationsHasMore = false;
    } catch (_) {
      // Кнопка «Показать ещё» останется — можно повторить.
    } finally {
      loadingMoreNotifications = false;
      notifyListeners();
    }
  }

  void markNotificationRead(String id) {
    final target = notifications.where((n) => n.id == id).firstOrNull;
    notifications = notifications.map((n) => n.id == id ? n.copyWith(isRead: true) : n).toList();
    if (target != null && !target.isRead) {
      final total = _notificationsUnreadTotal;
      if (total != null && total > 0) _notificationsUnreadTotal = total - 1;
    }
    notifyListeners();
    if (isAuthed) {
      unawaited(api.markNotificationRead(id));
    }
  }

  void markAllNotificationsRead() {
    notifications = notifications.map((n) => n.copyWith(isRead: true)).toList();
    _notificationsUnreadTotal = 0;
    notifyListeners();
    if (isAuthed) {
      unawaited(api.markAllNotificationsRead());
    }
  }

  /// Обновить список уведомлений с сервера (например, после push или
  /// pull-to-refresh): сбрасывает пагинацию на первую страницу.
  Future<void> refreshNotifications() async {
    if (!isAuthed) return;
    try {
      final res = await api.fetchNotificationsPage(limit: notificationsPageSize, offset: 0);
      notifications = res.items.map(AppNotification.fromJson).toList();
      _notificationsUnreadTotal = res.unread;
      notificationsHasMore = res.items.length >= notificationsPageSize;
      notificationsLoaded = true;
      notifyListeners();
    } catch (_) {}
  }

  /// Завершает вход через MAX и применяет полученную сессию OkiOk.
  Future<Map<String, dynamic>> completeMaxAuth(String id, String token) async {
    final res = await api.maxAuthComplete(id, token);
    final t = nonEmpty(res['token']);
    final u = res['user'] is Map ? User.fromJson(ApiClient.asMap(res['user'])) : null;
    if (t != null && u != null) {
      await _applyAuth(t, u);
    }
    return res;
  }

  // ─────────────────────────── Уведомления (настройки) ───────────────────────────

  Map<String, bool> notificationSettings = const {};
  bool notificationSettingsLoaded = false;

  Future<void> ensureNotificationSettings() async {
    if (notificationSettingsLoaded || !isAuthed) return;
    try {
      final s = await api.fetchNotificationSettings();
      notificationSettings = {
        'email': asBool(s['email'] ?? true),
        'site': asBool(s['site'] ?? true),
      };
    } catch (_) {
      notificationSettings = const {};
    }
    notificationSettingsLoaded = true;
    notifyListeners();
  }

  Future<void> saveNotificationSetting(String key, bool value) async {
    final next = {...notificationSettings, key: value};
    notificationSettings = next;
    notifyListeners();
    try {
      await api.updateNotificationSettings(next);
    } catch (_) {
      // Локальное состояние остаётся; повторим при следующем изменении.
    }
  }

  // ─────────────────────────────── Кошелёк ───────────────────────────────

  /// Принудительно перечитывает кошелёк (например, после возврата с оплаты).
  Future<void> refreshWallet() async {
    walletLoaded = false;
    await ensureWallet();
  }

  Future<void> ensureWallet() async {
    if (walletLoaded) return;
    if (token == null) {
      transactions = const [];
      walletBalance = 0;
      walletLoaded = true;
      notifyListeners();
      return;
    }
    try {
      final w = await api.fetchWallet();
      final tx = w['transactions'] is List ? ApiClient.asList(w['transactions']) : ApiClient.asList(w);
      transactions = tx.map(WalletTransaction.fromJson).toList();
      walletBalance = asDouble(w['balance'] ?? w['wallet_balance'], 0);
    } catch (_) {
      transactions = const [];
      walletBalance = 0;
    }
    walletLoaded = true;
    notifyListeners();
  }

  // ─────────────────────────────── Кабинет ───────────────────────────────

  Future<void> deleteListing(String id) async {
    await api.deleteListing(id);
    await forgetListing(id);
  }

  List<Listing> get myListings {
    final uid = user?.id;
    if (uid == null) return const [];
    return listings.where((l) => l.userId == uid).toList();
  }

  // ─────────────────────────────── Публикация ───────────────────────────────

  Future<Listing> createListing({
    required String title,
    required String description,
    required double price,
    double? oldPrice,
    required Category category,
    required String city,
    String condition = '',
    String? phone,
    String? district,
    List<String> images = const [],
    bool hidePhone = false,
    String currency = 'RUB',
    String? videoUrl,
    Map<String, dynamic>? filters,
    bool isUrgent = false,
    bool isHighlighted = false,
    bool isFeatured = false,
    String status = 'pending',
  }) async {
    final video = videoUrl?.trim() ?? '';
    final payload = <String, dynamic>{
      'title': title.trim(),
      'description': description.trim(),
      'price': price,
      if (oldPrice != null && oldPrice > price) 'old_price': oldPrice,
      'currency': currency,
      'category_id': category.id,
      'city': city,
      'images': images,
      if (video.isNotEmpty) 'video_url': video,
      'status': status == 'draft' ? 'draft' : 'pending',
      'slug': _slugify(title),
      'condition': condition,
      'hide_phone': hidePhone,
      'type': 'regular',
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (district != null && district.trim().isNotEmpty) 'district': district.trim(),
      if (filters != null && filters.isNotEmpty) 'filters': filters,
      'is_urgent': isUrgent,
      'is_highlighted': isHighlighted,
      'is_featured': isFeatured,
    };

    Listing? created;
    final row = await api.createListing(payload);
    if (row['id'] != null) created = Listing.fromJson(row);
    if (created == null) throw ApiException('Сервер не вернул данные объявления.');
    if (video.isNotEmpty) {
      try {
        await api.saveListingVideo(created.id, video);
      } catch (_) {
        // Объявление сохранено — видео можно прикрепить повторно при редактировании.
      }
    }

    listings = [created, ...listings];
    if (created.isFeatured) featured = [created, ...featured];
    notifyListeners();
    unawaited(RuStoreReview.recordAction());
    return created;
  }

  /// Редактирование существующего объявления (локально + API при наличии сети).
  Future<Listing> updateListing(
    String id, {
    required String title,
    required String description,
    required double price,
    double? oldPrice,
    required Category category,
    required String city,
    String condition = '',
    String? phone,
    String? district,
    List<String> images = const [],
    bool isUrgent = false,
    bool isHighlighted = false,
    bool isFeatured = false,
    bool hidePhone = false,
    String? currency,
    String? videoUrl,
    Map<String, dynamic>? filters,
    String? status,
  }) async {
    final index = listings.indexWhere((l) => l.id == id);
    final prev = index >= 0 ? listings[index] : null;
    final nextCurrency = currency ?? prev?.currency ?? 'RUB';
    final video = videoUrl?.trim() ?? '';
    final nextStatus = status ?? (prev?.status == 'draft' ? 'draft' : 'pending');
    final row = await api.updateListing(id, {
      'title': title.trim(),
      'description': description.trim(),
      'price': price,
      'old_price': oldPrice != null && oldPrice > price ? oldPrice : null,
      'currency': nextCurrency,
      'category_id': category.id,
      'city': city,
      'images': images,
      if (video.isNotEmpty) 'video_url': video,
      'status': nextStatus == 'draft' ? 'draft' : 'pending',
      'condition': condition,
      // Пустая строка (как в вебе) очищает телефон; null сервер трактует
      // как «не менять поле».
      'phone': phone ?? '',
      'district': district,
      'hide_phone': hidePhone,
      'type': prev?.type ?? 'regular',
      if (filters != null && filters.isNotEmpty) 'filters': filters,
      'is_urgent': isUrgent,
      'is_highlighted': isHighlighted,
      'is_featured': isFeatured,
    });
    if (video.isNotEmpty) {
      try {
        await api.saveListingVideo(id, video);
      } catch (_) {
        // Объявление сохранено — видео можно прикрепить повторно при редактировании.
      }
    }
    final updated = Listing(
      id: id,
      title: title.trim(),
      slug: nonEmpty(row['slug']) ?? prev?.slug ?? '${_slugify(title)}-${DateTime.now().millisecondsSinceEpoch % 100000}',
      description: description.trim(),
      price: price,
      currency: nextCurrency,
      categoryId: category.id,
      categoryName: category.name,
      categorySlug: category.slug,
      city: city,
      district: district,
      images: images,
      status: nonEmpty(row['status']) ?? prev?.status ?? 'pending',
      userId: prev?.userId ?? user?.id ?? '',
      sellerName: prev?.sellerName ?? user?.name ?? 'Продавец',
      phone: phone,
      hidePhone: hidePhone,
      viewsCount: prev?.viewsCount ?? 0,
      condition: condition,
      isFeatured: isFeatured,
      isHighlighted: isHighlighted,
      isUrgent: isUrgent,
      type: prev?.type ?? 'regular',
      createdAt: prev?.createdAt ?? DateTime.now().toIso8601String(),
      companyId: prev?.companyId,
      companyName: prev?.companyName,
      companySlug: prev?.companySlug,
      companyLogo: prev?.companyLogo,
      facts: [
        if (condition.isNotEmpty) ListingFact(label: 'Состояние', value: condition == 'new' ? 'Новое' : 'Хорошее'),
        if (district != null && district.isNotEmpty) ListingFact(label: 'Район', value: district),
      ],
      isShopProduct: prev?.isShopProduct ?? false,
    );
    if (index >= 0) {
      listings = [...listings]..[index] = updated;
      featured = featured.map((l) => l.id == id ? updated : l).toList();
    } else {
      listings = [updated, ...listings];
    }
    notifyListeners();
    return updated;
  }

  String _slugify(String text) {
    const ru = {
      'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e',
      'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
      'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
      'ф': 'f', 'х': 'h', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch', 'ъ': '',
      'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
    };
    final lower = text.toLowerCase();
    final out = StringBuffer();
    for (final ch in lower.split('')) {
      out.write(ru[ch] ?? ch);
    }
    return out
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'-+'), '-');
  }
}

extension ConversationCopy on Conversation {
  Conversation copyWith({String? preview, int? unreadCount, String? updatedAt}) => Conversation(
        id: id, title: title, avatar: avatar, preview: preview ?? this.preview,
        unreadCount: unreadCount ?? this.unreadCount, updatedAt: updatedAt ?? this.updatedAt,
        isSupport: isSupport, isOnline: isOnline, listingId: listingId,
        listingTitle: listingTitle, listingImage: listingImage,
        buyerId: buyerId, sellerId: sellerId,
        categoryName: categoryName, listingSlug: listingSlug,
        listingPrice: listingPrice, listingCurrency: listingCurrency,
        otherUserId: otherUserId, subject: subject,
      );
}

extension AppNotificationCopy on AppNotification {
  AppNotification copyWith({bool? isRead}) => AppNotification(
        id: id, title: title, body: body, createdAt: createdAt,
        isRead: isRead ?? this.isRead, type: type, link: link,
      );
}
