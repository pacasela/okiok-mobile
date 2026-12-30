import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rustore_update/flutter_rustore_update.dart';
import 'package:provider/provider.dart';

import 'core/app_config.dart';
import 'data/models.dart';
import 'core/push.dart';
import 'core/rustore_review.dart';
import 'core/rustore_update.dart';
import 'widgets/ads.dart';
import 'widgets/common.dart';
import 'pages/admin/admin_page.dart';
import 'pages/auth_page.dart';
import 'pages/catalog_page.dart';
import 'pages/chat_page.dart';
import 'pages/company_page.dart';
import 'pages/company_workspace_page.dart';
import 'pages/create_listing_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/home_page.dart';
import 'pages/listing_detail_page.dart';
import 'pages/messages_page.dart';
import 'pages/not_found_page.dart';
import 'pages/notifications_page.dart';
import 'pages/payment_result_page.dart';
import 'pages/pricing_page.dart';
import 'pages/reset_password_page.dart';
import 'pages/saved_searches_page.dart';
import 'pages/search_page.dart';
import 'pages/seo_landing_page.dart';
import 'pages/shops_page.dart';
import 'pages/verify_email_page.dart';
import 'pages/static_page.dart';
import 'pages/store_page.dart';
import 'pages/stores_page.dart';
import 'pages/wallet_page.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'theme/tokens.dart';

/// Корневое приложение OkiOk — перенос `App.tsx` (маршрутизация, тема,
/// полноэкранный лоадер до инициализации состояния).
class OkiApp extends StatefulWidget {
  const OkiApp({super.key});

  @override
  State<OkiApp> createState() => _OkiAppState();
}

class _OkiAppState extends State<OkiApp> {
  Timer? _splashTimer;
  Timer? _splashMaxTimer;
  bool _splashDone = false;
  // Страховка от бесконечного сплэша при очень медленной сети: даже если
  // первая загрузка главной ещё не завершилась, через 10 секунд показываем
  // приложение (там уже будет скелетон/ошибка с кнопкой «Повторить»).
  bool _splashTimedOut = false;

  // Наблюдатель навигации для условий показа рекламных попапов.
  AdRouteObserver? _adRouteObserver;

  // RuStore In-app Updates
  bool _updateCheckStarted = false;
  bool _updateDialogOpen = false;
  bool _installDialogOpen = false;
  bool _installPrompted = false;
  bool _updateDownloadStarted = false;

