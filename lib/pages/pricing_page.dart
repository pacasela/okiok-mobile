import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_config.dart';
import '../core/formatters.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

class _Service {
  const _Service({
    required this.code,
    required this.rawCode,
    required this.target,
    required this.requiresSlug,
    required this.name,
    required this.price,
    required this.days,
    required this.description,
    required this.icon,
  });

  /// id услуги в API (`service_id`).
  final String code;

  /// Код услуги (`bump`, `co_seo`, `pkg_advanced`…).
  final String rawCode;

  /// `individual` — для объявлений, `company` / `package` — для компаний.
  final String target;
  final bool requiresSlug;
  final String name;
  final double price;
  final int days;
  final String description;
  final IconData icon;

  bool get isCompany => target == 'company' || target == 'package';
  bool get isPackage => target == 'package';

  /// SEO-ссылка нужна и для самой услуги, и для пакетов, включающих её.
  bool get needsSeoSlug =>
      requiresSlug || const {'co_seo', 'pkg_advanced', 'pkg_premium'}.contains(rawCode);
}

String _daysLabel(int days) {
  final n = days;
  if (n % 10 == 1 && n % 100 != 11) return '$n день';
  if (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) return '$n дня';
  return '$n дней';
}

/// Платные услуги и продвижение (`PricingPage.tsx`): сегмент «Для объявлений /
/// Для компаний», тарифы, отдельные услуги, адрес магазина и оплата с баланса.
class PricingPage extends StatefulWidget {
  const PricingPage({super.key, this.promoteId});

  final String? promoteId;

  @override
  State<PricingPage> createState() => _PricingPageState();
}

class _PricingPageState extends State<PricingPage> {
  String _tab = 'individual';
  String? _buyingKey;
  String? _successKey;

