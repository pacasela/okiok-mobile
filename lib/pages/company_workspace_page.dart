import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_config.dart';
import '../core/formatters.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/company_posts_panel.dart';
import '../widgets/company_story_composer.dart';

/// Раздел кабинета компании: ключ, подпись и иконка.
class CompanyWorkspaceSection {
  const CompanyWorkspaceSection(this.key, this.label, this.icon);

  final String key;
  final String label;
  final IconData icon;
}

/// Кабинет компании — мобильный порт `CompanyWorkspace` из
/// `DashboardPage.tsx`: обзор, витрина, отзывы, шопсы, активность,
/// аналитика, сотрудники, продвижение и уведомления.
///
/// Шопсы и посты создаются прямо здесь (реальные маршруты API). Разделы,
/// которым нужен сложный веб-редактор (верификация с документами, филиалы,
/// пункты выдачи), не имитируются: для них показывается карточка
/// «Доступно в веб-версии» со ссылкой на сайт.
class CompanyWorkspacePage extends StatefulWidget {
  const CompanyWorkspacePage({super.key, this.initialSection = 'overview'});

  final String initialSection;

  @override
  State<CompanyWorkspacePage> createState() => _CompanyWorkspacePageState();
}

class _CompanyWorkspacePageState extends State<CompanyWorkspacePage> {
  bool _initialized = false;
  bool _loading = true;
  String? _error;
  List<Company> _companies = const [];
  String? _selectedId;
  String _userId = '';
  String _section = 'overview';
  String _shopPane = 'products';
  String _analyticsPeriod = 'month';

  /// Поколение загрузки: ответы старой компании не должны перетирать новую.
  int _generation = 0;

  final Set<String> _loaded = <String>{};
  final Set<String> _busy = <String>{};
  final Map<String, String> _errors = <String, String>{};

