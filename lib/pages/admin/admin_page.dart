import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../core/formatters.dart';
import '../../state/app_state.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import '../chat_page.dart';
import 'admin_common.dart';
import 'admin_companies.dart';
import 'admin_complaints.dart';
import 'admin_domains.dart';
import 'admin_listings.dart';
import 'admin_reviews.dart';
import 'admin_stories.dart';
import 'admin_support.dart';
import 'admin_users.dart';
import 'admin_verification.dart';

/// Точка входа мобильной админки: проверка доступа и выбор раздела
/// (`/admin/<section>`), как `/admin/:section` в веб-панели.
class AdminPage extends StatelessWidget {
  const AdminPage({super.key, this.section = 'dashboard', this.argId});

  final String section;
  final String? argId;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (!state.isAuthed) return _AdminLoginRequired(section: section);
    if (state.user == null) return const _AdminWaiting();
    if (state.user!.role != 'admin') return const _AdminAccessDenied();

    switch (section) {
      case '':
      case 'dashboard':
        return const _AdminDashboard();
      case 'ads':
        return const AdminListingsPage();
      case 'companies':
        return const AdminCompaniesPage();
      case 'companies-mod':
        return const AdminCompaniesPage(onlyPending: true);
      case 'verification':
        return const AdminVerificationPage();
      case 'support':
        final id = (argId ?? '').trim();
        if (id.isNotEmpty) {
          return ChatPage(conversationId: id, isSupport: true, showQuickReplies: false);
        }
        return const AdminSupportPage();
      case 'complaints':
        return const AdminComplaintsPage();
      case 'reviews':
        return const AdminReviewsPage();
      case 'users':
        return const AdminUsersPage();
      case 'stories':
        return const AdminStoriesPage();
      case 'domains':
        return const AdminDomainsPage();
      default:
        return _AdminWebSection(section: section);
    }
  }
}

// ─────────────────────────── Доступ ───────────────────────────

class _AdminLoginRequired extends StatelessWidget {
  const _AdminLoginRequired({required this.section});

  final String section;