  @override
  void initState() {
    super.initState();
    // Сплэш держим не меньше положенного, чтобы анимация успела
    // проиграться, как в приложениях крупных компаний.
    _splashTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _splashDone = true);
    });
    _splashMaxTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _splashTimedOut = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      OkiPush.init(context.read<AppState>(), (link) {
        unawaited(_openPushLink(link));
      });
    });
    // RuStore Review: инициализация плагина; сам показ — после полезных
    // действий пользователя (см. RuStoreReview.recordAction).
    unawaited(RuStoreReview.init());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _adRouteObserver ??= AdRouteObserver(context.read<AppState>().ads);
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _splashMaxTimer?.cancel();
    unawaited(RuStoreUpdate.dispose());
    super.dispose();
  }

  // ─────────────────────── RuStore In-app Updates ───────────────────────

  /// Контекст под MaterialApp (тема/навигатор) для диалогов и тостов.
  BuildContext? get _overlayContext => okiNavigatorKey.currentState?.overlay?.context;

  Future<void> _initRuStoreUpdate() async {
    if (!mounted) return;
    RuStoreUpdate.listen(
      onState: _onUpdateState,
      onError: (_) {},
    );
    final info = await RuStoreUpdate.info();
    if (!mounted || info == null) return;
    await _handleUpdateInfo(info);
  }

  Future<void> _handleUpdateInfo(UpdateInfo info) async {
    final availability = info.updateAvailabilityValue;
    final status = info.installStatusValue;
    if (availability == UpdateAvailability.available) {
      if (status == InstallStatus.downloaded) {
        await _promptInstallDownloaded();
      } else {
        await _promptUpdateAvailable();
      }
    } else if (availability == UpdateAvailability.inProgress && status == InstallStatus.downloaded) {
      await _promptInstallDownloaded();
    }
  }

  Future<void> _promptUpdateAvailable() async {
    if (!mounted || _updateDialogOpen || _installDialogOpen) return;
    final ctx = _overlayContext;
    if (ctx == null) return;
    _updateDialogOpen = true;
    final c = ctx.oki;
    final action = await showDialog<String>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Icon(Icons.system_update_rounded, size: 21, color: c.onContainer),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Доступно обновление',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text),
              ),
            ),
          ],
        ),
        content: Text(
          'Вышла новая версия OkiOk. Обновите приложение, чтобы получить исправления и улучшения.',
          style: TextStyle(fontSize: 14, height: 1.45, color: c.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogCtx).pop('later'), child: const Text('Позже')),
          FilledButton(onPressed: () => Navigator.of(dialogCtx).pop('update'), child: const Text('Обновить')),
        ],
      ),
    );
    _updateDialogOpen = false;
    if (action == 'update') await _downloadUpdate();
  }

  Future<void> _downloadUpdate() async {
    if (_updateDownloadStarted) return;
    _updateDownloadStarted = true;
    final res = await RuStoreUpdate.download();
    if (!mounted) return;
    if (res != null && res.code == ACTIVITY_RESULT_OK) {
      _showUpdateNotice('Загрузка обновления началась…');
      return;
    }
    _updateDownloadStarted = false;
    if (res == null) {
      _showUpdateNotice('Не удалось запустить обновление. Попробуйте позже.');
    }
    // ACTIVITY_RESULT_CANCELED — пользователь отказался в UI RuStore.
  }

  void _onUpdateState(RequestResponse state) {
    if (!mounted) return;
    switch (state.installStatusValue) {
      case InstallStatus.downloaded:
        _updateDownloadStarted = false;
        if (!_updateDialogOpen) unawaited(_promptInstallDownloaded());
        break;
      case InstallStatus.failed:
        _updateDownloadStarted = false;
        final err = state.installError;
        debugPrint('[rustore-update] install failed: ${err.name} (${state.installErrorCode})');
        if (err != RustoreUpdateError.aborted) {
          _showUpdateNotice('Не удалось загрузить обновление (код ${state.installErrorCode}).');
        }
        break;
      case InstallStatus.unknown:
      case InstallStatus.downloading:
      case InstallStatus.installing:
      case InstallStatus.pending:
        break;
    }
  }

  Future<void> _promptInstallDownloaded() async {
    if (!mounted || _installDialogOpen || _installPrompted) return;
    final ctx = _overlayContext;
    if (ctx == null) return;
    _installPrompted = true;
    _installDialogOpen = true;
    final c = ctx.oki;
    final action = await showDialog<String>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Icon(Icons.system_update_alt_rounded, size: 21, color: c.onContainer),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Обновление скачано',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text),
              ),
            ),
          ],
        ),
        content: Text(
          'Установите новую версию OkiOk — приложение перезапустится автоматически.',
          style: TextStyle(fontSize: 14, height: 1.45, color: c.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogCtx).pop('later'), child: const Text('Позже')),
          FilledButton(onPressed: () => Navigator.of(dialogCtx).pop('install'), child: const Text('Установить')),
        ],
      ),
    );
    _installDialogOpen = false;
    if (action == 'install') {
      final ok = await RuStoreUpdate.completeUpdateFlexible();
      if (!ok && mounted) {
        _showUpdateNotice('Не удалось запустить установку обновления.');
      }
    }
  }

  void _showUpdateNotice(String message) {
    final ctx = _overlayContext;
    if (ctx == null) return;
    showOkiToast(ctx, message);
  }

  /// Переход по ссылке из push-уведомления (например, `/messages/cv1`).
  Future<void> _openPushLink(String link) async {
    final path = link.trim();
    if (path.isEmpty) return;
    final state = context.read<AppState>();
    if (!state.initialized) {
      try {
        await state.initializedFuture.timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    final protected = path.startsWith('/messages') ||
        path.startsWith('/dashboard') ||
        path.startsWith('/wallet') ||
        path.startsWith('/create') ||
        path.startsWith('/edit') ||
        path == '/admin' ||
        path.startsWith('/admin/') ||
        path.startsWith('/admin?');
    // Холодный старт по push: профиль по сохранённому токену ещё может
    // грузиться — ждём его, чтобы не отправить админа на экран входа.
    if (protected && !state.isLoggedIn && state.isAuthed) {
      try {
        await state.sessionRestored.timeout(const Duration(seconds: 15));
      } catch (_) {}
    }
    if (!mounted) return;
    final nav = okiNavigatorKey.currentState;
    if (nav == null) return;
    if (path == '/') {
      nav.popUntil((r) => r.isFirst);
      return;
    }
    if (protected && !state.isLoggedIn) {
      nav.pushNamed('/signin', arguments: {'next': path});
      return;
    }
    nav.pushNamed(path);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return MaterialApp(
      title: 'OkiOk',
      navigatorKey: okiNavigatorKey,
      scaffoldMessengerKey: okiMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: buildOkiTheme(state.theme),
      themeMode: ThemeMode.light,
      initialRoute: '/',
      navigatorObservers: [if (_adRouteObserver != null) _adRouteObserver!],
      onGenerateRoute: (settings) => _buildRoute(settings),
      onUnknownRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const NotFoundPage(),
      ),
      builder: (context, child) {
        // Сплэш рисуется ПОВЕРХ приложения: главная стартует в фоне ещё до
        // первого кадра и успевает загрузить объявления/магазины, пока идёт
        // анимация. Сплэш уходит только после первой загрузки главной (или по
        // таймауту-страховке), чтобы не показывать скелетоны после него.
        // Ждём не только JSON главной, но и декодирование первых картинок
        // (обложки магазинов, карточки ленты, VIP) — иначе после сплэша они
        // продолжают подгружаться на глазах. Страховка по таймауту остаётся.
        final waitingHome = (!state.homeLoadedOnce || !state.homeImagesReady) && !_splashTimedOut;
        final showSplash = !state.initialized || !_splashDone || waitingHome;
        // Проверка обновлений RuStore — один раз после сплэша.
        if (state.initialized && _splashDone && !_updateCheckStarted) {
          _updateCheckStarted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_initRuStoreUpdate());
          });
        }
        // Пока идёт тёмный сплэш — светлые иконки статус-бара; после него —
        // по выбранной теме (light/graphite/slate).
        final darkBars = showSplash || state.theme != ThemeVariant.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: okiSystemUiOverlayStyle(dark: darkBars),
          child: Stack(
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  final metrics = notification.metrics;
                  if (metrics.axis == Axis.vertical && metrics.maxScrollExtent > 0) {
                    final pct = ((metrics.pixels / metrics.maxScrollExtent) * 100).clamp(0, 100).round();
                    context.read<AppState>().ads.setScrollPercent(pct);
                  }
                  return false;
                },
                child: child ?? const SizedBox.shrink(),
              ),
              Positioned.fill(
                child: AbsorbPointer(
                  absorbing: showSplash,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: showSplash
                        ? const OkiFullScreenLoader(key: ValueKey('oki-splash'))
                        : const SizedBox.shrink(key: ValueKey('oki-splash-gone')),
                  ),
                ),
              ),
              // Глобальный слой рекламных попапов (модуль ads) — только после
              // сплэша и инициализации, по условиям и частоте из админки.
              Positioned.fill(
                child: AdPopupLayer(enabled: !showSplash),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────── Маршруты ───────────────────────────────

Map<String, dynamic> _argumentsOf(RouteSettings settings) {
  final raw = settings.arguments;
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

bool _flag(Object? value) => value == true || value == 'true' || value == '1';

String _string(Object? value) => value == null ? '' : value.toString();

/// Параметры поиска из query-строки ссылки. Принимает и веб-формат
/// (`price_min`, `price_max`, `company_only`, `condition`, `seller`,
/// `verified`), и прежние мобильные имена (`minPrice`, `maxPrice`, `company`).
Map<String, dynamic> searchArgsFromQuery(
  Map<String, String> query, {
  Map<String, dynamic> extra = const {},
}) {
  final priceMin = _string(query['price_min']).isNotEmpty
      ? _string(query['price_min'])
      : (_string(query['min']).isNotEmpty ? _string(query['min']) : _string(query['minPrice']));
  final priceMax = _string(query['price_max']).isNotEmpty
      ? _string(query['price_max'])
      : (_string(query['max']).isNotEmpty ? _string(query['max']) : _string(query['maxPrice']));
  final companyOnly = _flag(query['company_only']) ||
      _flag(query['company']) ||
      _flag(query['companyOnly']);
  return <String, dynamic>{
    if (_string(query['q']).isNotEmpty) 'query': query['q'],
    if (_string(query['query']).isNotEmpty) 'query': query['query'],
    if (_string(query['city']).isNotEmpty) 'city': query['city'],
    'sort': _string(query['sort']).isNotEmpty ? query['sort'] : 'new',
    if (_flag(query['featured'])) 'featured': true,
    if (companyOnly) 'companyOnly': true,
    if (_string(query['company']).isNotEmpty && !companyOnly) 'companyId': query['company'],
    if (_flag(query['verified'])) 'verifiedOnly': true,
    if (_string(query['condition']).isNotEmpty) 'condition': query['condition'],
    if (_string(query['seller']).isNotEmpty) 'seller': query['seller'],
    if (_flag(query['filters']) || query['filters'] == 'open') 'openFilters': true,
    if (_string(query['title']).isNotEmpty) 'title': query['title'],
    if (_string(query['category']).isNotEmpty) 'categorySlug': query['category'],
    if (priceMin.isNotEmpty) 'minPrice': priceMin,
    if (priceMax.isNotEmpty) 'maxPrice': priceMax,
    ...extra,
  };
}

/// `/category/:slug`, `/product/:slug` → сегменты, либо `null`.
List<String>? _segmentsOf(String path) {
  final clean = path.replaceAll(RegExp(r'/+'), '/');
  final parts = clean.split('/').where((s) => s.isNotEmpty).map(Uri.decodeComponent).toList();
  return parts.isEmpty ? null : parts;
}

Route<dynamic> _buildRoute(RouteSettings settings) {
  final rawName = (settings.name ?? '/').trim();
  final uri = Uri.tryParse(rawName.isEmpty ? '/' : rawName) ?? Uri(path: '/');
  final query = uri.queryParameters;
  final path = uri.path.isEmpty ? '/' : (uri.path.length > 1 ? uri.path.replaceFirst(RegExp(r'/+$'), '') : uri.path);
  final segments = _segmentsOf(path) ?? const <String>[];
  final arguments = _argumentsOf(settings);

  Widget page;
  final nextRoute = _string(arguments['next']).isNotEmpty ? _string(arguments['next']) : null;

  bool isPath(String p) => path == p;

  if (path == '/' || segments.isEmpty) {
    page = const HomePage();
  } else if (isPath('/signin')) {
    page = AuthPage(mode: 'signin', nextRoute: nextRoute);
  } else if (isPath('/signup')) {
    page = AuthPage(mode: 'signup', nextRoute: nextRoute);
  } else if (isPath('/forgot')) {
    page = AuthPage(mode: 'forgot', nextRoute: nextRoute);
  } else if (isPath('/reset-password')) {
    // Ссылка из письма: /reset-password?token=... (в т.ч. старый hash-формат).
    page = ResetPasswordPage(token: _string(query['token']).isNotEmpty ? _string(query['token']) : _string(arguments['token']));
  } else if (isPath('/verify-email')) {
    // Ссылка из письма: ?token=... (новый формат) или ?email=...&code=... (старый).
    page = VerifyEmailPage(
      token: _string(query['token']).isNotEmpty ? _string(query['token']) : _string(arguments['token']),
      email: _string(query['email']).isNotEmpty ? _string(query['email']) : _string(arguments['email']),
      code: _string(query['code']).isNotEmpty ? _string(query['code']) : _string(arguments['code']),
    );
  } else if (isPath('/payment-success')) {
    page = const PaymentResultPage(success: true);
  } else if (isPath('/payment-error')) {
    page = const PaymentResultPage(success: false);
  } else if (isPath('/search')) {
    page = SearchPage(args: searchArgsFromQuery(query, extra: arguments));
  } else if (isPath('/saved-searches')) {
    page = const SavedSearchesPage();
  } else if (segments.length == 2 && segments[0] == 'category') {
    final slug = segments[1];
    page = SearchPage(args: searchArgsFromQuery(query, extra: {'categorySlug': slug, ...arguments}));
  } else if (segments.length == 2 && segments[0] == 'product') {
    page = ListingDetailPage(slug: segments[1]);
  } else if (segments.length == 2 && segments[0] == 'l') {
    page = SeoLandingPage(slug: segments[1]);
  } else if (isPath('/create')) {
    page = const _AuthGate(nextRoute: '/create', child: CreateListingPage());
  } else if (segments.length == 2 && segments[0] == 'edit') {
    page = _AuthGate(nextRoute: '/edit/${segments[1]}', child: CreateListingPage(editId: segments[1]));
  } else if (segments.length == 2 && segments[0] == 'promote') {
    page = PricingPage(promoteId: segments[1]);
  } else if (isPath('/pricing')) {
    page = PricingPage(initialTab: query['tab'] == 'company' ? 'company' : null);
  } else if (isPath('/contacts') || isPath('/offer') || isPath('/privacy') || isPath('/user-agreement') || isPath('/rules')) {
    page = StaticPage(path: path);
  } else if (isPath('/catalog')) {
    page = const CatalogPage();
  } else if (segments.length == 3 && segments[0] == 'company' && segments[1] == 'join') {
    page = CompanyJoinPage(code: segments[2]);
  } else if (segments.length == 4 && segments[0] == 'company' && segments[2] == 'join') {
    // Веб-ссылка приглашения: /company/<companyId>/join/<code>.
    page = CompanyJoinPage(code: segments[3]);
  } else if (segments.length == 2 && segments[0] == 'company' && segments[1] == 'edit') {
    page = const CompanyEditPage();
  } else if (segments.length == 2 && segments[0] == 'company') {
    page = CompanyProfilePage(slug: segments[1]);
  } else if (isPath('/stores')) {
    page = StoresPage(initialQuery: _string(arguments['query'] ?? query['q']));
  } else if (segments.length == 2 && segments[0] == 'store') {
    page = StorePage(userId: segments[1]);
  } else if (isPath('/shops')) {
    final story = _string(query['story']).isNotEmpty ? query['story'] : (arguments['story'] as String?);
    page = ShopsPage(startStoryId: story);
  } else if (isPath('/messages')) {
    page = MessagesPage(initialTab: query['tab'] == 'support' ? 'support' : 'selling');
  } else if (segments.length == 2 && segments[0] == 'messages') {
    page = ChatPage(
      conversationId: segments[1],
      conversation: arguments['conversation'] is Conversation ? arguments['conversation'] as Conversation : null,
    );
  } else if (isPath('/support')) {
    page = const MessagesPage(initialTab: 'support');
  } else if (segments.length == 2 && segments[0] == 'support') {
    page = ChatPage(conversationId: segments[1], isSupport: true);
  } else if (isPath('/notifications')) {
    page = const NotificationsPage();
  } else if (segments[0] == 'admin') {
    page = AdminPage(
      section: segments.length > 1 ? segments[1] : 'dashboard',
      argId: segments.length > 2 ? segments[2] : null,
    );
  } else if (isPath('/wallet')) {
    page = const WalletPage();
  } else if (isPath('/dashboard')) {
    page = const DashboardPage();
  } else if (segments.first == 'dashboard') {
    final sub = segments.length > 1 ? segments[1] : '';
    switch (sub) {
      case 'listings':
        page = DashboardPage(initialTab: 'listings', initialFilter: _string(query['status']).isNotEmpty ? query['status']! : 'all');
      case 'favorites':
        page = const DashboardPage(initialTab: 'favorites');
      case 'stories':
        page = const DashboardPage(initialTab: 'stories');
      case 'services':
        page = const DashboardPage(initialTab: 'services');
      case 'shop-promo':
        page = const DashboardPage(initialTab: 'services');
      case 'reviews':
        page = const DashboardPage(initialTab: 'reviews');
      case 'profile':
        page = const DashboardPage(initialTab: 'profile');
      case 'shop':
        page = const DashboardPage(initialTab: 'shop');
      case 'workspace':
        page = const CompanyWorkspacePage();
      case 'company':
        page = const CompanyEditPage();
      default:
        page = const DashboardPage();
    }
  } else if (isPath('/company')) {
    page = const CompanyEditPage();
  } else {
    page = const NotFoundPage();
  }

  return MaterialPageRoute<void>(settings: settings, builder: (_) => page);
}

/// Гард гостя для защищённых экранов (`/create`, `/edit/:id`):
/// пока не выполнен вход — заменяет маршрут на `/signin?next=...`.
class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.nextRoute, required this.child});

  final String nextRoute;
  final Widget child;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _redirecting = false;

  void _redirectIfNeeded() {
    if (!mounted || _redirecting) return;
    final state = context.read<AppState>();
    if (!state.initialized) return;
    if (state.isLoggedIn) return;
    _redirecting = true;
    Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': widget.nextRoute});
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.select<AppState, bool>((s) => s.isLoggedIn);
    if (!loggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _redirectIfNeeded());
      return const OkiFullScreenLoader();
    }
    return widget.child;
  }
}