  // Данные разделов (реальные ответы API).
  Map<String, dynamic> _shop = const {};
  Map<String, dynamic> _verification = const {};
  List<Map<String, dynamic>> _reviews = const [];
  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _invites = const [];
  Map<String, dynamic> _analytics = const {};
  List<Map<String, dynamic>> _serviceOrders = const [];
  List<Map<String, dynamic>> _activity = const [];
  List<Map<String, dynamic>> _stories = const [];
  Map<String, dynamic>? _storyQuota;
  List<Map<String, dynamic>> _shopProducts = const [];
  List<Map<String, dynamic>> _shopCategories = const [];
  int _shopProductsTotal = 0;
  bool _shopHasMoreProducts = false;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _userId = context.read<AppState>().user?.id ?? '';
    _loadCompanies();
  }

  // ─────────────────────────────── Загрузка ───────────────────────────────

  Future<void> _loadCompanies() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await context.read<AppState>().api.fetchUserCompanies();
      final companies = rows
          .map(Company.fromJson)
          .where((c) => c.id.isNotEmpty)
          .toList();
      if (!mounted) return;
      setState(() {
        _companies = companies;
        if (_selectedId == null || !companies.any((c) => c.id == _selectedId)) {
          final owned = companies.where((c) => c.isOwner).toList();
          _selectedId = owned.isNotEmpty ? owned.first.id : (companies.isEmpty ? null : companies.first.id);
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  Company? get _company {
    for (final c in _companies) {
      if (c.id == _selectedId) return c;
    }
    return null;
  }

  bool get _isOwner {
    final company = _company;
    if (company == null) return false;
    return company.isOwner || (_userId.isNotEmpty && company.userId == _userId);
  }

  bool get _canManageListings => _isOwner || (_company?.canManageListings ?? false);

  bool get _canManageProducts => _isOwner || (_company?.canManageProducts ?? false);

  bool get _canManageStories => _isOwner || (_company?.canManageStories ?? false);

  bool get _canRespondReviews => _isOwner || (_company?.canRespondReviews ?? false);

  List<CompanyWorkspaceSection> get _visibleSections {
    if (_company == null) return const [];
    final owner = _isOwner;
    return [
      const CompanyWorkspaceSection('overview', 'Обзор', Icons.dashboard_outlined),
      const CompanyWorkspaceSection('details', 'Данные', Icons.apartment_outlined),
      if (_canManageListings || _canManageProducts)
        const CompanyWorkspaceSection('shop', 'Магазин', Icons.storefront_outlined),
      if (_canRespondReviews)
        const CompanyWorkspaceSection('reviews', 'Отзывы', Icons.rate_review_outlined),
      if (_canManageStories)
        const CompanyWorkspaceSection('stories', 'Шопсы', Icons.play_circle_outline_rounded),
      if (_canManageStories)
        const CompanyWorkspaceSection('posts', 'Посты', Icons.article_outlined),
      const CompanyWorkspaceSection('activity', 'Активность', Icons.timeline_rounded),
      const CompanyWorkspaceSection('analytics', 'Аналитика', Icons.insights_outlined),
      if (owner) const CompanyWorkspaceSection('members', 'Сотрудники', Icons.group_outlined),
      if (owner) const CompanyWorkspaceSection('promo', 'Продвижение', Icons.campaign_outlined),
      if (owner) const CompanyWorkspaceSection('ai', 'AI-помощник', Icons.smart_toy_outlined),
      const CompanyWorkspaceSection('notifications', 'Уведомления', Icons.notifications_none_rounded),
    ];
  }

  String get _activeSection {
    final keys = _visibleSections.map((s) => s.key).toSet();
    return keys.contains(_section) ? _section : 'overview';
  }

  void _selectCompany(String id) {
    if (id == _selectedId) return;
    _generation++;
    setState(() {
      _selectedId = id;
      _section = 'overview';
      _shopPane = 'products';
      _analyticsPeriod = 'month';
      _loaded.clear();
      _busy.clear();
      _errors.clear();
      _shop = const {};
      _verification = const {};
      _reviews = const [];
      _members = const [];
      _invites = const [];
      _analytics = const {};
      _serviceOrders = const [];
      _activity = const [];
      _stories = const [];
      _storyQuota = null;
      _shopProducts = const [];
      _shopCategories = const [];
      _shopProductsTotal = 0;
      _shopHasMoreProducts = false;
    });
  }

  bool _alive(int generation) => mounted && generation == _generation;

  Future<void> _runSection(String key) async {
    if (_busy.contains(key) || _company == null) return;
    final generation = _generation;
    setState(() {
      _busy.add(key);
      _errors.remove(key);
    });
    try {
      await _fetchSection(key, generation);
      if (!_alive(generation)) return;
      setState(() => _loaded.add(key));
    } catch (e) {
      if (!_alive(generation)) return;
      setState(() => _errors[key] = errorMessage(e));
    } finally {
      if (_alive(generation)) setState(() => _busy.remove(key));
    }
  }

  void _ensureLoaded(String key) {
    if (_loaded.contains(key) || _busy.contains(key) || _errors.containsKey(key)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_loaded.contains(key) || _busy.contains(key) || _errors.containsKey(key)) return;
      _runSection(key);
    });
  }

  void _retry(String key) {
    setState(() => _errors.remove(key));
    _runSection(key);
  }

  Future<void> _fetchSection(String key, int generation) async {
    final company = _company;
    if (company == null) return;
    final api = context.read<AppState>().api;

    switch (key) {
      case 'overview':
        final shop = await api.fetchCompanyShop(company.id, limit: 6);
        if (!_alive(generation)) return;
        _shop = shop;
        try {
          final verification = await api.fetchCompanyVerification(company.id);
          if (!_alive(generation)) return;
          _verification = verification;
        } catch (_) {
          // Статус верификации не критичен для обзора.
        }
        break;

      case 'shop':
        if (_canManageListings) {
          final products = await api.fetchCompanyProducts(company.id, limit: 50);
          if (!_alive(generation)) return;
          _shopProducts = ApiClient.asList(products['listings']);
          _shopProductsTotal = _intOf(products['total']);
          _shopHasMoreProducts = _shopProducts.length < _shopProductsTotal;
        }
        if (_canManageProducts) {
          final categories = await api.fetchCompanyCategories(company.id, includeInactive: true);
          if (!_alive(generation)) return;
          _shopCategories = categories;
        }
        break;

      case 'reviews':
        final reviews = await api.fetchReviews('company', company.id);
        if (!_alive(generation)) return;
        _reviews = reviews;
        break;

      case 'stories':
        final stories = await api.fetchCompanyStories(company.id);
        Map<String, dynamic>? quota;
        try {
          quota = await api.fetchStoryQuota();
        } catch (_) {
          // Квота не критична для списка шопсов.
        }
        if (!_alive(generation)) return;
        _stories = stories;
        _storyQuota = quota;
        break;

      case 'activity':
        final events = await api.fetchCompanyActivity(company.id);
        if (!_alive(generation)) return;
        _activity = events;
        break;

      case 'analytics':
        final period = _analyticsPeriod;
        final analytics = await api.fetchCompanyAnalytics(company.id, period: period);
        if (!_alive(generation) || period != _analyticsPeriod) return;
        _analytics = analytics;
        break;

      case 'members':
        final members = await api.fetchCompanyMembers(company.id);
        if (!_alive(generation)) return;
        _members = members;
        List<Map<String, dynamic>> invites = const [];
        try {
          invites = await api.fetchCompanyInvites(company.id);
        } catch (_) {
          // Приглашения могут быть недоступны — участники всё равно нужны.
        }
        if (!_alive(generation)) return;
        _invites = invites;
        break;

      case 'promo':
        final orders = await api.fetchCompanyPaidServices(company.id);
        if (!_alive(generation)) return;
        _serviceOrders = orders;
        break;

      case 'notifications':
        final verification = await api.fetchCompanyVerification(company.id);
        if (!_alive(generation)) return;
        _verification = verification;
        if (_isOwner && !_loaded.contains('promo')) {
          try {
            final orders = await api.fetchCompanyPaidServices(company.id);
            if (!_alive(generation)) return;
            _serviceOrders = orders;
          } catch (_) {}
        }
        break;
    }
  }

  Future<void> _loadMoreProducts() async {
    final company = _company;
    if (company == null || _busy.contains('shop-more')) return;
    final generation = _generation;
    setState(() => _busy.add('shop-more'));
    try {
      final page = await context.read<AppState>().api.fetchCompanyProducts(
            company.id,
            limit: 50,
            offset: _shopProducts.length,
          );
      if (!_alive(generation)) return;
      setState(() {
        _shopProducts = [..._shopProducts, ...ApiClient.asList(page['listings'])];
        _shopProductsTotal = _intOf(page['total']);
        _shopHasMoreProducts = _shopProducts.length < _shopProductsTotal;
      });
    } catch (e) {
      if (!_alive(generation)) return;
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (_alive(generation)) setState(() => _busy.remove('shop-more'));
    }
  }

  // ─────────────────────────────── Сборка ───────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return AppShell(
      activePath: '/dashboard',
      child: RefreshIndicator(
        onRefresh: _loadCompanies,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 16, OkiMetrics.pagePadding, 28),
          children: [
            _pageHeader(c),
            const SizedBox(height: 14),
            if (_loading)
              _loadingBlock(c)
            else if (_error != null)
              _fatalError(c)
            else if (_companies.isEmpty)
              _emptyCompanies(c)
            else ...[
              if (_companies.length > 1) ...[
                _companySwitcher(c),
                const SizedBox(height: 10),
              ],
              _companySummary(c),
              const SizedBox(height: 12),
              _sectionTabs(c),
              const SizedBox(height: 14),
              _sectionBody(c),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pageHeader(OkiColors c) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Личный кабинет · Компания', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
              const SizedBox(height: 4),
              Text(
                'Кабинет компании',
                style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pushNamed('/dashboard'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: c.low,
            side: BorderSide(color: c.outline.withValues(alpha: 0.6)),
            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          child: const Text('В кабинет'),
        ),
      ],
    );
  }

  Widget _loadingBlock(OkiColors c) {
    return OkiCard(
      padding: const EdgeInsets.symmetric(vertical: 44),
      child: Center(
        child: Column(
          children: [
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6)),
            const SizedBox(height: 12),
            Text('Загружаем данные компании…', style: TextStyle(fontSize: 13, color: c.muted)),
          ],
        ),
      ),
    );
  }

  Widget _fatalError(OkiColors c) {
    return OkiCard(
      key: const ValueKey('cw-error'),
      padding: const EdgeInsets.all(18),
      color: c.errorBg,
      borderColor: c.error.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 20, color: c.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Не удалось загрузить компании', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.error)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(_error ?? 'Проверьте подключение к интернету.', style: TextStyle(fontSize: 13, height: 1.45, color: c.text)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _loadCompanies,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('Повторить'),
          ),
        ],
      ),
    );
  }

  Widget _emptyCompanies(OkiColors c) {
    return Column(
      children: [
        OkiEmptyState(
          key: const ValueKey('cw-empty'),
          icon: Icons.apartment_rounded,
          title: 'Нет компании',
          message: 'Создайте компанию или примите приглашение владельца, чтобы открыть кабинет компании.',
          actionLabel: 'Создать компанию',
          onAction: () => Navigator.of(context).pushNamed('/dashboard/company'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).pushNamed('/signin', arguments: {'next': '/dashboard/workspace'}),
          icon: const Icon(Icons.login_rounded, size: 17),
          label: const Text('Войти под другим аккаунтом'),
        ),
      ],
    );
  }

  Widget _companySwitcher(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Компании', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.muted)),
        const SizedBox(height: 7),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _companies.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, i) {
              final company = _companies[i];
              return OkiChip(
                key: ValueKey('cw-company-${company.id}'),
                label: company.name,
                selected: company.id == _selectedId,
                icon: Icons.apartment_rounded,
                onTap: () => _selectCompany(company.id),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _companySummary(OkiColors c) {
    final company = _company;
    if (company == null) return const SizedBox.shrink();
    final owner = _isOwner;
    return OkiCard(
      key: const ValueKey('cw-company-summary'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(14)),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: company.logo != null && company.logo!.isNotEmpty
                    ? OkiImage(url: company.logo, fallbackColor: c.primaryContainer, icon: Icons.storefront_rounded, iconSize: 22)
                    : Text(initialsOf(company.name), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.onContainer)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            company.name,
                            key: const ValueKey('cw-company-title'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.15, color: c.text),
                          ),
                        ),
                        if (company.isVerified) ...[
                          const SizedBox(width: 4),
                          Icon(Icons.verified_rounded, size: 17, color: c.primary),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (company.category.isNotEmpty) company.category else 'Компания',
                        if (company.city.isNotEmpty) company.city,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OkiPill(
                label: owner ? 'Владелец' : 'Модератор',
                background: owner ? c.primaryContainer : c.container,
                foreground: owner ? c.onContainer : c.muted,
                icon: owner ? Icons.workspace_premium_outlined : Icons.badge_outlined,
              ),
              if (company.isVerified) OkiPill(label: 'Проверена', background: c.successBg, foreground: c.success, icon: Icons.verified_rounded),
              if (company.isPremium || company.isVipMagazine)
                OkiPill(label: 'VIP', background: c.warningBg, foreground: c.warning, icon: Icons.star_rounded),
              if (company.isRecommended) OkiPill(label: 'Рекомендуем', background: c.primaryContainer, foreground: c.onContainer),
              if (company.isPromoted) OkiPill(label: 'Реклама', background: c.warningBg, foreground: c.warning, icon: Icons.campaign_rounded),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _miniStat(c, company.rating > 0 ? company.rating.toStringAsFixed(1).replaceAll('.', ',') : '—', 'рейтинг'),
              _miniStat(c, '${company.reviewsCount}', 'отзывов'),
              _miniStat(c, '${company.subscriberCount}', 'подписчиков'),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: company.slug.isEmpty ? null : () => Navigator.of(context).pushNamed('/company/${company.slug}'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('Открыть витрину'),
              ),
              if (owner)
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Данные компании'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(OkiColors c, String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.muted)),
        ],
      ),
    );
  }

  Widget _sectionTabs(OkiColors c) {
    final sections = _visibleSections;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        key: const ValueKey('cw-tabs'),
        scrollDirection: Axis.horizontal,
        itemCount: sections.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final section = sections[i];
          return OkiChip(
            key: ValueKey('cw-tab-${section.key}'),
            label: section.label,
            selected: _activeSection == section.key,
            icon: section.icon,
            onTap: () {
              if (_section == section.key) return;
              setState(() => _section = section.key);
            },
          );
        },
      ),
    );
  }

  Widget _sectionBody(OkiColors c) {
    switch (_activeSection) {
      case 'details':
        return _detailsSection(c);
      case 'shop':
        return _shopSection(c);
      case 'reviews':
        return _reviewsSection(c);
      case 'stories':
        return _storiesSection(c);
      case 'posts':
        return CompanyPostsPanel(companyId: _company?.id ?? '', canManage: _canManageStories);
      case 'activity':
        return _activitySection(c);
      case 'analytics':
        return _analyticsSection(c);
      case 'members':
        return _membersSection(c);
      case 'promo':
        return _promoSection(c);
      case 'ai':
        return _AiBotPanel(companyId: _company?.id ?? '');
      case 'notifications':
        return _notificationsSection(c);
      default:
        return _overviewSection(c);
    }
  }

  // ───────────────────────────── Общие блоки ─────────────────────────────

  bool _isBusy(String key) => _busy.contains(key);

  String? _errorOf(String key) => _errors[key];

  Widget _sectionLoading(OkiColors c, String text) {
    return OkiCard(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Column(
          children: [
            const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)),
            const SizedBox(height: 10),
            Text(text, style: TextStyle(fontSize: 12.5, color: c.muted)),
          ],
        ),
      ),
    );
  }

  Widget _sectionError(OkiColors c, String key, {String? actionLabel, VoidCallback? onAction}) {
    return OkiCard(
      padding: const EdgeInsets.all(16),
      color: c.errorBg,
      borderColor: c.error.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 19, color: c.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Не удалось загрузить раздел', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.error)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(_errorOf(key) ?? 'Проверьте подключение к интернету.', style: TextStyle(fontSize: 12.5, height: 1.45, color: c.text)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _retry(key),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Повторить'),
              ),
              if (onAction != null && actionLabel != null)
                FilledButton(
                  onPressed: onAction,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 38)),
                  child: Text(actionLabel),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _webOnlyCard(OkiColors c, {required String title, required String description, String path = '/dashboard/company'}) {
    final url = AppConfig.absolute(path);
    return OkiCard(
      padding: const EdgeInsets.all(15),
      color: c.low,
      borderColor: c.outline.withValues(alpha: 0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(11)),
                alignment: Alignment.center,
                child: Icon(Icons.language_rounded, size: 18, color: c.muted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Доступно в веб-версии', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                    const SizedBox(height: 2),
                    Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(description, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  url.isEmpty ? 'Веб-кабинет OkiOk · $path' : url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.muted),
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: url.isEmpty
                    ? null
                    : () async {
                        final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                        if (!ok && mounted) showOkiToast(context, 'Не удалось открыть сайт', error: true);
                      },
                style: TextButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10)),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('Открыть'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heading(OkiColors c, String title, {String? hint, Widget? trailing}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
              if (hint != null) ...[
                const SizedBox(height: 2),
                Text(hint, style: TextStyle(fontSize: 12, color: c.muted)),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing],
      ],
    );
  }

  Widget _stack(List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          children[i],
        ],
      ],
    );
  }

  int _intOf(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  String _statusLabel(Map<String, dynamic> row) => getStatusLabel('${row['status'] ?? 'active'}');

  Widget _statusPill(OkiColors c, Map<String, dynamic> row) {
    final status = '${row['status'] ?? 'active'}';
    final (fg, bg) = switch (status) {
      'pending' => (c.warning, c.warningBg),
      'rejected' || 'blocked' => (c.error, c.errorBg),
      'draft' => (c.muted, c.container),
      'completed' => (c.muted, c.container),
      _ => (c.success, c.successBg),
    };
    return OkiPill(label: _statusLabel(row), background: bg, foreground: fg);
  }

  // ─────────────────────────────── Обзор ───────────────────────────────

  Widget _overviewSection(OkiColors c) {
    _ensureLoaded('overview');
    if (_isBusy('overview') && _shop.isEmpty) return _sectionLoading(c, 'Загружаем обзор компании…');
    if (_errorOf('overview') != null) return _sectionError(c, 'overview');

    final stats = _shop['stats'] is Map ? ApiClient.asMap(_shop['stats']) : const <String, dynamic>{};
    final products = ApiClient.asList(_shop['products']);
    final company = _company;

    return _stack([
      _metricsWrap(c, [
        ('Товары', '${_intOf(stats['products_count'] ?? _shop['total'])}', Icons.inventory_2_outlined),
        ('Подписчики', '${_intOf(stats['subscribers_count'] ?? company?.subscriberCount)}', Icons.people_outline_rounded),
        ('Категории', '${_intOf(stats['categories_count'])}', Icons.grid_view_rounded),
        ('Отзывы', '${company?.reviewsCount ?? 0}', Icons.star_outline_rounded),
      ]),
      _quickActions(c),
      _verificationCard(c),
      if (products.isNotEmpty) _recentProducts(c, products),
      _webOnlyCard(
        c,
        title: 'Верификация компании и документы',
        description: 'Заявка на проверку реквизитов и загрузка документов оформляются в веб-кабинете компании.',
      ),
    ]);
  }

  Widget _detailsSection(OkiColors c) {
    final company = _company;
    if (company == null) return const SizedBox.shrink();

    final cityAndRegion = <String>{
      if (company.city.isNotEmpty) company.city,
      if (company.region.isNotEmpty) company.region,
    }.join(', ');
    final rows = <(IconData, String, String)>[
      (Icons.storefront_outlined, 'Название', company.name),
      if (company.category.isNotEmpty) (Icons.category_outlined, 'Категория', company.category),
      if (cityAndRegion.isNotEmpty) (Icons.location_city_rounded, 'Город', cityAndRegion),
      if (company.address.isNotEmpty) (Icons.location_on_outlined, 'Адрес', company.address),
      if (company.phone.isNotEmpty) (Icons.phone_outlined, 'Телефон', company.phone),
      if (company.email.isNotEmpty) (Icons.mail_outline_rounded, 'Email', company.email),
      if (company.website.isNotEmpty) (Icons.language_rounded, 'Сайт', company.website),
    ];

    return _stack([
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(c, 'Данные компании', hint: 'Реквизиты витрины из вашего профиля компании.'),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              Text('Контакты пока не заполнены.', style: TextStyle(fontSize: 12.5, color: c.muted))
            else
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(row.$1, size: 16, color: c.muted),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 64,
                        child: Text(row.$2, style: TextStyle(fontSize: 12, color: c.muted)),
                      ),
                      Expanded(
                        child: Text(row.$3, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.text)),
                      ),
                    ],
                  ),
                ),
            if (company.workingHours.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('График работы', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text)),
              const SizedBox(height: 4),
              for (final entry in company.workingHours.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(child: Text(entry.key, style: TextStyle(fontSize: 12.5, color: c.muted))),
                      Text(entry.value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            if (_isOwner)
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('Редактировать данные'),
              )
            else
              Text(
                'Изменять данные компании может только владелец.',
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
          ],
        ),
      ),
      _webOnlyCard(
        c,
        title: 'Филиалы и пункты выдачи',
        description: 'Несколько адресов, пункты выдачи и реквизиты юридического лица настраиваются в веб-кабинете.',
      ),
    ]);
  }

  Widget _metricsWrap(OkiColors c, List<(String, String, IconData)> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: OkiCard(
                  padding: const EdgeInsets.all(11),
                  radius: 15,
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(10)),
                        alignment: Alignment.center,
                        child: Icon(item.$3, size: 16, color: c.onContainer),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.1, color: c.text)),
                            const SizedBox(height: 1),
                            Text(item.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: c.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _quickActions(OkiColors c) {
    final company = _company;
    if (company == null) return const SizedBox.shrink();
    final rows = <(IconData, String, String, VoidCallback)>[
      (Icons.open_in_new_rounded, 'Открыть витрину', 'Публичная страница магазина', () => Navigator.of(context).pushNamed('/company/${company.slug}')),
      if (_isOwner) (Icons.edit_outlined, 'Данные компании', 'Название, контакты, обложка', () => Navigator.of(context).pushNamed('/dashboard/company')),
      if (_canRespondReviews) (Icons.rate_review_outlined, 'Ответить на отзывы', '${company.reviewsCount} отзывов', () => _goTo('reviews')),
      (Icons.insights_outlined, 'Аналитика', 'Просмотры, контакты, конверсия', () => _goTo('analytics')),
      if (_isOwner)
        (Icons.star_outline_rounded, 'Услуги и продвижение', 'Тарифы, реклама, сроки', () => _goTo('promo'))
      else
        (Icons.star_outline_rounded, 'Услуги и продвижение', 'Тарифы и реклама', () => Navigator.of(context).pushNamed('/pricing')),
      (Icons.notifications_none_rounded, 'Уведомления', 'Важное по компании', () => _goTo('notifications')),
    ];
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(c, 'Быстрые действия', hint: 'Самое нужное — в один клик.'),
          const SizedBox(height: 8),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 16, color: c.outline.withValues(alpha: 0.4)),
            _quickRow(c, rows[i].$1, rows[i].$2, rows[i].$3, rows[i].$4),
          ],
        ],
      ),
    );
  }

  void _goTo(String key) {
    if (!_visibleSections.any((s) => s.key == key)) return;
    setState(() => _section = key);
  }

  Widget _quickRow(OkiColors c, IconData icon, String title, String subtitle, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text)),
                  const SizedBox(height: 1),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.muted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 19, color: c.muted),
          ],
        ),
      ),
    );
  }

  Widget _verificationCard(OkiColors c) {
    final status = '${_verification['verification_status'] ?? 'none'}';
    final (label, fg, bg) = switch (status) {
      'approved' => ('Проверена', c.success, c.successBg),
      'pending' => ('На проверке', c.warning, c.warningBg),
      'rejected' => ('Отклонена', c.error, c.errorBg),
      _ => ('Не отправлена', c.muted, c.container),
    };
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(11)),
                alignment: Alignment.center,
                child: Icon(Icons.verified_user_outlined, size: 19, color: c.onContainer),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Верификация компании', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                    const SizedBox(height: 2),
                    Text(
                      status == 'approved'
                          ? 'Реквизиты подтверждены администрацией.'
                          : status == 'pending'
                              ? 'Заявка на проверке — статус обновится автоматически.'
                              : status == 'rejected'
                                  ? 'Заявка отклонена. Отправьте новую в веб-кабинете.'
                                  : 'Подтвердите реквизиты, чтобы получить бейдж.',
                      style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OkiPill(label: label, background: bg, foreground: fg),
            ],
          ),
          if (_isOwner) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 8)),
              icon: const Icon(Icons.tune_rounded, size: 15),
              label: const Text('Данные и заявка — в веб-кабинете'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _recentProducts(OkiColors c, List<Map<String, dynamic>> products) {
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
            c,
            'Последние товары',
            hint: 'Недавно добавленные позиции витрины.',
            trailing: _canManageListings
                ? TextButton(
                    onPressed: () => _goTo('shop'),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: const Text('Все'),
                  )
                : null,
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < products.length; i++) ...[
            if (i > 0) Divider(height: 14, color: c.outline.withValues(alpha: 0.4)),
            _productRow(c, products[i]),
          ],
        ],
      ),
    );
  }

  Widget _productRow(OkiColors c, Map<String, dynamic> row) {
    final title = nonEmpty(row['title']) ?? 'Товар';
    final slug = nonEmpty(row['slug']);
    final price = asDouble(row['price']);
    final views = _intOf(row['views_count']);
    return InkWell(
      onTap: slug == null ? null : () => Navigator.of(context).pushNamed('/product/$slug'),
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(11)),
            clipBehavior: Clip.antiAlias,
            child: _firstImage(row) != null
                ? OkiImage(url: _firstImage(row), icon: Icons.inventory_2_outlined, iconSize: 18)
                : Icon(Icons.inventory_2_outlined, size: 18, color: c.muted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.3, color: c.text)),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 7,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _statusPill(c, row),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.visibility_outlined, size: 12, color: c.muted),
                        const SizedBox(width: 2),
                        Text('$views', style: TextStyle(fontSize: 11, color: c.muted)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(formatPrice(price, '${row['currency'] ?? 'RUB'}'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.text)),
        ],
      ),
    );
  }

  String? _firstImage(Map<String, dynamic> row) {
    final images = row['images'];
    if (images is List && images.isNotEmpty) {
      final first = images.first;
      if (first is String && first.isNotEmpty) return first;
      if (first is Map) return nonEmpty(first['url'] ?? first['image_url']);
    }
    if (images is String && images.isNotEmpty) return images;
    return nonEmpty(row['image'] ?? row['cover_image'] ?? row['logo']);
  }

  // ─────────────────────────────── Магазин ───────────────────────────────

  Widget _shopSection(OkiColors c) {
    _ensureLoaded('shop');
    if (_isBusy('shop') && _shopProducts.isEmpty && _shopCategories.isEmpty) {
      return _sectionLoading(c, 'Загружаем витрину…');
    }
    if (_errorOf('shop') != null) return _sectionError(c, 'shop');

    final panes = <(String, String)>[
      if (_canManageListings) ('products', 'Товары'),
      if (_canManageProducts) ('categories', 'Категории'),
    ];
    final pane = panes.any((p) => p.$1 == _shopPane) ? _shopPane : (panes.isEmpty ? 'products' : panes.first.$1);

    return _stack([
      if (panes.length > 1)
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in panes)
              OkiChip(
                key: ValueKey('cw-shop-pane-${p.$1}'),
                label: p.$2,
                selected: pane == p.$1,
                onTap: () => setState(() => _shopPane = p.$1),
              ),
          ],
        ),
      if (pane == 'products' && _canManageListings) _productsPane(c),
      if (pane == 'categories' && _canManageProducts) _categoriesPane(c),
      _webOnlyCard(
        c,
        title: 'Добавление и редактирование товаров',
        description: 'Создание товаров компании, назначение категорий и загрузка фото выполняются в веб-кабинете компании.',
        path: '/dashboard/company',
      ),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).pushNamed('/company/${_company?.slug ?? ''}'),
        icon: const Icon(Icons.storefront_outlined, size: 17),
        label: const Text('Открыть витрину магазина'),
      ),
    ]);
  }

  Widget _productsPane(OkiColors c) {
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
            c,
            'Товары',
            hint: _shopProductsTotal > 0 ? '$_shopProductsTotal ${plural(_shopProductsTotal, 'позиция', 'позиции', 'позиций')}' : 'Ассортимент витрины',
          ),
          const SizedBox(height: 8),
          if (_shopProducts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(child: Text('Товаров пока нет', style: TextStyle(fontSize: 13, color: c.muted))),
            )
          else
            for (var i = 0; i < _shopProducts.length; i++) ...[
              if (i > 0) Divider(height: 14, color: c.outline.withValues(alpha: 0.4)),
              _productRow(c, _shopProducts[i]),
            ],
          if (_shopHasMoreProducts) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _isBusy('shop-more') ? null : _loadMoreProducts,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(40)),
              child: Text(_isBusy('shop-more') ? 'Загружаем…' : 'Показать ещё'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _categoriesPane(OkiColors c) {
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(c, 'Категории товаров', hint: 'Структура витрины магазина.'),
          const SizedBox(height: 8),
          if (_shopCategories.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(child: Text('Категорий пока нет', style: TextStyle(fontSize: 13, color: c.muted))),
            )
          else
            for (var i = 0; i < _shopCategories.length; i++) ...[
              if (i > 0) Divider(height: 14, color: c.outline.withValues(alpha: 0.4)),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.center,
                    child: Icon(Icons.grid_view_rounded, size: 16, color: c.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      nonEmpty(_shopCategories[i]['name']) ?? 'Категория',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text),
                    ),
                  ),
                  Text(
                    '${_intOf(_shopCategories[i]['products_count'])} тов.',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  // ─────────────────────────────── Отзывы ───────────────────────────────

  Widget _reviewsSection(OkiColors c) {
    _ensureLoaded('reviews');
    if (_isBusy('reviews') && _reviews.isEmpty) return _sectionLoading(c, 'Загружаем отзывы…');
    if (_errorOf('reviews') != null) return _sectionError(c, 'reviews');
    final company = _company;
    return _stack([
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Text(
              (company?.rating ?? 0) > 0 ? company!.rating.toStringAsFixed(1).replaceAll('.', ',') : '—',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, height: 1.1, color: c.text),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Stars(rating: company?.rating ?? 0),
                  const SizedBox(height: 4),
                  Text(
                    '${company?.reviewsCount ?? 0} ${plural(company?.reviewsCount ?? 0, 'отзыв', 'отзыва', 'отзывов')} покупателей',
                    style: TextStyle(fontSize: 12.5, color: c.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (_reviews.isEmpty)
        OkiEmptyState(icon: Icons.rate_review_outlined, title: 'Отзывов пока нет', message: 'Когда покупатели оценят магазин, отзывы появятся здесь.')
      else
        for (final review in _reviews) _reviewCard(c, review),
    ]);
  }

  Widget _reviewCard(OkiColors c, Map<String, dynamic> review) {
    final rating = asDouble(review['rating']);
    final author = nonEmpty(review['reviewer_name']) ?? 'Покупатель';
    final title = nonEmpty(review['title']) ?? '';
    final comment = nonEmpty(review['comment']) ?? '';
    final response = nonEmpty(review['response']) ?? '';
    final id = '${review['id'] ?? ''}';
    return OkiCard(
      padding: const EdgeInsets.all(13),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                child: Text(initialsOf(author), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c.onContainer)),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(author, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text))),
              _Stars(rating: rating, size: 13),
            ],
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.text)),
          ],
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(comment, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text)),
          ],
          if (response.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ответ компании', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.primary)),
                  const SizedBox(height: 2),
                  Text(response, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text)),
                ],
              ),
            ),
          ],
          if (_canRespondReviews && id.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _openReviewResponse(review),
                style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                icon: Icon(response.isEmpty ? Icons.reply_rounded : Icons.edit_outlined, size: 15),
                label: Text(response.isEmpty ? 'Ответить' : 'Изменить ответ'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openReviewResponse(Map<String, dynamic> review) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReviewResponseSheet(review: review),
    );
    if (result == null || !mounted) return;
    final id = '${review['id'] ?? ''}';
    if (id.isEmpty) return;
    final api = context.read<AppState>().api;
    try {
      if (result['delete'] == true) {
        await api.deleteReviewResponse(id);
        if (!mounted) return;
        setState(() {
          _reviews = _reviews.map((r) => '${r['id']}' == id ? ({...r}..['response'] = null) : r).toList();
        });
        showOkiToast(context, 'Ответ удалён');
      } else {
        final text = '${result['response'] ?? ''}'.trim();
        if (text.isEmpty) return;
        final saved = await api.respondToReview(id, text);
        if (!mounted) return;
        final response = nonEmpty(saved['response']) ?? text;
        setState(() {
          _reviews = _reviews.map((r) => '${r['id']}' == id ? ({...r}..['response'] = response) : r).toList();
        });
        showOkiToast(context, 'Ответ опубликован');
      }
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ─────────────────────────────── Шопсы ───────────────────────────────

  Widget _storiesSection(OkiColors c) {
    _ensureLoaded('stories');
    if (_isBusy('stories') && _stories.isEmpty) return _sectionLoading(c, 'Загружаем шопсы…');
    if (_errorOf('stories') != null) return _sectionError(c, 'stories');
    final quota = _storyQuota;
    final freeRemaining = quota == null ? null : _intOf(quota['free_remaining']);
    final freeLimit = quota == null ? null : _intOf(quota['free_limit']);
    final price = quota == null ? 100 : _intOf(quota['price']);
    return _stack([
      _heading(
        c,
        'Шопсы магазина',
        hint: 'Короткие видео с привязкой к товару.',
        trailing: FilledButton.icon(
          key: const ValueKey('cw-new-story'),
          onPressed: _canManageStories ? _openStoryComposer : null,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 11)),
          icon: const Icon(Icons.add_rounded, size: 16),
          label: const Text('Новый', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      ),
      if (freeRemaining != null && freeLimit != null)
        Text(
          freeRemaining > 0
              ? 'Бесплатных шопсов в этом месяце: $freeRemaining из $freeLimit.'
              : 'Бесплатные шопсы закончились — $price ₽ за публикацию.',
          style: TextStyle(fontSize: 12, height: 1.45, color: c.muted),
        ),
      if (_stories.isEmpty)
        OkiEmptyState(icon: Icons.video_library_outlined, title: 'Шопсов пока нет', message: 'Опубликуйте первое короткое видео с товаром.')
      else
        for (final story in _stories) _storyCard(c, story),
    ]);
  }

  Future<void> _openStoryComposer() async {
    final company = _company;
    if (company == null) return;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CompanyStoryComposer(
        companyId: company.id,
        city: company.city.isNotEmpty ? company.city : context.read<AppState>().city,
        quota: _storyQuota,
      ),
    );
    if (result == null || !mounted) return;
    final story = result['story'];
    if (story is Map) {
      setState(() => _stories = [Map<String, dynamic>.from(story), ..._stories]);
    }
    final charged = _intOf(result['charged']);
    final remaining = result['free_remaining'];
    showOkiToast(
      context,
      charged > 0
          ? 'Шопс добавлен. Списано ${formatPrice(charged.toDouble())}'
          : 'Шопс добавлен бесплатно${remaining != null ? '. Осталось $remaining' : ''}',
    );
  }

  Future<void> _deleteCompanyStory(Map<String, dynamic> story) async {
    final id = '${story['id'] ?? ''}';
    if (id.isEmpty) return;
    final c = context.oki;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить шопс?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
        content: Text('Шопс будет удалён навсегда.', style: TextStyle(fontSize: 13.5, color: c.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: c.error, foregroundColor: Colors.white),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<AppState>().api.deleteCompanyStory(id);
      if (!mounted) return;
      setState(() => _stories = _stories.where((s) => '${s['id']}' != id).toList());
      showOkiToast(context, 'Шопс удалён');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Widget _storyCard(OkiColors c, Map<String, dynamic> story) {
    final id = '${story['id'] ?? ''}';
    final caption = nonEmpty(story['caption']) ?? 'Шопс';
    final views = _intOf(story['views']);
    final expires = story['expires_at'];
    final outOfStock = story['is_out_of_stock'] == true;
    final hasListing = nonEmpty(story['listing_id']) != null;
    // Шопс — видео: превью берём только из обложки, иначе OkiImage пытался
    // бы декодировать mp4 как картинку.
    final image = nonEmpty(story['cover_image']);
    final isVideo = '${story['media_type'] ?? 'video'}' == 'video';
    return OkiCard(
      padding: const EdgeInsets.all(12),
      radius: 15,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(11)),
                clipBehavior: Clip.antiAlias,
                child: image == null
                    ? Icon(Icons.play_circle_outline_rounded, size: 20, color: c.muted)
                    : OkiImage(url: image, icon: Icons.play_circle_outline_rounded, iconSize: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(caption, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text)),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 3,
                      children: [
                        Text('$views просмотров', style: TextStyle(fontSize: 11, color: c.muted)),
                        if (expires != null) Text('до ${formatDate(expires)}', style: TextStyle(fontSize: 11, color: c.muted)),
                        if (isVideo) OkiPill(label: 'Видео', icon: Icons.play_arrow_rounded, background: c.low, foreground: c.muted),
                        if (outOfStock) OkiPill(label: 'Нет в наличии', background: c.errorBg, foreground: c.error),
                      ],
                    ),
                  ],
                ),
              ),
              if (_canManageStories && id.isNotEmpty)
                IconButton(
                  key: ValueKey('cw-story-delete-$id'),
                  onPressed: () => _deleteCompanyStory(story),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Удалить шопс',
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.muted),
                ),
            ],
          ),
          if (_canManageStories && id.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _toggleStoryAvailability(story, !outOfStock),
                style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                icon: Icon(outOfStock ? Icons.inventory_rounded : Icons.remove_shopping_cart_outlined, size: 15),
                label: Text(outOfStock ? 'Вернуть в продажу' : 'Нет в наличии'),
              ),
            ),
            if (!hasListing)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text('Пометка доступна только для шопса с товаром.', style: TextStyle(fontSize: 11, color: c.muted)),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _toggleStoryAvailability(Map<String, dynamic> story, bool outOfStock) async {
    final company = _company;
    final id = '${story['id'] ?? ''}';
    if (company == null || id.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.setCompanyStoryAvailability(company.id, id, outOfStock);
      if (!mounted) return;
      setState(() {
        _stories = _stories.map((s) {
          if ('${s['id']}' != id) return s;
          return {
            ...s,
            'is_out_of_stock': updated['is_out_of_stock'] ?? outOfStock,
          };
        }).toList();
      });
      showOkiToast(context, outOfStock ? 'Отмечено «Нет в наличии»' : 'Товар снова в продаже');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ─────────────────────────────── Активность ───────────────────────────────

  Widget _activitySection(OkiColors c) {
    _ensureLoaded('activity');
    if (_isBusy('activity') && _activity.isEmpty) return _sectionLoading(c, 'Загружаем активность…');
    if (_errorOf('activity') != null) return _sectionError(c, 'activity');
    if (_activity.isEmpty) {
      return OkiEmptyState(icon: Icons.timeline_rounded, title: 'Активности пока нет', message: 'Здесь появятся товары, шопсы, посты, подписчики и новые сотрудники компании.');
    }
    return OkiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(c, 'Активность компании', hint: 'Что происходило в компании последнее время.'),
          const SizedBox(height: 8),
          for (var i = 0; i < _activity.length; i++) ...[
            if (i > 0) Divider(height: 16, color: c.outline.withValues(alpha: 0.4)),
            _activityRow(c, _activity[i]),
          ],
        ],
      ),
    );
  }

  Widget _activityRow(OkiColors c, Map<String, dynamic> event) {
    final kind = '${event['kind'] ?? ''}';
    final icon = switch (kind) {
      'listing' => Icons.inventory_2_outlined,
      'story' => Icons.play_circle_outline_rounded,
      'post' => Icons.article_outlined,
      'subscriber' => Icons.person_add_alt_1_rounded,
      'member' => Icons.group_add_outlined,
      _ => Icons.bolt_rounded,
    };
    final title = nonEmpty(event['title']) ??
        switch (kind) {
          'subscriber' => 'Новый подписчик',
          'member' => 'Новый участник команды',
          _ => 'Событие компании',
        };
    final author = nonEmpty(event['author']);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(9)),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: c.primary),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
              const SizedBox(height: 2),
              Text(
                [
                  if (author != null) author,
                  if (event['created_at'] != null) formatDate(event['created_at']),
                ].join(' · '),
                style: TextStyle(fontSize: 11, color: c.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────── Аналитика ───────────────────────────────

  Widget _analyticsSection(OkiColors c) {
    _ensureLoaded('analytics');
    final periods = const [('week', 'Неделя'), ('month', 'Месяц'), ('quarter', 'Квартал')];
    final error = _errorOf('analytics');
    return _stack([
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final p in periods)
            OkiChip(
              key: ValueKey('cw-analytics-${p.$1}'),
              label: p.$2,
              selected: _analyticsPeriod == p.$1,
              onTap: () {
                if (_analyticsPeriod == p.$1) return;
                setState(() {
                  _analyticsPeriod = p.$1;
                  _errors.remove('analytics');
                  _loaded.remove('analytics');
                });
              },
            ),
        ],
      ),
      if (_isBusy('analytics') && _analytics.isEmpty)
        _sectionLoading(c, 'Загружаем аналитику…')
      else if (error != null)
        _sectionError(
          c,
          'analytics',
          actionLabel: error.toLowerCase().contains('не подключена') ? 'Подключить' : null,
          onAction: error.toLowerCase().contains('не подключена') ? () => Navigator.of(context).pushNamed('/pricing') : null,
        )
      else ...[
        _metricsWrap(c, [
          ('Просмотры', '${_intOf(ApiClient.asMap(_analytics['totals'])['views'])}', Icons.visibility_outlined),
          ('Контакты', '${_intOf(ApiClient.asMap(_analytics['totals'])['contacts'])}', Icons.phone_outlined),
          ('Избранное', '${_intOf(ApiClient.asMap(_analytics['totals'])['favorites'])}', Icons.favorite_border_rounded),
          ('Сообщения', '${_intOf(ApiClient.asMap(_analytics['totals'])['messages'])}', Icons.chat_bubble_outline_rounded),
        ]),
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _heading(c, 'Просмотры по дням', hint: 'За выбранный период · конверсия ${ApiClient.asMap(_analytics['totals'])['conversion'] ?? 0}%'),
              const SizedBox(height: 10),
              _dailyChart(c),
            ],
          ),
        ),
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _heading(c, 'География', hint: 'Города активных объявлений.'),
              const SizedBox(height: 8),
              if (ApiClient.asList(_analytics['cities']).isEmpty)
                Text('Нет данных по городам.', style: TextStyle(fontSize: 12.5, color: c.muted))
              else
                for (final row in ApiClient.asList(_analytics['cities']))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.location_on_outlined, size: 15, color: c.muted),
                        const SizedBox(width: 6),
                        Expanded(child: Text(nonEmpty(row['city']) ?? 'Город не указан', style: TextStyle(fontSize: 12.5, color: c.text))),
                        Text('${_intOf(row['cnt'])}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.text)),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    ]);
  }

  Widget _dailyChart(OkiColors c) {
    final daily = ApiClient.asList(_analytics['daily']);
    if (daily.isEmpty) return Text('Нет данных за период.', style: TextStyle(fontSize: 12.5, color: c.muted));
    var maxViews = 0.0;
    for (final row in daily) {
      final v = asDouble(row['views']);
      if (v > maxViews) maxViews = v;
    }
    final shown = daily.length > 30 ? daily.sublist(daily.length - 30) : daily;
    return SizedBox(
      height: 90,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final row in shown)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Container(
                  height: maxViews <= 0 ? 4 : 8 + 74 * (asDouble(row['views']) / maxViews),
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ─────────────────────────────── Сотрудники ───────────────────────────────

  Widget _membersSection(OkiColors c) {
    _ensureLoaded('members');
    if (_isBusy('members') && _members.isEmpty) return _sectionLoading(c, 'Загружаем участников…');
    if (_errorOf('members') != null) return _sectionError(c, 'members');
    return _stack([
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(
              c,
              'Участники компании',
              hint: 'Владелец видит всех и управляет правами модераторов.',
              trailing: FilledButton.icon(
                onPressed: _openInviteDialog,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10), textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 15),
                label: const Text('Пригласить'),
              ),
            ),
            const SizedBox(height: 6),
            if (_members.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text('Список участников пуст.', style: TextStyle(fontSize: 12.5, color: c.muted)),
              )
            else
              for (var i = 0; i < _members.length; i++) ...[
                if (i > 0) Divider(height: 16, color: c.outline.withValues(alpha: 0.4)),
                _memberRow(c, _members[i]),
              ],
          ],
        ),
      ),
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(c, 'Приглашения', hint: 'Ссылка действует 7 дней.'),
            const SizedBox(height: 6),
            if (_invites.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text('Активных приглашений нет.', style: TextStyle(fontSize: 12.5, color: c.muted)),
              )
            else
              for (var i = 0; i < _invites.length; i++) ...[
                if (i > 0) Divider(height: 14, color: c.outline.withValues(alpha: 0.4)),
                _inviteRow(c, _invites[i]),
              ],
          ],
        ),
      ),
      _webOnlyCard(
        c,
        title: 'Передача владения и расширенные настройки',
        description: 'Передача владения компанией и полные настройки команды доступны в веб-кабинете.',
      ),
    ]);
  }

  Widget _memberRow(OkiColors c, Map<String, dynamic> member) {
    final id = '${member['id'] ?? ''}';
    final isOwner = '${member['role']}' == 'owner';
    final name = nonEmpty(member['name']) ?? 'Участник';
    final email = nonEmpty(member['email']) ?? '';
    final flags = <String>[
      if (member['can_manage_products'] == true) 'Товары',
      if (member['can_manage_listings'] == true) 'Объявления',
      if (member['can_manage_orders'] == true) 'Заказы',
      if (member['can_manage_stories'] == true) 'Шопсы',
      if (member['can_respond_reviews'] == true) 'Отзывы',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: isOwner ? c.primaryContainer : c.low, shape: BoxShape.circle),
            child: Text(initialsOf(name), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: isOwner ? c.onContainer : c.muted)),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text))),
                    const SizedBox(width: 5),
                    OkiPill(
                      label: isOwner ? 'Владелец' : 'Модератор',
                      background: isOwner ? c.primaryContainer : c.container,
                      foreground: isOwner ? c.onContainer : c.muted,
                      fontSize: 9.5,
                    ),
                  ],
                ),
                if (email.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.muted)),
                ],
                if (!isOwner && flags.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(flags.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: c.muted)),
                ],
              ],
            ),
          ),
          if (!isOwner) ...[
            IconButton(
              tooltip: 'Права',
              visualDensity: VisualDensity.compact,
              onPressed: id.isEmpty ? null : () => _openMemberRights(member),
              icon: Icon(Icons.tune_rounded, size: 18, color: c.muted),
            ),
            IconButton(
              tooltip: 'Удалить',
              visualDensity: VisualDensity.compact,
              onPressed: id.isEmpty ? null : () => _confirmRemoveMember(member),
              icon: Icon(Icons.person_remove_outlined, size: 18, color: c.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _inviteRow(OkiColors c, Map<String, dynamic> invite) {
    final id = '${invite['id'] ?? ''}';
    final used = invite['used_at'] != null;
    final role = '${invite['role'] ?? 'moderator'}';
    return Row(
      children: [
        Icon(used ? Icons.check_circle_outline_rounded : Icons.mail_outline_rounded, size: 17, color: used ? c.success : c.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nonEmpty(invite['email']) ?? 'Приглашение', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
              Text(
                '${role == 'owner' ? 'Владелец' : 'Модератор'} · ${used ? 'принято' : 'ожидает'} · ${formatDate(invite['created_at'])}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: c.muted),
              ),
            ],
          ),
        ),
        if (!used && id.isNotEmpty)
          IconButton(
            tooltip: 'Отозвать',
            visualDensity: VisualDensity.compact,
            onPressed: () => _revokeInvite(invite),
            icon: Icon(Icons.close_rounded, size: 17, color: c.muted),
          ),
      ],
    );
  }

  Future<void> _openMemberRights(Map<String, dynamic> member) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MemberRightsSheet(member: member),
    );
    if (result == null || !mounted) return;
    final company = _company;
    final id = '${member['id'] ?? ''}';
    if (company == null || id.isEmpty) return;
    try {
      final updated = await context.read<AppState>().api.updateCompanyMember(company.id, id, result);
      if (!mounted) return;
      setState(() {
        _members = _members.map((m) => '${m['id']}' == id ? {...m, ...updated} : m).toList();
      });
      showOkiToast(context, 'Права обновлены');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _confirmRemoveMember(Map<String, dynamic> member) async {
    final c = context.oki;
    final name = nonEmpty(member['name']) ?? 'участника';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить участника?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
        content: Text('$name потеряет доступ к кабинету компании.', style: TextStyle(fontSize: 13, height: 1.45, color: c.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: c.error),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final company = _company;
    final id = '${member['id'] ?? ''}';
    if (company == null || id.isEmpty) return;
    try {
      await context.read<AppState>().api.removeCompanyMember(company.id, id);
      if (!mounted) return;
      setState(() => _members = _members.where((m) => '${m['id']}' != id).toList());
      showOkiToast(context, 'Участник удалён');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _openInviteDialog() async {
    final company = _company;
    if (company == null) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _InviteMemberDialog(),
    );
    if (result == null || !mounted) return;
    try {
      final created = await context.read<AppState>().api.inviteCompanyMember(
            company.id,
            email: '${result['email'] ?? ''}',
            role: '${result['role'] ?? 'moderator'}',
          );
      if (!mounted) return;
      final invite = created['invite'] is Map ? ApiClient.asMap(created['invite']) : const <String, dynamic>{};
      setState(() => _invites = [if (invite.isNotEmpty) invite, ..._invites]);
      final link = (created['link'] ?? '').toString();
      final fullLink = link.isEmpty ? '' : AppConfig.absolute(link);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final c = ctx.oki;
          return AlertDialog(
            backgroundColor: c.surface,
            title: Text('Приглашение создано', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Отправьте сотруднику ссылку для вступления:', style: TextStyle(fontSize: 13, color: c.muted)),
                const SizedBox(height: 8),
                SelectableText(fullLink.isEmpty ? link : fullLink, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
              ],
            ),
            actions: [
              if ((fullLink.isEmpty ? link : fullLink).isNotEmpty)
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: fullLink.isEmpty ? link : fullLink));
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Скопировать'),
                ),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Готово')),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _revokeInvite(Map<String, dynamic> invite) async {
    final company = _company;
    final id = '${invite['id'] ?? ''}';
    if (company == null || id.isEmpty) return;
    try {
      await context.read<AppState>().api.revokeCompanyInvite(company.id, id);
      if (!mounted) return;
      setState(() => _invites = _invites.where((i) => '${i['id']}' != id).toList());
      showOkiToast(context, 'Приглашение отозвано');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ─────────────────────────────── Продвижение ───────────────────────────────

  Widget _promoSection(OkiColors c) {
    _ensureLoaded('promo');
    if (_isBusy('promo') && _serviceOrders.isEmpty) return _sectionLoading(c, 'Загружаем услуги…');
    if (_errorOf('promo') != null) return _sectionError(c, 'promo');
    final active = _serviceOrders.where((o) => '${o['status']}' == 'active').toList();
    return _stack([
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(c, 'Активные услуги', hint: 'Реклама, премиум-витрина и другие возможности компании.'),
            const SizedBox(height: 8),
            if (_serviceOrders.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text('Активных услуг нет.', style: TextStyle(fontSize: 12.5, color: c.muted)),
              )
            else
              for (var i = 0; i < _serviceOrders.length; i++) ...[
                if (i > 0) Divider(height: 14, color: c.outline.withValues(alpha: 0.4)),
                _serviceRow(c, _serviceOrders[i]),
              ],
          ],
        ),
      ),
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: Icon(Icons.campaign_outlined, size: 19, color: c.onContainer),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Продвижение магазина', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                      const SizedBox(height: 2),
                      Text(
                        'Реклама на главной, VIP-витрина и поднятие показываются выше в каталоге магазинов.',
                        style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pushNamed('/pricing'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
              icon: const Icon(Icons.star_outline_rounded, size: 17),
              label: const Text('Выбрать услугу'),
            ),
            if (active.isEmpty) ...[
              const SizedBox(height: 6),
              Text('После оплаты услуга появится здесь автоматически.', style: TextStyle(fontSize: 11.5, color: c.muted)),
            ],
          ],
        ),
      ),
      _webOnlyCard(
        c,
        title: 'SEO, поддомен и рекламные кампании',
        description: 'Тонкая настройка продвижения, SEO-ссылки и поддомен магазина доступны в веб-кабинете.',
      ),
    ]);
  }

  Widget _serviceRow(OkiColors c, Map<String, dynamic> order) {
    final name = nonEmpty(order['name']) ?? 'Услуга';
    final status = '${order['status'] ?? ''}';
    final expires = order['expires_at'];
    final active = status == 'active';
    final days = expires == null ? null : _daysLeft(expires);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(active ? Icons.check_circle_outline_rounded : Icons.schedule_rounded, size: 17, color: active ? c.success : c.warning),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text)),
              const SizedBox(height: 2),
              Text(
                [
                  active ? 'Активна' : 'Ожидает оплаты',
                  if (expires != null) 'до ${formatDate(expires)}',
                  if (days != null) (days < 0 ? 'истекла' : 'осталось $days дн.'),
                ].join(' · '),
                style: TextStyle(fontSize: 11, color: days != null && days <= 3 ? c.error : c.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int? _daysLeft(dynamic expiresAt) {
    final raw = expiresAt?.toString() ?? '';
    final date = DateTime.tryParse(raw);
    if (date == null) return null;
    return (date.difference(DateTime.now()).inMilliseconds / 86400000).ceil();
  }

  // ─────────────────────────────── Уведомления ───────────────────────────────

  Widget _notificationsSection(OkiColors c) {
    _ensureLoaded('notifications');
    if (_isBusy('notifications') && _verification.isEmpty) return _sectionLoading(c, 'Загружаем уведомления…');
    if (_errorOf('notifications') != null) return _sectionError(c, 'notifications');

    final notices = <(IconData, String, Color)>[];
    final status = '${_verification['verification_status'] ?? 'none'}';
    if (status == 'pending') notices.add((Icons.schedule_rounded, 'Заявка на верификацию компании ожидает проверки администрации.', c.warning));
    if (status == 'rejected') notices.add((Icons.error_outline_rounded, 'Верификация отклонена. Отправьте заявку повторно в веб-кабинете.', c.error));
    if (status == 'approved') notices.add((Icons.verified_rounded, 'Компания прошла верификацию.', c.success));
    for (final order in _serviceOrders) {
      if ('${order['status']}' != 'active') continue;
      final days = _daysLeft(order['expires_at']);
      if (days != null && days <= 7) {
        notices.add((
          Icons.hourglass_bottom_rounded,
          'Услуга «${nonEmpty(order['name']) ?? 'Без названия'}» ${days < 0 ? 'истекла' : 'заканчивается через $days дн.'}.',
          days <= 3 ? c.error : c.warning,
        ));
      }
    }

    return _stack([
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(c, 'Уведомления компании', hint: 'Важное по магазину и услугам.'),
            const SizedBox(height: 8),
            if (notices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline_rounded, size: 18, color: c.success),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Новых уведомлений по компании нет.', style: TextStyle(fontSize: 12.5, color: c.muted))),
                  ],
                ),
              )
            else
              for (final notice in notices)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(notice.$1, size: 17, color: notice.$3),
                      const SizedBox(width: 8),
                      Expanded(child: Text(notice.$2, style: TextStyle(fontSize: 12.5, height: 1.45, color: c.text))),
                    ],
                  ),
                ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pushNamed('/notifications'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(40)),
              icon: const Icon(Icons.notifications_none_rounded, size: 17),
              label: const Text('Все уведомления аккаунта'),
            ),
          ],
        ),
      ),
      if (_isOwner)
        _webOnlyCard(
          c,
          title: 'Настройки уведомлений компании',
          description: 'Тонкая настройка рассылок и уведомлений магазина доступна в веб-кабинете.',
        ),
    ]);
  }
}