  bool _servicesLoaded = false;
  bool _servicesLoading = false;
  List<_Service>? _apiIndividual;
  List<_Service>? _apiCompany;
  List<_Service> _apiPackages = const [];
  Map<String, dynamic>? _packageMatrix;
  bool _matrixLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadServices();
    });
  }

  /// Загружает каталог услуг из API (`GET /services`).
  Future<void> _loadServices() async {
    if (_servicesLoaded || _servicesLoading || !mounted) return;
    final state = context.read<AppState>();
    setState(() {
      _servicesLoaded = true;
      _servicesLoading = true;
    });
    try {
      final rows = await state.api.fetchServices();
      final individual = <_Service>[];
      final company = <_Service>[];
      final packages = <_Service>[];
      for (final row in rows) {
        final rawCode = '${row['code'] ?? ''}';
        // Свой домен магазина убран из приложения; «Сторис» покупается через
        // публикацию шопса, а не через каталог услуг (как и в веб-версии).
        if (rawCode.isEmpty || rawCode == 'story' || rawCode == 'co_domain_rent' || rawCode == 'co_domain_buy') continue;
        final svc = _fromApiService(row);
        switch (svc.target) {
          case 'company':
            company.add(svc);
          case 'package':
            packages.add(svc);
          default:
            individual.add(svc);
        }
      }
      if (!mounted) return;
      setState(() {
        _apiIndividual = individual.isEmpty ? null : individual;
        _apiCompany = company.isEmpty ? null : company;
        _apiPackages = packages;
        _servicesLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _servicesLoading = false);
    }
  }

  _Service _fromApiService(Map<String, dynamic> s) {
    final name = '${s['name'] ?? 'Услуга'}';
    final lower = name.toLowerCase();
    final type = '${s['type'] ?? ''}';
    return _Service(
      code: '${s['id'] ?? s['code'] ?? ''}',
      rawCode: '${s['code'] ?? ''}',
      target: '${s['target'] ?? 'individual'}',
      requiresSlug: s['requires_slug'] == true,
      name: name,
      price: asDouble(s['price']),
      days: asInt(s['duration_days'], 30),
      description: '${s['description'] ?? ''}',
      icon: type == 'boost'
          ? Icons.vertical_align_top_rounded
          : lower.contains('vip')
              ? Icons.workspace_premium_rounded
              : lower.contains('выдел')
                  ? Icons.auto_awesome_rounded
                  : Icons.star_outline_rounded,
    );
  }

  Future<void> _openPackageMatrix() async {
    final state = context.read<AppState>();
    setState(() => _matrixLoading = true);
    try {
      _packageMatrix ??= await state.api.fetchPackageMatrix();
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _PackageMatrixSheet(data: _packageMatrix!),
      );
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _matrixLoading = false);
    }
  }

  void _requireAuth() {
    showOkiToast(context, 'Войдите, чтобы купить услугу', error: true);
    final next = widget.promoteId != null ? '/promote/${widget.promoteId}' : '/pricing';
    Navigator.of(context).pushNamed('/signin', arguments: {'next': next});
  }

  /// Своя компания пользователя: из уже загруженного списка, иначе с API
  /// (`GET /companies/by-user`).
  Future<Company?> _resolveCompany(AppState state) async {
    final uid = state.user?.id;
    if (uid != null) {
      for (final co in state.companies) {
        if (co.userId == uid) return co;
      }
    }
    try {
      final rows = await state.api.fetchUserCompanies();
      for (final row in rows) {
        final co = Company.fromJson(row);
        if (co.id.isNotEmpty) return co;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _submitPurchase(
    AppState state,
    _Service service, {
    required String key,
    String? listingId,
    String? companyId,
    String? seoSlug,
  }) async {
    setState(() {
      _buyingKey = key;
      _successKey = null;
    });
    final result = await state.buyService(
      name: service.name,
      price: service.price,
      listingId: listingId,
      serviceId: service.code,
      companyId: companyId,
      seoSlug: seoSlug,
      isPackage: service.isPackage,
    );
    if (!mounted) return;
    setState(() {
      _buyingKey = null;
      if (result.ok) _successKey = key;
    });
    showOkiToast(context, result.message, error: !result.ok);
  }

  /// Услуга для объявления: `POST /services/buy` с выбранным объявлением.
  Future<void> _buyIndividual(AppState state, _Service service, {String? listingId}) async {
    if (!state.isLoggedIn) {
      _requireAuth();
      return;
    }
    await _submitPurchase(state, service, key: 'ind:${service.code}', listingId: listingId);
  }

  /// Услуга/пакет для компании: `POST /services/buy-company` с `company_id`,
  /// для SEO-услуг и пакетов с SEO — с вводом `seo_slug`.
  Future<void> _buyCompany(AppState state, _Service service) async {
    if (!state.isLoggedIn) {
      _requireAuth();
      return;
    }
    final company = await _resolveCompany(state);
    if (!mounted) return;
    if (company == null) {
      showOkiToast(context, 'Сначала создайте компанию в личном кабинете', error: true);
      Navigator.of(context).pushNamed('/dashboard/company');
      return;
    }
    String? seoSlug;
    if (service.needsSeoSlug) {
      seoSlug = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _SeoSlugSheet(service: service),
      );
      if (seoSlug == null || seoSlug.isEmpty || !mounted) return;
    }
    await _submitPurchase(state, service, key: 'co:${service.code}', companyId: company.id, seoSlug: seoSlug);
  }

  Future<void> _pickListingAndBuy(AppState state, _Service service) async {
    if (!state.isLoggedIn) {
      _requireAuth();
      return;
    }
    if (widget.promoteId != null) {
      await _buyIndividual(state, service, listingId: widget.promoteId);
      return;
    }
    final my = state.myListings;
    if (my.isEmpty) {
      showOkiToast(context, 'Сначала создайте объявление, чтобы продвигать его', error: true);
      return;
    }
    final picked = await showModalBottomSheet<Listing>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PickListingSheet(service: service, listings: my),
    );
    if (picked != null && mounted) {
      await _buyIndividual(state, service, listingId: picked.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final promote = widget.promoteId;
    final tab = promote != null ? 'individual' : _tab;

    return AppShell(
      activePath: '/pricing',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 18, OkiMetrics.pagePadding, 28),
        children: [
          if (promote != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  final nav = Navigator.of(context);
                  if (nav.canPop()) {
                    nav.pop();
                  } else {
                    nav.pushReplacementNamed('/dashboard');
                  }
                },
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Назад'),
              ),
            ),
          Text('Продвижение', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 6),
          Text(
            promote != null ? 'Продвижение объявления' : 'Платные услуги',
            style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.1, color: c.text),
          ),
          const SizedBox(height: 7),
          Text(
            promote != null ? 'Выберите услугу для продвижения' : 'Продвижение объявлений и услуги для компаний',
            style: TextStyle(fontSize: 13.5, color: c.muted),
          ),
          const SizedBox(height: 16),
          if (promote == null) _segmented(c),
          const SizedBox(height: 16),
          if (promote != null && state.myListings.isNotEmpty) _promoteBanner(c, state, promote),
          if (tab == 'individual') ..._buildIndividual(c, state, promote) else ..._buildCompany(c, state),
          const SizedBox(height: 22),
          OkiCard(
            padding: const EdgeInsets.all(14),
            radius: 16,
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Оплата списывается с баланса. ', style: TextStyle(fontSize: 13, color: c.muted)),
                InkWell(
                  onTap: () => Navigator.of(context).pushNamed('/wallet'),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
                    child: Text('Пополнить баланс', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmented(OkiColors c) {
    Widget item(String id, String label, IconData icon) {
      final active = _tab == id;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = id),
          borderRadius: BorderRadius.circular(11),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? c.card : Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              border: active ? Border.all(color: c.outline.withValues(alpha: 0.5)) : null,
              boxShadow: active ? [BoxShadow(color: Colors.black.withValues(alpha: c.isDark ? 0.25 : 0.05), blurRadius: 6, offset: const Offset(0, 1))] : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: active ? c.primary : c.muted),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: active ? c.text : c.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(15), border: Border.all(color: c.outline.withValues(alpha: 0.6))),
      child: Row(
        children: [
          item('individual', 'Для объявлений', Icons.local_fire_department_rounded),
          const SizedBox(width: 4),
          item('company', 'Для компаний', Icons.apartment_rounded),
        ],
      ),
    );
  }

  Widget _promoteBanner(OkiColors c, AppState state, String promoteId) {
    Listing? found;
    for (final l in state.listings) {
      if (l.id == promoteId) {
        found = l;
        break;
      }
    }
    if (found == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: OkiCard(
        padding: const EdgeInsets.all(12),
        radius: 16,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: SizedBox(
                width: 48,
                height: 48,
                child: OkiImage(url: found.images.isNotEmpty ? found.images.first : null, icon: Icons.image_outlined, iconSize: 20),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(found.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                  const SizedBox(height: 3),
                  Text(formatPrice(found.price, found.currency), style: TextStyle(fontSize: 12.5, color: c.primary, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildIndividual(OkiColors c, AppState state, String? promoteId) {
    if (_servicesLoading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
        ),
      ];
    }
    final services = _apiIndividual ?? const <_Service>[];
    if (services.isEmpty) return [_servicesUnavailable(c)];
    return [
      for (final svc in services) ...[
        _planCard(
          c: c,
          icon: svc.icon,
          iconFilled: false,
          name: svc.name,
          description: svc.description,
          price: formatPrice(svc.price),
          period: '/ ${_daysLabel(svc.days)}',
          features: const [],
          featured: false,
          busy: _buyingKey == 'ind:${svc.code}',
          done: _successKey == 'ind:${svc.code}',
          buttonLabel: 'Купить',
          doneLabel: 'Активировано',
          onTap: () => _pickListingAndBuy(state, svc),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  List<Widget> _buildCompany(OkiColors c, AppState state) {
    final companyServices = _apiCompany ?? const <_Service>[];
    final hasContent = _apiPackages.isNotEmpty || companyServices.isNotEmpty;
    return [
      if (_servicesLoading) ...[
        const SizedBox(height: 14),
        const Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      ] else if (!hasContent) ...[
        const SizedBox(height: 12),
        _servicesUnavailable(c),
      ] else ...[
        if (_apiPackages.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text('Пакеты услуг', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
              ),
              TextButton.icon(
                onPressed: _matrixLoading ? null : _openPackageMatrix,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                icon: _matrixLoading
                    ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
                    : const Icon(Icons.grid_view_rounded, size: 15),
                label: const Text('Сравнить'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        for (final pkg in _apiPackages) ...[
          _planCard(
            c: c,
            icon: Icons.workspace_premium_rounded,
            iconFilled: false,
            name: pkg.name,
            description: pkg.description,
            price: formatPrice(pkg.price),
            period: '/ ${_daysLabel(pkg.days)}',
            features: const [],
            featured: false,
            busy: _buyingKey == 'co:${pkg.code}',
            done: _successKey == 'co:${pkg.code}',
            buttonLabel: 'Оформить пакет',
            doneLabel: 'Активировано',
            onTap: () => _buyCompany(state, pkg),
          ),
          const SizedBox(height: 10),
        ],
        if (companyServices.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Отдельные услуги', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
          const SizedBox(height: 12),
        ],
        for (final svc in companyServices) ...[
        OkiCard(
          padding: const EdgeInsets.all(15),
          radius: 18,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
                child: Icon(svc.icon, size: 20, color: c.onContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(svc.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.text)),
                    const SizedBox(height: 3),
                    Text(svc.description, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(formatPrice(svc.price), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.primary)),
                        const SizedBox(width: 9),
                        Text(_daysLabel(svc.days), style: TextStyle(fontSize: 11.5, color: c.muted)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 38,
                      child: FilledButton.tonal(
                        onPressed: _buyingKey == 'co:${svc.code}' ? null : () => _buyCompany(state, svc),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        child: Text(
                          _buyingKey == 'co:${svc.code}'
                              ? 'Обработка…'
                              : _successKey == 'co:${svc.code}'
                                  ? 'Готово'
                                  : 'Купить',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      ],
    ];
  }

  /// Заглушка-сообщение, когда каталог услуг не удалось получить с сервера.
  Widget _servicesUnavailable(OkiColors c) {
    return OkiCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 30, color: c.muted),
          const SizedBox(height: 8),
          Text('Не удалось загрузить услуги', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
          const SizedBox(height: 4),
          Text(
            'Проверьте подключение к интернету и попробуйте ещё раз.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () {
              setState(() {
                _servicesLoaded = false;
              });
              _loadServices();
            },
            child: const Text('Повторить'),
          ),
        ],
      ),
    );
  }

  Widget _planCard({
    required OkiColors c,
    required IconData icon,
    required bool iconFilled,
    String? badge,
    required String name,
    required String description,
    required String price,
    required String period,
    required List<String> features,
    required bool featured,
    required bool busy,
    required bool done,
    required String buttonLabel,
    required String doneLabel,
    required VoidCallback onTap,
  }) {
    final fg = featured ? c.onContainer : c.text;
    final muted = featured ? c.onContainer.withValues(alpha: 0.72) : c.muted;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: featured ? c.primaryContainer : c.low,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: featured ? c.primary : c.outline.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconFilled ? c.primary : c.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 20, color: iconFilled ? c.onPrimary : c.onContainer),
              ),
              const Spacer(),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(999)),
                  child: Text(badge, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c.onPrimary)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(name, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: fg)),
          const SizedBox(height: 4),
          Text(description, style: TextStyle(fontSize: 12.5, height: 1.55, color: muted)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(price, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: featured ? c.primary : c.text)),
              const SizedBox(width: 5),
              Flexible(child: Text(period, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: muted))),
            ],
          ),
          if (features.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final f in features)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(Icons.check_rounded, size: 14, color: featured ? c.primary : c.primary),
                    ),
                    const SizedBox(width: 7),
                    Expanded(child: Text(f, style: TextStyle(fontSize: 12.5, height: 1.45, color: muted))),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: featured
                ? FilledButton(
                    onPressed: busy ? null : onTap,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 42), textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    child: Text(busy ? 'Обработка…' : (done ? doneLabel : buttonLabel)),
                  )
                : FilledButton.tonal(
                    onPressed: busy ? null : onTap,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 42), textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    child: Text(busy ? 'Обработка…' : (done ? doneLabel : buttonLabel)),
                  ),
          ),
        ],
      ),
    );
  }

}