// ─────────────────────────── Полноэкранный лоадер ───────────────────────────

/// Экран старта OkiOk: фирменный градиент, знак приложения с пульсирующим
/// ореолом, словесный логотип и бегущая полоса загрузки.
class OkiFullScreenLoader extends StatefulWidget {
  const OkiFullScreenLoader({super.key});

  @override
  State<OkiFullScreenLoader> createState() => _OkiFullScreenLoaderState();
}

class _OkiFullScreenLoaderState extends State<OkiFullScreenLoader> with TickerProviderStateMixin {
  static const Color _bgTop = Color(0xFF081226);
  static const Color _bgMid = Color(0xFF0E2F6E);

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..forward();

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat(reverse: true);

  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  /// Общая «атмосферная» анимация: парение знака, вращение ободка, снег.
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  /// Бегущие точки у надписи «Загрузка».
  late final AnimationController _dots = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    _intro.dispose();
    _pulse.dispose();
    _slide.dispose();
    _ambient.dispose();
    _dots.dispose();
    super.dispose();
  }

  Widget _mark() {
    return SizedBox(
      width: 148,
      height: 148,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ScaleTransition(
            scale: Tween<double>(begin: 1.0, end: 1.18).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
            child: FadeTransition(
              opacity: Tween<double>(begin: 0.55, end: 0.25).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [Color(0x552F8BFF), Color(0x002F8BFF)]),
                ),
              ),
            ),
          ),
          // Появление: лёгкий поворот и масштаб с упругим завершением.
          AnimatedBuilder(
            animation: _intro,
            builder: (context, child) {
              final v = Interval(0.0, 0.6, curve: Curves.easeOutBack).transform(_intro.value);
              return Transform.rotate(
                angle: (1 - v) * -0.08,
                child: Transform.scale(scale: 0.82 + 0.18 * v, child: child),
              );
            },
            // «Дыхание» иконки.
            child: ScaleTransition(
              scale: Tween<double>(begin: 1.0, end: 1.035).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
              child: Container(
                width: 116,
                height: 116,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(color: const Color(0x662F6BFF), blurRadius: 42, spreadRadius: 2, offset: const Offset(0, 18)),
                    BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        'assets/branding/app_icon.png',
                        key: const ValueKey('oki-splash-icon'),
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                      ),
                      // Пробегающий блик.
                      AnimatedBuilder(
                        animation: _slide,
                        builder: (context, _) {
                          final x = -1.15 + 2.3 * Curves.easeInOut.transform(_slide.value);
                          return FractionallySizedBox(
                            alignment: Alignment(x, 0),
                            widthFactor: 0.34,
                            child: Transform.rotate(
                              angle: 0.28,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white.withValues(alpha: 0),
                                      Colors.white.withValues(alpha: 0.30),
                                      Colors.white.withValues(alpha: 0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressBar() {
    return SizedBox(
      width: 156,
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: AnimatedBuilder(
          animation: _slide,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_slide.value);
            return LayoutBuilder(
              builder: (context, box) {
                final segment = box.maxWidth * 0.42;
                final left = -segment + (box.maxWidth + segment) * t;
                return Stack(
                  children: [
                    Positioned.fill(child: Container(color: Colors.white.withValues(alpha: 0.10))),
                    Positioned(
                      left: left,
                      top: 0,
                      bottom: 0,
                      width: segment,
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0x006DB4FF), Color(0xFF6DB4FF), Colors.white, Color(0xFF6DB4FF), Color(0x006DB4FF)],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Animation<double> stage(double begin, double end, [Curve curve = Curves.easeOut]) =>
        CurvedAnimation(parent: _intro, curve: Interval(begin, end, curve: curve));
    final fade = stage(0.0, 0.45);
    final rise = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
        .animate(stage(0.0, 0.55, Curves.easeOutCubic));
    final scale = Tween<double>(begin: 0.94, end: 1.0)
        .animate(stage(0.0, 0.6, Curves.easeOutBack));

    return Material(
      color: _bgTop,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_bgTop, _bgMid, _bgTop],
            stops: [0.0, 0.48, 1.0],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -140,
              left: -60,
              right: -60,
              child: IgnorePointer(
                child: Container(
                  height: 380,
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(colors: [Color(0x442F8BFF), Color(0x002F8BFF)]),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _ambient,
                  builder: (context, _) => CustomPaint(painter: _SnowPainter(_ambient.value)),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: Semantics(
                  label: 'Загрузка',
                  liveRegion: true,
                  child: FadeTransition(
                    opacity: fade,
                    child: SlideTransition(
                      position: rise,
                      child: ScaleTransition(
                        scale: scale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _ambient,
                              builder: (context, child) => Transform.translate(
                                offset: Offset(0, math.sin(_ambient.value * 2 * math.pi) * 4),
                                child: child,
                              ),
                              child: _mark(),
                            ),
                            const SizedBox(height: 22),
                            FadeTransition(
                              opacity: stage(0.3, 0.8),
                              child: SlideTransition(
                                position: Tween<Offset>(begin: const Offset(0, 0.14), end: Offset.zero)
                                    .animate(stage(0.3, 0.8, Curves.easeOutCubic)),
                                child: Text(
                                  'Доска объявлений',
                                  style: TextStyle(
                                    fontSize: 14,
                                    letterSpacing: 0.2,
                                    color: Colors.white.withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 30),
                            FadeTransition(opacity: stage(0.5, 1.0), child: _progressBar()),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Загрузка',
                                  style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.5)),
                                ),
                                const SizedBox(width: 4),
                                AnimatedBuilder(
                                  animation: _dots,
                                  builder: (context, _) => Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (var i = 0; i < 3; i++)
                                        Container(
                                          width: 3.5,
                                          height: 3.5,
                                          margin: const EdgeInsets.only(left: 2.5),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white.withValues(
                                              alpha: 0.2 +
                                                  0.55 *
                                                      (0.5 +
                                                          0.5 *
                                                              math.sin(_dots.value * 2 * math.pi - i * 0.9)),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 18,
              child: SafeArea(
                top: false,
                child: Text(
                  AppConfig.siteHost.isEmpty ? 'OkiOk' : AppConfig.siteHost,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, letterSpacing: 0.4, color: Colors.white.withValues(alpha: 0.28)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Медленно падающие снежинки на фоне экрана загрузки.
class _SnowPainter extends CustomPainter {
  _SnowPainter(this.t);

  final double t;

  static final List<_Flake> _flakes = List<_Flake>.generate(18, (i) {
    final rnd = math.Random(i * 13 + 7);
    return _Flake(
      x: rnd.nextDouble(),
      y: rnd.nextDouble(),
      speed: 0.25 + rnd.nextDouble() * 0.6,
      radius: 0.8 + rnd.nextDouble() * 1.8,
      sway: rnd.nextDouble() * math.pi * 2,
      opacity: 0.06 + rnd.nextDouble() * 0.16,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final f in _flakes) {
      final y = ((f.y + t * f.speed) % 1.0) * size.height;
      final x = (f.x + math.sin(t * math.pi * 2 + f.sway) * 0.015) * size.width;
      canvas.drawCircle(
        Offset(x, y),
        f.radius,
        Paint()..color = Colors.white.withValues(alpha: f.opacity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => oldDelegate.t != t;
}

class _Flake {
  const _Flake({
    required this.x,
    required this.y,
    required this.speed,
    required this.radius,
    required this.sway,
    required this.opacity,
  });

  final double x;
  final double y;
  final double speed;
  final double radius;
  final double sway;
  final double opacity;
}