// ─────────────────────────── Вспомогательные виджеты ───────────────────────────

/// Звёзды рейтинга.
class _Stars extends StatelessWidget {
  const _Stars({required this.rating, this.size = 15});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFE0A100);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 5; i++)
          Icon(i < rating.round() ? Icons.star_rounded : Icons.star_border_rounded, size: size, color: gold),
      ],
    );
  }
}

/// Нижняя шторка ответа на отзыв.
class _ReviewResponseSheet extends StatefulWidget {
  const _ReviewResponseSheet({required this.review});

  final Map<String, dynamic> review;

  @override
  State<_ReviewResponseSheet> createState() => _ReviewResponseSheetState();
}

class _ReviewResponseSheetState extends State<_ReviewResponseSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: nonEmpty(widget.review['response']) ?? '');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final hasResponse = (nonEmpty(widget.review['response']) ?? '').isNotEmpty;
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4)))),
            const SizedBox(height: 14),
            Text('Ответ на отзыв', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
            const SizedBox(height: 4),
            Text(
              nonEmpty(widget.review['comment']) ?? 'Отзыв покупателя',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('cw-review-response-field'),
              controller: _controller,
              maxLines: 5,
              minLines: 3,
              maxLength: 2000,
              style: TextStyle(fontSize: 14, height: 1.45, color: c.text),
              decoration: const InputDecoration(hintText: 'Спасибо за отзыв…'),
            ),
            const SizedBox(height: 4),
            FilledButton.icon(
              onPressed: () {
                final text = _controller.text.trim();
                if (text.isEmpty) return;
                Navigator.of(context).pop({'response': text});
              },
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(hasResponse ? 'Обновить ответ' : 'Опубликовать ответ'),
            ),
            if (hasResponse) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop({'delete': true}),
                style: OutlinedButton.styleFrom(foregroundColor: c.error),
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('Удалить ответ'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Нижняя шторка прав модератора.
class _MemberRightsSheet extends StatefulWidget {
  const _MemberRightsSheet({required this.member});

  final Map<String, dynamic> member;

  @override
  State<_MemberRightsSheet> createState() => _MemberRightsSheetState();
}

class _MemberRightsSheetState extends State<_MemberRightsSheet> {
  static const _flags = <(String, String)>[
    ('can_manage_products', 'Товары и категории'),
    ('can_manage_listings', 'Объявления'),
    ('can_manage_orders', 'Заказы'),
    ('can_manage_stories', 'Шопсы и посты'),
    ('can_respond_reviews', 'Ответы на отзывы'),
  ];

  late final Map<String, bool> _values = {
    for (final flag in _flags) flag.$1: widget.member[flag.$1] == true,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final name = nonEmpty(widget.member['name']) ?? 'Участник';
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4)))),
            const SizedBox(height: 14),
            Text('Права модератора', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
            const SizedBox(height: 2),
            Text(name, style: TextStyle(fontSize: 13, color: c.muted)),
            const SizedBox(height: 8),
            for (final flag in _flags)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(flag.$2, style: TextStyle(fontSize: 13.5, color: c.text)),
                value: _values[flag.$1] ?? false,
                onChanged: (v) => setState(() => _values[flag.$1] = v),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(Map<String, dynamic>.from(_values)),
              child: const Text('Сохранить права'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Диалог приглашения участника по email.
class _InviteMemberDialog extends StatefulWidget {
  const _InviteMemberDialog();

  @override
  State<_InviteMemberDialog> createState() => _InviteMemberDialogState();
}

class _InviteMemberDialogState extends State<_InviteMemberDialog> {
  final _email = TextEditingController();
  String _role = 'moderator';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());
    return AlertDialog(
      backgroundColor: c.surface,
      title: Text('Пригласить в компанию', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('cw-invite-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'email сотрудника'),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'moderator', label: Text('Модератор')),
              ButtonSegment(value: 'owner', label: Text('Владелец')),
            ],
            selected: {_role},
            onSelectionChanged: (v) => setState(() => _role = v.first),
          ),
          const SizedBox(height: 8),
          Text(
            _role == 'owner'
                ? 'Передача владения: текущий владелец станет модератором.'
                : 'Модератор получит доступ по выбранным правам.',
            style: TextStyle(fontSize: 11.5, height: 1.4, color: c.muted),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton(
          onPressed: valid
              ? () => Navigator.of(context).pop({'email': _email.text.trim(), 'role': _role})
              : null,
          child: const Text('Пригласить'),
        ),
      ],
    );
  }
}