class _PickListingSheet extends StatelessWidget {
  const _PickListingSheet({required this.service, required this.listings});

  final _Service service;
  final List<Listing> listings;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 0, 17, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  service.code == 'story' ? 'Оплатить сторис — ${formatPrice(service.price)}' : 'Выберите объявление',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c.text),
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.close_rounded, color: c.muted)),
            ],
          ),
          Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted),
              children: [
                const TextSpan(text: 'Услуга '),
                TextSpan(text: service.name, style: TextStyle(fontWeight: FontWeight.w700, color: c.primary)),
                const TextSpan(text: ' будет применена к выбранному объявлению. Стоимость: '),
                TextSpan(text: formatPrice(service.price), style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: listings.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final l = listings[i];
                return Material(
                  color: c.low,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.outline)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(l),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(11),
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: l.images.isNotEmpty
                                  ? OkiImage(url: l.images.first, icon: Icons.image_outlined, iconSize: 20)
                                  : Container(color: c.container, child: Icon(Icons.image_outlined, size: 20, color: c.muted)),
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                                const SizedBox(height: 3),
                                Text(formatPrice(l.price, l.currency), style: TextStyle(fontSize: 12.5, color: c.primary, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Нижняя шторка ввода SEO-slug для `co_seo` и пакетов с SEO-ссылкой.
class _SeoSlugSheet extends StatefulWidget {
  const _SeoSlugSheet({required this.service});

  final _Service service;

  @override
  State<_SeoSlugSheet> createState() => _SeoSlugSheetState();
}

class _SeoSlugSheetState extends State<_SeoSlugSheet> {
  final TextEditingController _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final v = _ctrl.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{1,}[a-z0-9]$').hasMatch(v)) {
      setState(() => _error = 'Минимум 3 символа: латиница, цифры и дефис');
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 10, 18, MediaQuery.viewInsetsOf(context).bottom + 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(13)),
                child: Icon(Icons.link_rounded, size: 21, color: c.onContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.service.isPackage ? 'SEO-ссылка для пакета «${widget.service.name}»' : 'SEO-ссылка для «${widget.service.name}»',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: c.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppConfig.siteHost.isEmpty
                          ? 'Придумайте адрес страницы'
                          : 'Придумайте адрес страницы на ${AppConfig.siteHost}',
                      style: TextStyle(fontSize: 12.5, color: c.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: c.muted),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _confirm(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: TextStyle(fontSize: 15, color: c.text),
            decoration: InputDecoration(
              hintText: 'moy-magazin',
              prefixText: AppConfig.siteHost.isEmpty ? null : '${AppConfig.siteHost}/',
              prefixStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.muted),
              errorText: _error,
              prefixIcon: const Icon(Icons.alternate_email_rounded, size: 19),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Только латинские буквы, цифры и дефис. Адрес закрепляется за магазином на срок услуги.',
            style: TextStyle(fontSize: 12, height: 1.45, color: c.muted),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: _confirm,
              child: Text('Оплатить · ${formatPrice(widget.service.price)}'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PackageMatrixSheet extends StatelessWidget {
  const _PackageMatrixSheet({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final packages = ((data['packages'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final features = ((data['features'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    const labelWidth = 190.0;
    const colWidth = 132.0;

    Widget textCell(String text, {double width = colWidth, bool bold = false, Color? color}) => SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: color ?? c.text,
                height: 1.35,
              ),
            ),
          ),
        );

    Widget valueCell(dynamic value, String type) {
      if (type == 'bool') {
        final on = value == true;
        return SizedBox(
          width: colWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Icon(
              on ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
              size: 18,
              color: on ? c.success : c.muted,
            ),
          ),
        );
      }
      return textCell(value?.toString() ?? '—');
    }

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('Сравнение тарифов', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: c.muted),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      textCell('Возможность', width: labelWidth, bold: true, color: c.muted),
                      for (final p in packages) textCell((p['name'] ?? '').toString(), bold: true),
                    ],
                  ),
                  Divider(height: 1, color: c.outline.withValues(alpha: 0.5)),
                  for (final f in features) ...[
                    Row(
                      children: [
                        textCell((f['label'] ?? f['key'] ?? '').toString(), width: labelWidth),
                        for (final p in packages)
                          valueCell(
                            p['features'] is Map ? (p['features'] as Map)[f['key']] : null,
                            (f['type'] ?? 'text').toString(),
                          ),
                      ],
                    ),
                    Divider(height: 1, color: c.outline.withValues(alpha: 0.25)),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