  @override
  Widget build(BuildContext context) {
    return OkiSubPage(
      title: 'Админ-панель',
      showBottomNav: false,
      child: ListView(
        children: [
          OkiEmptyState(
            icon: Icons.lock_outline_rounded,
            title: 'Нужен вход',
            message: 'Войдите под учётной записью администратора, чтобы управлять OkiOk с телефона.',
            actionLabel: 'Войти',
            onAction: () => Navigator.of(context).pushNamed(
              '/signin',
              arguments: {'next': '/admin/${section.isEmpty ? 'dashboard' : section}'},
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminWaiting extends StatelessWidget {
  const _AdminWaiting();

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiSubPage(
      title: 'Админ-панель',
      showBottomNav: false,
      child: Center(child: CircularProgressIndicator(color: c.primary)),
    );
  }
}

class _AdminAccessDenied extends StatelessWidget {
  const _AdminAccessDenied();

  @override
  Widget build(BuildContext context) {
    return OkiSubPage(
      title: 'Админ-панель',
      showBottomNav: false,
      child: ListView(
        children: [
          OkiEmptyState(
            icon: Icons.shield_outlined,
            title: 'Доступ запрещён',
            message: 'Раздел доступен только администраторам OkiOk.',
            actionLabel: 'На главную',
            onAction: () => Navigator.of(context).pushReplacementNamed('/'),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── Дашборд ───────────────────────────

class _AdminDashboard extends StatefulWidget {
  const _AdminDashboard();

  @override
  State<_AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<_AdminDashboard> {
  Map<String, dynamic>? _dashboard;
  Map<String, dynamic>? _stats;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final api = context.read<AppState>().api;
    final results = await Future.wait<Object?>([
      api.fetchAdminDashboard().then<Object?>((v) => v).catchError((Object e) => e),
      api.fetchAdminStats().then<Object?>((v) => v).catchError((Object e) => e),
    ]);
    if (!mounted) return;
    final dash = results[0];
    final stats = results[1];
    setState(() {
      if (dash is Map<String, dynamic>) _dashboard = dash;
      if (stats is Map<String, dynamic>) _stats = stats;
      _loading = false;
      if (dash is! Map<String, dynamic> && stats is! Map<String, dynamic>) {
        _error = errorMessage(dash is Object ? dash : stats is Object ? stats : 'Ошибка загрузки');
      }
    });
  }

  dynamic _value(String key, [String? nested]) {
    final stats = _stats;
    if (stats != null) {
      final v = stats[key];
      if (nested == null) {
        if (v != null) return v;
      } else if (v is Map) {
        final inner = v[nested];
        if (inner != null) return inner;
      }
    }
    final dash = _dashboard;
    if (dash != null) {
      final v = dash[nested ?? key];
      if (v != null) return v;
    }
    return null;
  }

  String _count(String key, [String? nested]) => formatNumber(asInt(_value(key, nested)));

  void _open(String path) => Navigator.of(context).pushNamed(path);

  Widget _metricGrid(List<Widget> cards) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final width = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final card in cards) SizedBox(width: width, child: card)],
        );
      },
    );
  }

  Widget _greeting() {
    final c = context.oki;
    final user = context.watch<AppState>().user;
    final name = nonEmpty(user?.name) ?? nonEmpty(user?.email) ?? 'Администратор';
    return OkiCard(
      padding: const EdgeInsets.all(15),
      radius: 18,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              initialsOf(name),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.onContainer),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Здравствуйте, $name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text),
                ),
                const SizedBox(height: 2),
                Text(
                  AppConfig.siteHost.isEmpty ? 'Мобильная админка' : 'Мобильная админка ${AppConfig.siteHost}',
                  style: TextStyle(fontSize: 12.5, color: c.muted),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => openAdminWeb(context, 'dashboard'),
            tooltip: 'Открыть веб-админку',
            icon: Icon(Icons.open_in_new_rounded, size: 20, color: c.primary),
          ),
        ],
      ),
    );
  }

  Widget _metrics() {
    final c = context.oki;
    return _metricGrid([
      AdminMetricCard(
        label: 'Пользователи',
        value: _count('totalUsers'),
        icon: Icons.people_outline_rounded,
        accent: c.primary,
      ),
      AdminMetricCard(
        label: 'Объявления',
        value: _count('totalListings'),
        icon: Icons.sell_outlined,
        accent: c.success,
      ),
      AdminMetricCard(
        label: 'На модерации',
        value: _count('waiting', 'pendingListings'),
        icon: Icons.hourglass_empty_rounded,
        accent: c.warning,
      ),
      AdminMetricCard(
        label: 'Открытые тикеты',
        value: _count('openTickets'),
        icon: Icons.support_agent_rounded,
        accent: c.primary,
      ),
      AdminMetricCard(
        label: 'Жалобы',
        value: _count('complaints', 'open'),
        icon: Icons.flag_outlined,
        accent: c.error,
      ),
      AdminMetricCard(
        label: 'Онлайн',
        value: _count('onlineNow'),
        icon: Icons.bolt_rounded,
        accent: c.success,
      ),
      AdminMetricCard(
        label: 'Выручка всего',
        value: adminMoney(_value('totalRevenue')),
        icon: Icons.account_balance_wallet_outlined,
        accent: c.success,
      ),
      AdminMetricCard(
        label: 'За 30 дней',
        value: adminMoney(_value('monthRevenue')),
        icon: Icons.trending_up_rounded,
        accent: c.primary,
      ),
    ]);
  }

  Widget _attention() {
    final c = context.oki;
    final stats = _stats;
    final pendingRaw = stats?['pendingListingsList'];
    final pending = pendingRaw is List
        ? pendingRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const <Map<String, dynamic>>[];
    final disputesRaw = stats?['openDisputesList'];
    final disputes = disputesRaw is List
        ? disputesRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const <Map<String, dynamic>>[];
    final openTickets = asInt(_value('openTickets'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Требует внимания'),
        if (openTickets > 0) ...[
          AdminTile(
            title: 'Обращения в поддержку',
            subtitle: 'Открытых тикетов: $openTickets',
            leading: AdminAvatar(text: 'S', icon: Icons.support_agent_rounded),
            badges: [OkiPill(label: '$openTickets', background: c.warningBg, foreground: c.warning)],
            onTap: () => _open('/admin/support'),
          ),
          const SizedBox(height: 9),
        ],
        for (final l in pending.take(5)) ...[
          AdminTile(
            title: nonEmpty(l['title']) ?? 'Объявление',
            subtitle: [
              if (nonEmpty(l['user_name']) != null) '${l['user_name']}',
              if (nonEmpty(l['city']) != null) '${l['city']}',
              adminMoney(l['price'], l['currency']),
            ].join(' · '),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 40,
                height: 40,
                child: adminFirstImage(l) != null
                    ? OkiImage(url: adminFirstImage(l)!, icon: Icons.image_outlined)
                    : AdminAvatar(text: nonEmpty(l['title']) ?? 'A', icon: Icons.sell_outlined),
              ),
            ),
            badges: [
              AdminStatusPill(status: '${l['status'] ?? ''}'),
              if (asBool(l['is_shop_product']))
                OkiPill(label: 'Товар магазина', background: c.container, foreground: c.muted),
            ],
            footer: Text('Создано: ${adminDate(l['created_at'])}', style: TextStyle(fontSize: 11.5, color: c.muted)),
            onTap: () => _open('/admin/ads'),
          ),
          const SizedBox(height: 9),
        ],
        for (final d in disputes.take(3)) ...[
          AdminTile(
            title: 'Спор по заказу',
            subtitle: nonEmpty(d['reason']) ?? 'Открыт спор',
            leading: AdminAvatar(text: 'D', icon: Icons.gavel_rounded),
            badges: [OkiPill(label: 'Открыт', background: c.errorBg, foreground: c.error)],
            footer: Text('Создан: ${adminDate(d['created_at'])}', style: TextStyle(fontSize: 11.5, color: c.muted)),
            onTap: () => openAdminWeb(context, 'stats'),
          ),
          const SizedBox(height: 9),
        ],
        if (pending.isEmpty && disputes.isEmpty && openTickets == 0)
          OkiCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline_rounded, size: 20, color: c.success),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Очередь пуста — всё обработано.',
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    final c = context.oki;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 9),
      child: Text(
        text,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: c.text),
      ),
    );
  }

  Widget _menuGroup(List<({String key, String title, String subtitle, IconData icon, bool web})> items) {
    final c = context.oki;
    return OkiCard(
      padding: EdgeInsets.zero,
      radius: 18,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 56, color: c.outline.withValues(alpha: 0.35)),
            InkWell(
              onTap: () => items[i].web ? openAdminWeb(context, items[i].key) : _open('/admin/${items[i].key}'),
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(11)),
                      alignment: Alignment.center,
                      child: Icon(items[i].icon, size: 18, color: c.onContainer),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items[i].title,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text),
                          ),
                          if (items[i].subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              items[i].subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: c.muted),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (items[i].web)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(Icons.open_in_new_rounded, size: 15, color: c.muted),
                      ),
                    Icon(Icons.chevron_right_rounded, size: 19, color: c.muted),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static final List<({String key, String title, String subtitle, IconData icon, bool web})> _nativeSections = [
    (key: 'ads', title: 'Объявления', subtitle: 'Модерация, товары магазинов', icon: Icons.sell_outlined, web: false),
    (key: 'companies-mod', title: 'Модерация компаний', subtitle: 'Новые компании на проверке', icon: Icons.fact_check_outlined, web: false),
    (key: 'verification', title: 'Проверка компаний', subtitle: 'Верификация и документы', icon: Icons.verified_outlined, web: false),
    (key: 'complaints', title: 'Жалобы', subtitle: 'Контент и отзывы', icon: Icons.flag_outlined, web: false),
    (key: 'stories', title: 'Шопсы', subtitle: 'Истории и объявления', icon: Icons.auto_awesome_motion_outlined, web: false),
    (key: 'domains', title: 'Домены магазинов', subtitle: AppConfig.rootDomain.isEmpty ? 'Поддомены магазинов' : 'Поддомены ${AppConfig.rootDomain}', icon: Icons.language_rounded, web: false),
    (key: 'users', title: 'Пользователи', subtitle: 'Роли, блокировки, подтверждения', icon: Icons.people_outline_rounded, web: false),
    (key: 'support', title: 'Поддержка', subtitle: 'Обращения и чаты', icon: Icons.support_agent_rounded, web: false),
    (key: 'reviews', title: 'Отзывы', subtitle: 'О пользователях, компаниях и товарах', icon: Icons.reviews_outlined, web: false),
    (key: 'companies', title: 'Все компании', subtitle: 'Реквизиты и статусы', icon: Icons.storefront_outlined, web: false),
  ];

  static const List<({String key, String title, String subtitle, IconData icon, bool web})> _webSections = [
    (key: 'stats', title: 'Статистика', subtitle: 'Графики и разрезы', icon: Icons.insights_rounded, web: true),
    (key: 'payments', title: 'Платёжные системы', subtitle: 'Провайдеры и настройки', icon: Icons.credit_card_rounded, web: true),
    (key: 'broadcasts', title: 'Рассылки', subtitle: 'Уведомления пользователям', icon: Icons.campaign_outlined, web: true),
    (key: 'promos', title: 'Промокоды', subtitle: 'Акции и скидки', icon: Icons.local_offer_outlined, web: true),
    (key: 'categories', title: 'Категории', subtitle: 'Структура каталога', icon: Icons.category_outlined, web: true),
    (key: 'regions', title: 'Регионы и города', subtitle: 'География площадки', icon: Icons.map_outlined, web: true),
    (key: 'settings', title: 'Настройки', subtitle: 'Сайт, контакты, услуги', icon: Icons.settings_outlined, web: true),
    (key: 'team', title: 'Команда', subtitle: 'Админы и операторы', icon: Icons.groups_outlined, web: true),
    (key: 'home-builder', title: 'Конструктор главной', subtitle: 'Блоки главной страницы', icon: Icons.dashboard_customize_outlined, web: true),
    (key: 'templates', title: 'Шаблоны', subtitle: 'Готовые блоки', icon: Icons.dashboard_outlined, web: true),
    (key: 'modules', title: 'Модули', subtitle: 'Подключаемые модули', icon: Icons.extension_outlined, web: true),
    (key: 'store', title: 'Магазин', subtitle: 'Настройки магазина', icon: Icons.shopping_bag_outlined, web: true),
    (key: 'quick-replies', title: 'Быстрые ответы', subtitle: 'Шаблоны ответов поддержки', icon: Icons.quickreply_outlined, web: true),
    (key: 'paid-services', title: 'Платные услуги', subtitle: 'Продвижение и цены', icon: Icons.workspace_premium_outlined, web: true),
    (key: 'classification', title: 'Классификация', subtitle: 'Характеристики товаров', icon: Icons.account_tree_outlined, web: true),
    (key: 'parser', title: 'Парсер', subtitle: 'Импорт объявлений', icon: Icons.download_outlined, web: true),
    (key: 'max', title: 'MAX-бот', subtitle: 'Мессенджер MAX', icon: Icons.smart_toy_outlined, web: true),
    (key: 'telegram', title: 'Telegram', subtitle: 'Бот и уведомления', icon: Icons.send_outlined, web: true),
  ];

  Widget _body() {
    final c = context.oki;
    if (_loading && _dashboard == null && _stats == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 12, OkiMetrics.pagePadding, 24),
        children: [
          const Skeleton(height: 78, radius: 18),
          const SizedBox(height: 14),
          Row(
            children: const [
              Expanded(child: Skeleton(height: 96, radius: 17)),
              SizedBox(width: 10),
              Expanded(child: Skeleton(height: 96, radius: 17)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: const [
              Expanded(child: Skeleton(height: 96, radius: 17)),
              SizedBox(width: 10),
              Expanded(child: Skeleton(height: 96, radius: 17)),
            ],
          ),
        ],
      );
    }
    if (_error != null && _dashboard == null && _stats == null) {
      return ListView(
        padding: const EdgeInsets.only(top: 12),
        children: [AdminErrorView(message: _error!, onRetry: _load)],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 12, OkiMetrics.pagePadding, 30),
      children: [
        _greeting(),
        const SizedBox(height: 14),
        _metrics(),
        _attention(),
        _sectionTitle('Управление'),
        _menuGroup(_nativeSections),
        _sectionTitle('Ещё в веб-админке'),
        _menuGroup(_webSections),
        const SizedBox(height: 16),
        AdminWebLinkButton(section: 'dashboard', label: 'Открыть веб-админку полностью'),
        const SizedBox(height: 8),
        Text(
          'Мобильная версия повторяет основные разделы веб-панели. Для редких настроек откроется браузер.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.5, height: 1.4, color: c.muted),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiSubPage(
      title: 'Админ-панель',
      subtitle: AppConfig.siteHost,
      actions: [
        IconButton(
          onPressed: _load,
          tooltip: 'Обновить',
          icon: Icon(Icons.refresh_rounded, size: 21, color: c.muted),
        ),
      ],
      child: RefreshIndicator(
        color: c.primary,
        onRefresh: _load,
        child: _body(),
      ),
    );
  }
}

// ─────────────────── Раздел только в веб-админке ───────────────────

const Map<String, ({String title, IconData icon})> _webSectionMeta = {
  'stats': (title: 'Статистика', icon: Icons.insights_rounded),
  'payments': (title: 'Платёжные системы', icon: Icons.credit_card_rounded),
  'broadcasts': (title: 'Рассылки', icon: Icons.campaign_outlined),
  'promos': (title: 'Промокоды', icon: Icons.local_offer_outlined),
  'categories': (title: 'Категории', icon: Icons.category_outlined),
  'classification': (title: 'Классификация', icon: Icons.account_tree_outlined),
  'regions': (title: 'Регионы и города', icon: Icons.map_outlined),
  'parser': (title: 'Парсер', icon: Icons.download_outlined),
  'team': (title: 'Команда', icon: Icons.groups_outlined),
  'settings': (title: 'Настройки', icon: Icons.settings_outlined),
  'home-builder': (title: 'Конструктор главной', icon: Icons.dashboard_customize_outlined),
  'templates': (title: 'Шаблоны', icon: Icons.dashboard_outlined),
  'modules': (title: 'Модули', icon: Icons.extension_outlined),
  'store': (title: 'Магазин', icon: Icons.shopping_bag_outlined),
  'quick-replies': (title: 'Быстрые ответы', icon: Icons.quickreply_outlined),
  'paid-services': (title: 'Платные услуги', icon: Icons.workspace_premium_outlined),
  'max': (title: 'MAX-бот', icon: Icons.smart_toy_outlined),
  'telegram': (title: 'Telegram', icon: Icons.send_outlined),
};

class _AdminWebSection extends StatelessWidget {
  const _AdminWebSection({required this.section});

  final String section;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final meta = _webSectionMeta[section];
    final title = meta?.title ?? 'Админка: $section';
    final icon = meta?.icon ?? Icons.settings_outlined;
    return OkiSubPage(
      title: title,
      subtitle: 'Раздел веб-админки',
      showBottomNav: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 18, OkiMetrics.pagePadding, 30),
        children: [
          OkiCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 30, color: c.onContainer),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text),
                ),
                const SizedBox(height: 6),
                Text(
                  'Этот раздел пока доступен только в полной веб-админке. Откройте его в браузере и при необходимости войдите под своей учётной записью администратора.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, height: 1.45, color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AdminWebLinkButton(section: section, label: 'Открыть «$title» в браузере'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pushReplacementNamed('/admin'),
            icon: const Icon(Icons.dashboard_outlined, size: 17),
            label: const Text('Назад в админку'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          ),
        ],
      ),
    );
  }
}