/// Раздел «AI-помощник» кабинета компании (владелец):
/// услуга `co_ai_bot`, настройки, статистика и тестовый чат с GigaChat.
class _AiBotPanel extends StatefulWidget {
  const _AiBotPanel({required this.companyId});

  final String companyId;

  @override
  State<_AiBotPanel> createState() => _AiBotPanelState();
}

class _AiBotPanelState extends State<_AiBotPanel> {
  static const _emptyBot = {
    'enabled': false,
    'name': 'AI-помощник',
    'greeting': '',
    'instructions': '',
    'fallback': '',
    'notify_owner': true,
  };

  final TextEditingController _name = TextEditingController();
  final TextEditingController _greeting = TextEditingController();
  final TextEditingController _instructions = TextEditingController();
  final TextEditingController _fallback = TextEditingController();
  final TextEditingController _testMsg = TextEditingController();

  bool _loading = true;
  bool _failed = false;
  bool _buying = false;
  bool _saving = false;
  bool _testBusy = false;
  Map<String, dynamic> _data = const {};
  Map<String, dynamic> _bot = Map<String, dynamic>.from(_emptyBot);
  final List<(bool, String)> _testLog = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant _AiBotPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.companyId != widget.companyId) {
      _testLog.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _greeting.dispose();
    _instructions.dispose();
    _fallback.dispose();
    _testMsg.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await context.read<AppState>().api.fetchAiBot(widget.companyId);
      if (!mounted) return;
      final bot = data['bot'] is Map ? Map<String, dynamic>.from(data['bot'] as Map) : <String, dynamic>{};
      final merged = {..._emptyBot, ...bot};
      setState(() {
        _data = data;
        _bot = merged;
        _name.text = '${merged['name'] ?? ''}';
        _greeting.text = '${merged['greeting'] ?? ''}';
        _instructions.text = '${merged['instructions'] ?? ''}';
        _fallback.text = '${merged['fallback'] ?? ''}';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  bool get _active => _data['active'] == true;
  bool get _canEdit => _data['can_edit'] == true;
  Map<String, dynamic>? get _service =>
      _data['service'] is Map ? Map<String, dynamic>.from(_data['service'] as Map) : null;
  Map<String, dynamic> get _stats =>
      _data['stats'] is Map ? Map<String, dynamic>.from(_data['stats'] as Map) : const {};

  Future<void> _connect() async {
    final service = _service;
    if (service == null || _buying) return;
    setState(() => _buying = true);
    try {
      final state = context.read<AppState>();
      final res = await state.buyService(
        name: 'AI-помощник в чате',
        price: asDouble(service['price']),
        serviceId: '${service['id'] ?? ''}',
        companyId: widget.companyId,
      );
      if (!mounted) return;
      showOkiToast(context, res.message, error: !res.ok);
      if (res.ok) await _load();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !_canEdit || !_active) return;
    setState(() => _saving = true);
    try {
      final bot = await context.read<AppState>().api.saveAiBot(widget.companyId, {
        'enabled': _bot['enabled'] == true,
        'name': _name.text.trim(),
        'greeting': _greeting.text.trim(),
        'instructions': _instructions.text.trim(),
        'fallback': _fallback.text.trim(),
        'notify_owner': _bot['notify_owner'] == true,
      });
      if (!mounted) return;
      final merged = {..._emptyBot, ...bot};
      setState(() {
        _bot = merged;
        _name.text = '${merged['name'] ?? ''}';
        _greeting.text = '${merged['greeting'] ?? ''}';
        _instructions.text = '${merged['instructions'] ?? ''}';
        _fallback.text = '${merged['fallback'] ?? ''}';
      });
      showOkiToast(context, 'Настройки AI-помощника сохранены');
    } catch (e) {
      // 403 (нет подписки / не владелец) и другие ошибки показываем как есть.
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _runTest() async {
    final text = _testMsg.text.trim();
    if (text.isEmpty || _testBusy || !_canEdit || !_active) return;
    setState(() {
      _testBusy = true;
      _testLog.add((true, text));
      _testMsg.clear();
    });
    try {
      final reply = await context.read<AppState>().api.testAiBot(widget.companyId, text);
      if (!mounted) return;
      setState(() => _testLog.add((false, reply)));
    } catch (e) {
      // 429 (лимит 10 проверок/час) и 502 (GigaChat недоступен).
      if (mounted) setState(() => _testLog.add((false, errorMessage(e))));
    } finally {
      if (mounted) setState(() => _testBusy = false);
    }
  }

  Widget _field(OkiColors c, String label, TextEditingController ctrl,
      {int maxLength = 300, int maxLines = 1, String? hint, required bool enabled}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.muted)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          enabled: enabled,
          maxLength: maxLength,
          maxLines: maxLines,
          style: TextStyle(fontSize: 13.5, color: c.text),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12.5, color: c.muted),
            filled: true,
            fillColor: c.low,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.outline)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.outline)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.primary)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    if (_loading) {
      return OkiCard(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(child: Column(
          children: [
            const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)),
            const SizedBox(height: 10),
            Text('Загружаем настройки AI-помощника…', style: TextStyle(fontSize: 12.5, color: c.muted)),
          ],
        )),
      );
    }
    if (_failed) {
      return OkiCard(
        color: c.errorBg,
        borderColor: c.error.withValues(alpha: 0.35),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Не удалось загрузить настройки AI-помощника.', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.error)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Повторить'),
            ),
          ],
        ),
      );
    }

    final service = _service;
    final enabled = _canEdit && _active;
    final stats = _stats;
    final replies = asInt(stats['replies_30d']);
    final conversations = asInt(stats['conversations_30d']);
    final price = service == null ? 0.0 : asDouble(service['price']);
    final days = asInt(service?['duration_days']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Icon(Icons.smart_toy_outlined, size: 20, color: c.onContainer),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI-помощник в чате', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
                        const SizedBox(height: 2),
                        Text('Бот отвечает покупателям от лица магазина на базе GigaChat.', style: TextStyle(fontSize: 12, height: 1.4, color: c.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              OkiPill(
                label: _active ? 'Подключено' : 'Не подключено',
                icon: _active ? Icons.check_circle_outline_rounded : Icons.schedule_rounded,
                background: _active ? c.success.withValues(alpha: 0.14) : c.low,
                foreground: _active ? c.success : c.muted,
                fontSize: 11,
              ),
              if (_active) ...[
                const SizedBox(height: 10),
                Text(
                  [
                    if (_data['expires_at'] != null) 'Действует до ${formatDate(_data['expires_at'])}',
                    'Ответов за 30 дней: $replies · диалогов: $conversations',
                  ].join('\n'),
                  style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text),
                ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  'AI-помощник отвечает покупателям круглосуточно и берёт на себя типовые вопросы.',
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted),
                ),
              ],
              if (service != null) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _buying ? null : _connect,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                  icon: _buying
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Icon(_active ? Icons.autorenew_rounded : Icons.auto_awesome_outlined, size: 17),
                  label: Text(_active
                      ? 'Продлить за ${formatPrice(price)}'
                      : 'Подключить за ${formatPrice(price)} / $days дн.'),
                ),
              ] else if (!_active) ...[
                const SizedBox(height: 8),
                Text('Услуга временно недоступна.', style: TextStyle(fontSize: 12, color: c.muted)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Настройки бота', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text))),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: enabled && !_saving ? _save : null,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    child: _saving
                        ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Сохранить'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _canEdit ? 'Изменения применяются к новым ответам в чате.' : 'Редактировать может только владелец компании.',
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('Включить автоответы в чатах', style: TextStyle(fontSize: 13.5, color: c.text)),
                value: _bot['enabled'] == true,
                onChanged: enabled ? (v) => setState(() => _bot['enabled'] = v) : null,
              ),
              const SizedBox(height: 8),
              _field(c, 'Имя помощника', _name, maxLength: 60, hint: 'AI-помощник', enabled: enabled),
              const SizedBox(height: 10),
              _field(c, 'Приветствие (для первого сообщения)', _greeting, maxLength: 300, maxLines: 2,
                  hint: 'Здравствуйте! Я помощник магазина, чем могу помочь?', enabled: enabled),
              const SizedBox(height: 10),
              _field(c, 'Инструкции: как отвечать, тон, что предлагать', _instructions, maxLength: 3000, maxLines: 5,
                  hint: 'Отвечай дружелюбно и коротко; уточняй город доставки…', enabled: enabled),
              const SizedBox(height: 10),
              _field(c, 'Фраза, если бот не уверен', _fallback, maxLength: 300,
                  hint: 'Уточню у владельца магазина и вернусь с ответом.', enabled: enabled),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('Уведомлять владельца, если бот не смог ответить', style: TextStyle(fontSize: 13, color: c.text)),
                value: _bot['notify_owner'] == true,
                onChanged: enabled ? (v) => setState(() => _bot['notify_owner'] = v) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Проверка ответа', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 3),
              Text('Тестовый вопрос не попадает в реальные чаты и не тратит лимиты бота.', style: TextStyle(fontSize: 12, color: c.muted)),
              const SizedBox(height: 10),
              if (_testLog.isEmpty)
                Text('Задайте вопрос, чтобы увидеть, как ответит бот.', style: TextStyle(fontSize: 12.5, color: c.muted))
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _testLog.length,
                    itemBuilder: (_, i) {
                      final item = _testLog[i];
                      return Align(
                        alignment: item.$1 ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
                          decoration: BoxDecoration(
                            color: item.$1 ? c.primary : c.low,
                            borderRadius: BorderRadius.circular(14),
                            border: item.$1 ? null : Border.all(color: c.outline.withValues(alpha: 0.5)),
                          ),
                          child: Text(
                            item.$2,
                            style: TextStyle(fontSize: 13, height: 1.4, color: item.$1 ? c.onPrimary : c.text),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (_testBusy) ...[
                const SizedBox(height: 6),
                Text('GigaChat думает…', style: TextStyle(fontSize: 12, color: c.muted)),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _testMsg,
                      enabled: enabled && !_testBusy,
                      maxLength: 500,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _runTest(),
                      style: TextStyle(fontSize: 13.5, color: c.text),
                      decoration: InputDecoration(
                        hintText: 'Например: есть ли доставка?',
                        hintStyle: TextStyle(fontSize: 12.5, color: c.muted),
                        filled: true,
                        fillColor: c.low,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.outline)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.outline)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: enabled && !_testBusy && _testMsg.text.trim().isNotEmpty ? _runTest : null,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    tooltip: 'Проверить',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
