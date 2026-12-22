import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/formatters.dart';
import '../core/image_upload.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/listing_card.dart';

/// Раздел личного кабинета.
class DashSection {
  const DashSection(this.key, this.label, this.icon, this.path, {this.count, this.group = 0});
  final String key;
  final String label;
  final IconData icon;
  final String path;
  final int? count;
  final int group;
}

/// Личный кабинет — перенос `DashboardPage.tsx` (мобильная вёрстка):
/// шапка с балансом, переключатель «Личный / Компания», селектор разделов
/// и содержимое выбранного раздела.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, this.initialTab = 'overview', this.initialFilter = 'all'});

  final String initialTab;
  final String initialFilter;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late String _tab = widget.initialTab;
  late String _filter = widget.initialFilter;
  String _mode = 'personal';
  String _profileSection = 'info';
  String _companySection = 'all';

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _birthdayCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  bool _profileInit = false;
  bool _saving = false;

  // Личные шопсы (сторис) и активные услуги — загружаются из API.
  bool _storiesLoaded = false;
  bool _storiesLoading = false;
  List<Map<String, dynamic>> _stories = [];
  Map<String, dynamic>? _storyQuota;
  bool _servicesLoaded = false;
  bool _servicesLoading = false;
  List<Map<String, dynamic>> _serviceOrders = [];
  bool _reviewsLoaded = false;
  bool _reviewsLoading = false;
  List<Map<String, dynamic>> _reviews = [];
  bool _maxLoaded = false;
  bool _maxLinked = false;
  bool _maxBusy = false;
  // Локальное значение после запроса/отмены удаления аккаунта.
  String? _deletionOverride;
  bool _deletionOverrideSet = false;
  bool _deletionBusy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    final user = state.user;
    if (!_profileInit && user != null) {
      _profileInit = true;
      _nameCtrl.text = user.name;
      _phoneCtrl.text = user.phone ?? '';
      _cityCtrl.text = user.city ?? '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<AppState>().ensureWallet();
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _birthdayCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  // ─────────────────────────── Действия ───────────────────────────

  Future<void> _boost(Listing l) async {
    try {
      await context.read<AppState>().boostListing(l.id);
      if (!mounted) return;
      showOkiToast(context, 'Объявление поднято');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _confirmDelete(Listing l) async {
    final c = context.oki;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Удалить объявление?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c.text)),
        content: Text('Это действие нельзя отменить.', style: TextStyle(fontSize: 13.5, color: c.muted)),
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
    if (ok != true || !mounted) return;
    try {
      await context.read<AppState>().deleteListing(l.id);
      if (!mounted) return;
      showOkiToast(context, 'Объявление удалено');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _saveProfile() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      showOkiToast(context, 'Введите имя (минимум 2 символа)', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<AppState>().updateProfile(
            name: name,
            phone: _phoneCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
          );
      if (!mounted) return;
      showOkiToast(context, 'Профиль обновлён');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _requestAccountDeletion() async {
    final c = context.oki;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Запросить удаление аккаунта?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c.text)),
        content: Text(
          'Аккаунт будет удалён через 30 дней. До этого срока можно отменить удаление. Объявления и данные будут скрыты.',
          style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: c.error),
            child: const Text('Запросить'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deletionBusy = true);
    try {
      final at = await context.read<AppState>().api.requestAccountDeletion();
      if (!mounted) return;
      setState(() {
        _deletionOverrideSet = true;
        _deletionOverride = at ?? DateTime.now().toIso8601String();
      });
      showOkiToast(context, 'Запрос на удаление принят');
    } on ApiException catch (e) {
      if (mounted) showOkiToast(context, e.message, error: true);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _deletionBusy = false);
    }
  }

  Future<void> _cancelAccountDeletion() async {
    setState(() => _deletionBusy = true);
    try {
      await context.read<AppState>().api.cancelAccountDeletion();
      if (!mounted) return;
      setState(() {
        _deletionOverrideSet = true;
        _deletionOverride = null;
      });
      showOkiToast(context, 'Удаление аккаунта отменено');
    } on ApiException catch (e) {
      if (mounted) showOkiToast(context, e.message, error: true);
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _deletionBusy = false);
    }
  }

  Future<void> _signOut() async {
    await context.read<AppState>().signOut();
    if (!mounted) return;
    showOkiToast(context, 'Вы вышли из аккаунта');
    Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => r.isFirst);
  }

  // ─────────────────── Личные шопсы (UserStoriesPanel) ───────────────────

  Future<void> _loadStories() async {
    if (_storiesLoading) return;
    final state = context.read<AppState>();
    setState(() {
      _storiesLoading = true;
      _storiesLoaded = true;
    });
    if (!canUploadToServer(state)) {
      if (!mounted) return;
      setState(() {
        _storiesLoading = false;
        _stories = [];
        _storyQuota = null;
      });
      return;
    }
    try {
      final list = await state.api.fetchUserStories();
      Map<String, dynamic>? quota;
      try {
        quota = await state.api.fetchStoryQuota();
      } catch (_) {}
      final uid = state.user?.id;
      if (!mounted) return;
      setState(() {
        _stories = list.where((s) => uid == null || '${s['user_id'] ?? ''}' == uid).toList();
        _storyQuota = quota;
        _storiesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _storiesLoading = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _openStoryComposer() async {
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Войдите, чтобы опубликовать шопс', error: true);
      return;
    }
    final created = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StoryComposerSheet(state: state),
    );
    if (created == null || !mounted) return;
    setState(() => _stories = [created, ..._stories]);
    showOkiToast(context, 'Шопс опубликован');
  }

  Future<void> _deleteStory(String id) async {
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Войдите, чтобы удалить шопс', error: true);
      return;
    }
    try {
      await state.api.deleteUserStory(id);
      if (!mounted) return;
      setState(() => _stories = _stories.where((s) => '${s['id'] ?? ''}' != id).toList());
      showOkiToast(context, 'Шопс удалён');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _extendStory(String id) async {
    final state = context.read<AppState>();
    if (!canUploadToServer(state)) {
      showOkiToast(context, 'Войдите, чтобы продлить шопс', error: true);
      return;
    }
    try {
      final r = await state.api.extendUserStory(id);
      if (!mounted) return;
      final updated = r['story'] is Map ? Map<String, dynamic>.from(r['story'] as Map) : null;
      if (updated != null) {
        setState(() => _stories = _stories.map((s) => '${s['id'] ?? ''}' == id ? updated : s).toList());
      }
      final days = r['extended_days'] ?? 14;
      final charged = num.tryParse('${r['charged'] ?? 0}') ?? 0;
      showOkiToast(context, charged > 0 ? 'Продлено на $days дн. Списано ${formatPrice(charged)}' : 'Продлено на $days дн.');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ───────────────────────── Активные услуги ─────────────────────────

  Future<void> _loadServices() async {
    if (_servicesLoading) return;
    final state = context.read<AppState>();
    setState(() {
      _servicesLoading = true;
      _servicesLoaded = true;
    });
    if (!canUploadToServer(state)) {
      if (!mounted) return;
      setState(() {
        _servicesLoading = false;
        _serviceOrders = [];
      });
      return;
    }
    try {
      final orders = await state.api.fetchMyServices();
      if (!mounted) return;
      setState(() {
        _serviceOrders = orders;
        _servicesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _servicesLoading = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ───────────────────────────── Отзывы ─────────────────────────────

  Future<void> _loadReviews() async {
    if (_reviewsLoading) return;
    final state = context.read<AppState>();
    setState(() {
      _reviewsLoading = true;
      _reviewsLoaded = true;
    });
    final uid = state.user?.id;
    if (!canUploadToServer(state) || uid == null) {
      if (!mounted) return;
      setState(() {
        _reviews = [];
        _reviewsLoading = false;
      });
      return;
    }
    try {
      final list = await state.api.fetchReviews('user', uid);
      if (!mounted) return;
      setState(() {
        _reviews = list;
        _reviewsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _reviewsLoading = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  // ─────────────────────────── Сборка ───────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    if (!state.isLoggedIn) return _guest(c);

    final mine = state.myListings;
    if (_profileInit) {
      // Профиль мог обновиться извне — подхватываем имя.
      final u = state.user!;
      if (_nameCtrl.text.isEmpty) _nameCtrl.text = u.name;
    }
    final favs = state.favoriteListings;
    final counts = <String, int>{
      'all': mine.length,
      'active': mine.where((l) => l.status == 'active' || l.status == 'boosted').length,
      'pending': mine.where((l) => l.status == 'pending').length,
      'completed': mine.where((l) => l.status == 'completed').length,
      'draft': mine.where((l) => l.status == 'draft').length,
    };

    final main = <DashSection>[
      DashSection('listings', 'Мои объявления', Icons.inventory_2_outlined, '/dashboard/listings', count: counts['all'], group: 0),
      DashSection('favorites', 'Избранное', Icons.favorite_border_rounded, '/dashboard/favorites', count: favs.length, group: 0),
      DashSection('stories', 'Шопсы', Icons.play_circle_outline_rounded, '/dashboard/stories', count: 0, group: 0),
      DashSection('services', 'Услуги', Icons.star_outline_rounded, '/dashboard/services', count: 0, group: 0),
      DashSection('reviews', 'Отзывы', Icons.rate_review_outlined, '/dashboard/reviews', count: 0, group: 0),
    ];
    final second = <DashSection>[
      DashSection('messages', 'Сообщения', Icons.chat_bubble_outline_rounded, '/messages', count: state.unreadMessagesCount, group: 1),
      DashSection('notifications', 'Уведомления', Icons.notifications_none_rounded, '/notifications', count: state.unreadNotificationsCount, group: 1),
    ];
    final hasCompany = state.companies.isNotEmpty;
    final account = <DashSection>[
      DashSection('profile', 'Профиль', Icons.person_outline_rounded, '/dashboard/profile', group: 2),
      DashSection('shop', 'Мой магазин', Icons.storefront_outlined, '/dashboard/shop', group: 2),
      DashSection('wallet', 'Кошелёк', Icons.account_balance_wallet_outlined, '/wallet', group: 2),
      DashSection('company', hasCompany ? 'Компания' : 'Создать компанию', hasCompany ? Icons.apartment_rounded : Icons.person_add_alt_rounded, '/dashboard/company', group: 2),
    ];
    final sections = <DashSection>[
      const DashSection('overview', 'Обзор', Icons.dashboard_outlined, '/dashboard', group: 0),
      ...main,
      ...second,
      ...account,
    ];
    final current = sections.where((s) => s.key == _tab).toList();
    final currentLabel = current.isEmpty ? 'Личный кабинет' : current.first.label;
    final balance = state.walletLoaded ? state.walletBalance : 0.0;

    return AppShell(
      activePath: '/dashboard',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Личный кабинет', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                    const SizedBox(height: 4),
                    Text(currentLabel, style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushNamed('/wallet'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: c.primaryContainer,
                  foregroundColor: c.onContainer,
                  side: BorderSide.none,
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
                label: Text(formatPrice(balance, 'RUB')),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Селектор режима «Личный / Компания»
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                _modeBtn(c, 'personal', 'Личный', Icons.person_outline_rounded),
                _modeBtn(c, 'company', 'Компания', Icons.apartment_rounded),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_mode == 'company') ..._companyWorkspace(c, state) else ..._personal(c, state, sections, currentLabel, counts, favs),
        ],
      ),
    );
  }

  Widget _modeBtn(OkiColors c, String id, String label, IconData icon) {
    final active = _mode == id;
    return Expanded(
      child: Material(
        color: active ? c.card : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        elevation: active && !c.isDark ? 1 : 0,
        shadowColor: Colors.black.withValues(alpha: 0.1),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: () => setState(() => _mode = id),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: active ? c.primary : c.muted),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? c.text : c.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────── Гость ───────────────────────────

  Widget _guest(OkiColors c) {
    return AppShell(
      activePath: '/dashboard',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 18),
          Text('Личный кабинет', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 4),
          Text('Профиль', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
          const SizedBox(height: 34),
          OkiEmptyState(
            icon: Icons.person_outline_rounded,
            title: 'Войдите в личный кабинет',
            message: 'Управляйте объявлениями, избранным, сообщениями и кошельком в одном месте.',
          ),
          const SizedBox(height: 4),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pushNamed('/signin', arguments: {'next': '/dashboard'}),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.login_rounded, size: 19),
            label: const Text('Войти'),
          ),
          const SizedBox(height: 9),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pushNamed('/signup', arguments: {'next': '/dashboard'}),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.person_add_alt_rounded, size: 19),
            label: const Text('Зарегистрироваться'),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────── Личный режим ───────────────────────────

  List<Widget> _personal(OkiColors c, AppState state, List<DashSection> sections, String currentLabel, Map<String, int> counts, List<Listing> favs) {
    final pending = counts['pending'] ?? 0;
    return [
      if (_tab != 'listings' && _tab != 'overview' && pending > 0) ...[
        OkiCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          radius: 14,
          color: c.warningBg,
          borderColor: c.warning.withValues(alpha: 0.3),
          onTap: () => setState(() {
            _tab = 'listings';
            _filter = 'pending';
          }),
          child: Row(
            children: [
              Icon(Icons.schedule_rounded, size: 17, color: c.warning),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '$pending ${plural(pending, 'объявление', 'объявления', 'объявлений')} на модерации',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.warning),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: c.warning),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      // Селектор разделов
      Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.outline.withValues(alpha: 0.7)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openSectionsSheet(c, sections),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(sections.firstWhere((s) => s.key == _tab, orElse: () => sections.first).icon, size: 18, color: c.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(currentLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                ),
                Icon(Icons.expand_more_rounded, size: 20, color: c.muted),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      if (_tab == 'stories' && !_storiesLoaded && !_storiesLoading)
        Builder(builder: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadStories();
          });
          return const SizedBox.shrink();
        }),
      if (_tab == 'services' && !_servicesLoaded && !_servicesLoading)
        Builder(builder: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadServices();
          });
          return const SizedBox.shrink();
        }),
      if (_tab == 'reviews' && !_reviewsLoaded && !_reviewsLoading)
        Builder(builder: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadReviews();
          });
          return const SizedBox.shrink();
        }),
      ..._tabContent(c, state, counts, favs),
    ];
  }

  void _openSectionsSheet(OkiColors c, List<DashSection> sections) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        Widget item(DashSection s) {
          final active = _tab == s.key;
          final m = context.read<AppState>();
          final favs = m.favoriteListings.length;
          int? count = s.count;
          if (s.key == 'listings') count = m.myListings.length;
          if (s.key == 'favorites') count = favs;
          if (s.key == 'messages') count = m.unreadMessagesCount;
          if (s.key == 'notifications') count = m.unreadNotificationsCount;
          return Material(
            color: active ? c.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                Navigator.of(ctx).pop();
                _goSection(s);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                child: Row(
                  children: [
                    Icon(s.icon, size: 19, color: active ? c.onContainer : c.muted),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        s.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? c.onContainer : c.text),
                      ),
                    ),
                    if (count != null && count > 0)
                      Container(
                        constraints: const BoxConstraints(minWidth: 24),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: active ? c.primary : c.container, borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          '$count',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, height: 1.1, color: active ? c.onPrimary : c.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }

        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.86),
          decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
                  child: Row(
                    children: [
                      Text('Разделы', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
                      const Spacer(),
                      OkiCircleIconButton(icon: Icons.close_rounded, filled: false, onTap: () => Navigator.of(ctx).pop()),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
                    children: [
                      for (var g = 0; g < 3; g++) ...[
                        if (g > 0) Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                          child: Divider(height: 1, color: c.outline.withValues(alpha: 0.55)),
                        ),
                        for (final s in sections.where((x) => x.group == g)) item(s),
                      ],
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                        child: Divider(height: 1, color: c.outline.withValues(alpha: 0.55)),
                      ),
                      Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _signOut();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            child: Row(
                              children: [
                                Icon(Icons.logout_rounded, size: 19, color: c.error),
                                const SizedBox(width: 11),
                                Text('Выйти', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.error)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _goSection(DashSection s) {
    switch (s.key) {
      case 'messages':
        Navigator.of(context).pushNamed('/messages');
        break;
      case 'notifications':
        Navigator.of(context).pushNamed('/notifications');
        break;
      case 'wallet':
        Navigator.of(context).pushNamed('/wallet');
        break;
      case 'company':
        Navigator.of(context).pushNamed('/dashboard/company');
        break;
      default:
        setState(() => _tab = s.key);
    }
  }

  List<Widget> _tabContent(OkiColors c, AppState state, Map<String, int> counts, List<Listing> favs) {
    switch (_tab) {
      case 'listings':
        return _listingsTab(c, state, counts);
      case 'favorites':
        return _favoritesTab(c, favs);
      case 'stories':
        return _storiesTab(c, state);
      case 'services':
        return _servicesTab(c, state);
      case 'reviews':
        return _reviewsTab(c);
      case 'profile':
        return _profileTab(c, state);
      case 'shop':
        return _shopTab(c, state);
      default:
        return _overviewTab(c, state, counts, favs);
    }
  }

  // ─────────────────────────── Обзор ───────────────────────────

  List<Widget> _overviewTab(OkiColors c, AppState state, Map<String, int> counts, List<Listing> favs) {
    final mine = state.myListings;
    final cards = <MapEntry<String, String>>[
      MapEntry('Объявления', '${counts['all']}'),
      MapEntry('Активные', '${counts['active']}'),
      MapEntry('На модерации', '${counts['pending']}'),
      MapEntry('Избранное', '${favs.length}'),
    ];
    return [
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          for (final e in cards) OkiCard(padding: const EdgeInsets.all(13), radius: 17, child: _stat(c, e.value, e.key, Icons.insights_rounded)),
        ],
      ),
      const SizedBox(height: 14),
      OkiCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            _quickRow(c, Icons.add_circle_outline_rounded, 'Подать объявление', 'Бесплатно за 2 минуты', () => Navigator.of(context).pushNamed('/create')),
            Divider(height: 18, color: c.outline.withValues(alpha: 0.4)),
            _quickRow(c, Icons.inventory_2_outlined, 'Мои объявления', '${counts['all']} шт.', () => setState(() => _tab = 'listings')),
            Divider(height: 18, color: c.outline.withValues(alpha: 0.4)),
            _quickRow(c, Icons.favorite_border_rounded, 'Избранное', '${favs.length} шт.', () => setState(() => _tab = 'favorites')),
            Divider(height: 18, color: c.outline.withValues(alpha: 0.4)),
            _quickRow(c, Icons.account_balance_wallet_outlined, 'Кошелёк', formatPrice(state.walletLoaded ? state.walletBalance : 0.0), () => Navigator.of(context).pushNamed('/wallet')),
            Divider(height: 18, color: c.outline.withValues(alpha: 0.4)),
            _quickRow(c, Icons.star_outline_rounded, 'Тарифы и продвижение', 'VIP, срочно, поднятие', () => Navigator.of(context).pushNamed('/pricing')),
          ],
        ),
      ),
      if (mine.isNotEmpty) ...[
        const SizedBox(height: 18),
        OkiSectionHeading(title: 'Последние объявления', actionLabel: 'Все', onAction: () => setState(() => _tab = 'listings')),
        const SizedBox(height: 10),
        for (var i = 0; i < mine.length && i < 3; i++) ...[
          if (i > 0) const SizedBox(height: 9),
          _listingRow(c, state, mine[i]),
        ],
      ],
    ];
  }

  Widget _stat(OkiColors c, String value, String label, IconData icon) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
          alignment: Alignment.center,
          child: Icon(icon, size: 18, color: c.onContainer),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(value, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.1, color: c.text)),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.muted)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _quickRow(OkiColors c, IconData icon, String title, String subtitle, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.primary),
          const SizedBox(width: 11),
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
    );
  }

  // ─────────────────────────── Мои объявления ───────────────────────────

  List<Widget> _listingsTab(OkiColors c, AppState state, Map<String, int> counts) {
    const filters = [
      ['all', 'Все'],
      ['active', 'Активные'],
      ['pending', 'На модерации'],
      ['completed', 'Завершённые'],
      ['draft', 'Черновики'],
    ];
    final mine = state.myListings;
    final filtered = mine.where((l) {
      switch (_filter) {
        case 'active':
          return l.status == 'active' || l.status == 'boosted';
        case 'pending':
          return l.status == 'pending';
        case 'completed':
          return l.status == 'completed';
        case 'draft':
          return l.status == 'draft';
        default:
          return true;
      }
    }).toList();

    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (final f in filters) ...[
              OkiChip(
                label: '${f[1]} ${counts[f[0]] ?? 0}',
                selected: _filter == f[0],
                onTap: () => setState(() => _filter = f[0]),
              ),
              const SizedBox(width: 6),
            ],
            const SizedBox(width: 2),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pushNamed('/create'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 13),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Подать'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (filtered.isEmpty)
        OkiEmptyState(
          icon: Icons.inventory_2_outlined,
          title: _filter == 'all' ? 'Нет объявлений' : 'В этом разделе пусто',
          message: _filter == 'all' ? 'Создайте первое объявление' : 'Попробуйте другой фильтр',
          actionLabel: _filter == 'all' ? 'Подать объявление' : null,
          onAction: _filter == 'all' ? () => Navigator.of(context).pushNamed('/create') : null,
        )
      else
        for (var i = 0; i < filtered.length; i++) ...[
          if (i > 0) const SizedBox(height: 9),
          _listingRow(c, state, filtered[i]),
        ],
    ];
  }

  Widget _listingRow(OkiColors c, AppState state, Listing l) {
    final active = l.status == 'active' || l.status == 'boosted';
    final statusColor = l.status == 'pending'
        ? (c.warning, c.warningBg)
        : l.status == 'rejected' || l.status == 'blocked'
            ? (c.error, c.errorBg)
            : (c.success, c.successBg);
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: l.isHighlighted ? c.warningBg.withValues(alpha: c.isDark ? 0.35 : 0.55) : c.card,
        borderRadius: BorderRadius.circular(OkiMetrics.cardRadius),
        border: Border.all(color: l.isHighlighted ? c.warning.withValues(alpha: 0.35) : c.outline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).pushNamed('/product/${l.slug}'),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(13)),
                  clipBehavior: Clip.antiAlias,
                  child: l.images.isNotEmpty
                      ? OkiImage(url: l.images.first, icon: Icons.inventory_2_outlined, iconSize: 20)
                      : Icon(Icons.inventory_2_outlined, size: 20, color: c.muted),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pushNamed('/product/${l.slug}'),
                      child: Text(l.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.28, color: c.text)),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OkiPill(label: getStatusLabel(l.status), background: statusColor.$2, foreground: statusColor.$1, fontSize: 10),
                        if (l.isFeatured) OkiPill(label: 'VIP', background: c.primaryContainer, foreground: c.onContainer, fontSize: 10),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.visibility_outlined, size: 12, color: c.muted),
                            const SizedBox(width: 3),
                            Text('${l.viewsCount}', style: TextStyle(fontSize: 11.5, color: c.muted)),
                          ],
                        ),
                        Text(formatDate(l.createdAt), style: TextStyle(fontSize: 11.5, color: c.muted)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(formatPrice(l.price, l.currency), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Divider(height: 1, color: c.outline.withValues(alpha: 0.4)),
          const SizedBox(height: 8),
          Row(
            children: [
              _action(c, Icons.edit_outlined, 'Изменить', () => Navigator.of(context).pushNamed('/create')),
              _action(c, Icons.arrow_upward_rounded, active ? 'Поднять' : 'Поднять', () {
                if (l.status == 'pending') {
                  showOkiToast(context, 'Объявление ещё на модерации', error: true);
                  return;
                }
                _boost(l);
              }),
              _action(c, Icons.star_outline_rounded, 'Продвинуть', () => Navigator.of(context).pushNamed('/pricing')),
              _action(c, Icons.delete_outline_rounded, 'Удалить', () => _confirmDelete(l), danger: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _action(OkiColors c, IconData icon, String label, VoidCallback onTap, {bool danger = false}) {
    final color = danger ? c.error : c.muted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(height: 3),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────── Избранное ───────────────────────────

  List<Widget> _favoritesTab(OkiColors c, List<Listing> favs) {
    if (favs.isEmpty) {
      return [
        OkiEmptyState(
          icon: Icons.favorite_border_rounded,
          title: 'Избранное пусто',
          message: 'Добавляйте объявления в избранное',
          actionLabel: 'Найти объявления',
          onAction: () => Navigator.of(context).pushNamed('/catalog'),
        ),
      ];
    }
    return [
      LayoutBuilder(
        builder: (context, constraints) {
          final w = (constraints.maxWidth - OkiMetrics.gridGap) / 2;
          return Wrap(
            spacing: OkiMetrics.gridGap,
            runSpacing: OkiMetrics.gridGap,
            children: [for (final l in favs) SizedBox(width: w, child: ListingCard(listing: l))],
          );
        },
      ),
    ];
  }

  // ─────────────────────────── Шопсы ───────────────────────────

  List<Widget> _storiesTab(OkiColors c, AppState state) {
    final quota = _storyQuota;
    final total = quota == null ? 0 : (num.tryParse('${quota['free_remaining'] ?? 0}') ?? 0).toInt();
    final limit = quota == null ? 0 : (num.tryParse('${quota['free_limit'] ?? 0}') ?? 0).toInt();
    final priceValue = quota == null ? 99 : (num.tryParse('${quota['price'] ?? 99}') ?? 99).toInt();
    return [
      Row(
        children: [
          Expanded(
            child: Text('Личные шопсы', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
          ),
          OutlinedButton.icon(
            onPressed: _openStoryComposer,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor: c.primaryContainer,
              foregroundColor: c.onContainer,
              side: BorderSide.none,
              textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Новый шопс'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              quota == null
                  ? 'Шопс живёт 14 дней — продлить можно за 3 дня до конца.'
                  : (total > 0
                      ? 'Бесплатно: осталось $total из $limit в месяц.'
                      : 'Бесплатные шопсы закончились — $priceValue ₽ за публикацию.'),
              style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: () => Navigator.of(context).pushNamed('/shops'),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Смотреть ленту', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                  Icon(Icons.chevron_right_rounded, size: 15, color: c.primary),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_storiesLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
        )
      else if (_stories.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Column(
              children: [
                Icon(Icons.video_library_outlined, size: 34, color: c.muted),
                const SizedBox(height: 8),
                Text('У вас пока нет личных шопсов', style: TextStyle(fontSize: 13.5, color: c.muted)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _openStoryComposer,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Создать шопс'),
                ),
              ],
            ),
          ),
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 9.0;
            final w = (constraints.maxWidth - gap * 2) / 3;
            return Wrap(
              spacing: gap,
              runSpacing: 12,
              children: [
                for (final s in _stories) SizedBox(width: w, child: _storyCard(c, s)),
              ],
            );
          },
        ),
    ];
  }

  Widget _storyCard(OkiColors c, Map<String, dynamic> s) {
    final id = '${s['id'] ?? ''}';
    final cover = _storyStr(s['cover_image']);
    final media = _storyStr(s['media_url']);
    final views = num.tryParse('${s['views'] ?? 0}') ?? 0;
    final days = _storyDaysLeft(s['expires_at']);
    final soon = days != null && days <= 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                OkiImage(url: cover.isNotEmpty ? cover : media, icon: Icons.play_circle_outline_rounded, iconSize: 24),
                if (cover.isEmpty && media.isNotEmpty)
                  Center(
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: const Icon(Icons.play_arrow_rounded, size: 17, color: Colors.white),
                    ),
                  ),
                Positioned(
                  right: 5,
                  top: 5,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.5),
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: id.isEmpty ? null : () => _deleteStory(id),
                      child: const SizedBox(
                        width: 25,
                        height: 25,
                        child: Icon(Icons.delete_outline_rounded, size: 14, color: Colors.white, semanticLabel: 'Удалить шопс'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Icon(Icons.visibility_outlined, size: 12, color: c.muted),
            const SizedBox(width: 3),
            Text(formatNumber(views), style: TextStyle(fontSize: 11, color: c.muted)),
            const Spacer(),
            if (days != null) ...[
              Icon(Icons.schedule_rounded, size: 11, color: soon ? c.error : c.muted),
              const SizedBox(width: 2),
              Text(
                '${days < 0 ? 0 : days} дн',
                style: TextStyle(fontSize: 11, fontWeight: soon ? FontWeight.w700 : FontWeight.w400, color: soon ? c.error : c.muted),
              ),
            ],
          ],
        ),
        if (days != null && days <= 3) ...[
          const SizedBox(height: 6),
          InkWell(
            onTap: id.isEmpty ? null : () => _extendStory(id),
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(9)),
              child: Text(
                'Продлить ${formatPrice(100)}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.onContainer),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ─────────────────────────── Услуги ───────────────────────────

  List<Widget> _servicesTab(OkiColors c, AppState state) {
    final active = _serviceOrders.where((o) => '${o['status'] ?? 'active'}' == 'active').toList();
    return [
      Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: 'Активные услуги: ',
                style: TextStyle(fontSize: 13, color: c.muted),
                children: [TextSpan(text: '${active.length}', style: TextStyle(fontWeight: FontWeight.w700, color: c.text))],
              ),
            ),
          ),
          InkWell(
            onTap: () => Navigator.of(context).pushNamed('/pricing'),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Купить услуги', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                Icon(Icons.chevron_right_rounded, size: 16, color: c.primary),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 11),
      if (_servicesLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
        )
      else if (active.isEmpty)
        OkiCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
          child: Column(
            children: [
              Icon(Icons.star_outline_rounded, size: 30, color: c.muted),
              const SizedBox(height: 8),
              Text('У вас нет активных услуг', style: TextStyle(fontSize: 13.5, color: c.muted)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pushNamed('/pricing'),
                child: const Text('Посмотреть услуги'),
              ),
            ],
          ),
        )
      else
        for (final o in active) ...[
          Builder(builder: (context) {
            final expires = DateTime.tryParse(_storyStr(o['expires_at']));
            final days = expires == null ? 0 : (expires.difference(DateTime.now()).inMilliseconds / 86400000).ceil();
            final left = days < 0 ? 0 : days;
            final soon = left <= 3;
            final isBoost = '${o['type'] ?? ''}' == 'boost';
            final name = _storyStr(o['name']);
            final title = name.isNotEmpty ? name : (isBoost ? 'Поднятие объявления' : 'VIP-размещение');
            final listingTitle = _storyStr(o['listing_title']);
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: OkiCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: soon ? c.warningBg : c.primaryContainer, borderRadius: BorderRadius.circular(13)),
                      alignment: Alignment.center,
                      child: Icon(isBoost ? Icons.arrow_upward_rounded : Icons.star_rounded, size: 19, color: soon ? c.warning : c.onContainer),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                          const SizedBox(height: 3),
                          Text(
                            listingTitle.isNotEmpty ? 'Объявление: $listingTitle' : 'На все объявления',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '$left ${plural(left, 'день', 'дня', 'дней')}',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: soon ? c.error : c.muted),
                        ),
                        const SizedBox(height: 2),
                        Text('до ${formatExpiryDate(o['expires_at'])}', style: TextStyle(fontSize: 10.5, color: c.muted)),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
    ];
  }

  // ─────────────────────────── Отзывы ───────────────────────────

  List<Widget> _reviewsTab(OkiColors c) {
    final reviews = _reviews;
    if (_reviewsLoading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
        ),
      ];
    }
    if (reviews.isEmpty) {
      return [
        OkiCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
          child: Column(
            children: [
              Icon(Icons.rate_review_outlined, size: 30, color: c.muted),
              const SizedBox(height: 8),
              Text('У вас пока нет отзывов', style: TextStyle(fontSize: 13.5, color: c.muted)),
              const SizedBox(height: 4),
              Text(
                'Отзывы появляются, когда покупатели оценивают ваши объявления или сделку.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, height: 1.45, color: c.muted),
              ),
            ],
          ),
        ),
      ];
    }
    final ratings = reviews.map((r) => asDouble(r['rating'])).toList();
    final avg = ratings.fold<double>(0, (s, r) => s + r) / ratings.length;
    return [
      OkiCard(
        padding: const EdgeInsets.all(15),
        child: Row(
          children: [
            Text(avg.toStringAsFixed(1).replaceAll('.', ','), style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1, color: c.text)),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < 5; i++)
                      Icon(i < avg.round() ? Icons.star_rounded : Icons.star_outline_rounded, size: 17, color: i < avg.round() ? const Color(0xFFE0A100) : c.outline),
                  ],
                ),
                const SizedBox(height: 4),
                Text('${reviews.length} ${plural(reviews.length, 'отзыв', 'отзыва', 'отзывов')}', style: TextStyle(fontSize: 12, color: c.muted)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      for (final r in reviews)
        Builder(builder: (context) {
          final rating = asDouble(r['rating']);
          final title = _storyStr(r['title']);
          final comment = _storyStr(r['comment']);
          final author = _storyStr(r['reviewer_name']);
          final created = _storyStr(r['created_at']);
          final response = _storyStr(r['response']);
          return Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: OkiCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          author.isEmpty ? 'Покупатель' : author,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text),
                        ),
                      ),
                      for (var i = 0; i < 5; i++)
                        Icon(i < rating.round() ? Icons.star_rounded : Icons.star_outline_rounded, size: 13, color: i < rating.round() ? const Color(0xFFE0A100) : c.outline),
                      const SizedBox(width: 7),
                      Text(formatDateTime(created), style: TextStyle(fontSize: 11, color: c.muted)),
                    ],
                  ),
                  if (title.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text)),
                  ],
                  if (comment.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(comment, style: TextStyle(fontSize: 13, height: 1.55, color: c.muted)),
                  ],
                  if (response.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(11)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Ответ продавца', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.primary)),
                          const SizedBox(height: 3),
                          Text(response, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
    ];
  }

  // ─────────────────────────── Профиль ───────────────────────────

  List<Widget> _profileTab(OkiColors c, AppState state) {
    final user = state.user!;
    return [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            _profileSeg(c, 'info', 'Личные данные'),
            _profileSeg(c, 'notifications', 'Уведомления'),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_profileSection == 'info') ...[
        OkiCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Text(initialsOf(user.name), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c.onContainer)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user.name, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: c.text)),
                        const SizedBox(height: 2),
                        Text(user.email, style: TextStyle(fontSize: 12.5, color: c.muted)),
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: user.isVerified ? c.successBg : c.warningBg, borderRadius: BorderRadius.circular(8)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(user.isVerified ? Icons.verified_rounded : Icons.error_outline_rounded, size: 12, color: user.isVerified ? c.success : c.warning),
                              const SizedBox(width: 4),
                              Text(
                                user.isVerified ? 'Email подтверждён' : 'Email не подтверждён',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: user.isVerified ? c.success : c.warning),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Личные данные', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
              const SizedBox(height: 12),
              OkiLabeledField(
                label: 'Имя *',
                child: TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(hintText: 'Ваше имя', prefixIcon: Icon(Icons.person_outline_rounded, size: 19)),
                ),
              ),
              const SizedBox(height: 12),
              OkiLabeledField(
                label: 'Дата рождения',
                optional: true,
                child: TextField(
                  controller: _birthdayCtrl,
                  keyboardType: TextInputType.datetime,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))],
                  decoration: const InputDecoration(hintText: 'ДД.ММ.ГГГГ', prefixIcon: Icon(Icons.cake_outlined, size: 19)),
                ),
              ),
              const SizedBox(height: 12),
              OkiLabeledField(
                label: 'Email *',
                child: TextField(
                  enabled: false,
                  controller: TextEditingController(text: user.email),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.mail_outline_rounded, size: 19),
                    fillColor: c.container,
                    filled: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OkiLabeledField(
                label: 'Телефон',
                optional: true,
                child: TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(hintText: '+7 900 000-00-00', prefixIcon: Icon(Icons.phone_outlined, size: 19)),
                ),
              ),
              const SizedBox(height: 12),
              OkiLabeledField(
                label: 'Город',
                optional: true,
                child: TextField(
                  controller: _cityCtrl,
                  decoration: const InputDecoration(hintText: 'Москва', prefixIcon: Icon(Icons.location_on_outlined, size: 19)),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _saveProfile,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                child: Text(_saving ? 'Сохраняем…' : 'Сохранить изменения'),
              ),
              const SizedBox(height: 20),
              Builder(builder: (context) {
                final deletionAt = _deletionOverrideSet ? _deletionOverride : state.user?.deletionRequestedAt;
                final pending = deletionAt != null && deletionAt.isNotEmpty;
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.errorBg.withValues(alpha: c.isDark ? 0.35 : 0.6),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.error.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 19, color: c.error),
                          const SizedBox(width: 7),
                          Text('Удаление аккаунта', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.error)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        pending
                            ? 'Аккаунт будет удалён через 30 дней после запроса (${formatDate(deletionAt)}). До этого срока удаление можно отменить.'
                            : 'Аккаунт и его данные будут удалены через 30 дней после запроса. До истечения срока удаление можно отменить.',
                        style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: _deletionBusy
                            ? null
                            : pending
                                ? _cancelAccountDeletion
                                : _requestAccountDeletion,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          foregroundColor: pending ? c.text : c.error,
                          side: BorderSide(color: pending ? c.outline : c.error.withValues(alpha: 0.5)),
                        ),
                        child: Text(
                          _deletionBusy
                              ? 'Отправляем…'
                              : pending
                                  ? 'Отменить удаление'
                                  : 'Запросить удаление',
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ] else ...[
        Builder(builder: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.read<AppState>().ensureNotificationSettings();
          });
          return const SizedBox.shrink();
        }),
        OkiCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Общие уведомления', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
              const SizedBox(height: 4),
              Text('Выберите, куда присылать уведомления OkiOk.', style: TextStyle(fontSize: 12.5, height: 1.45, color: c.muted)),
              const SizedBox(height: 8),
              _notifSwitch(c, state, 'email', 'Email-уведомления', 'На адрес ${state.user?.email ?? ''}'),
              _notifSwitch(c, state, 'site', 'Уведомления на сайте', 'Показывать в разделе «Уведомления»'),
            ],
          ),
        ),
      ],
      if (_profileSection == 'info') ...[
        const SizedBox(height: 12),
        _maxCard(c, state),
      ],
    ];
  }

  // ─────────────────────────── MAX ───────────────────────────

  Future<void> _loadMaxStatus() async {
    if (_maxLoaded) return;
    _maxLoaded = true;
    try {
      final r = await context.read<AppState>().api.maxLinkStatus();
      if (!mounted) return;
      setState(() => _maxLinked = r['linked'] == true);
    } catch (_) {}
  }

  Future<void> _linkMax() async {
    if (_maxBusy) return;
    setState(() => _maxBusy = true);
    final state = context.read<AppState>();
    try {
      final s = await state.api.maxAuthLinkInit();
      final id = '${s['id'] ?? ''}';
      final token = '${s['token'] ?? ''}';
      final link = '${s['link'] ?? ''}';
      final uri = Uri.tryParse(link);
      if (id.isEmpty || token.isEmpty || uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw ApiException('Не удалось открыть MAX');
      }
      if (!mounted) return;
      showOkiToast(context, 'Подтвердите привязку в MAX');
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      while (mounted && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        try {
          final st = await state.api.maxAuthStatus(id);
          final status = '${st['status'] ?? ''}';
          if (status == 'confirmed') {
            await state.api.maxAuthComplete(id, token);
            if (!mounted) return;
            setState(() {
              _maxLinked = true;
              _maxBusy = false;
            });
            showOkiToast(context, 'MAX привязан к аккаунту');
            return;
          }
          if (status == 'expired') break;
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _maxBusy = false);
      showOkiToast(context, 'Привязка не подтверждена', error: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _maxBusy = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Future<void> _unlinkMax() async {
    if (_maxBusy) return;
    setState(() => _maxBusy = true);
    try {
      await context.read<AppState>().api.maxAuthUnlink();
      if (!mounted) return;
      setState(() {
        _maxLinked = false;
        _maxBusy = false;
      });
      showOkiToast(context, 'MAX отвязан');
    } catch (e) {
      if (!mounted) return;
      setState(() => _maxBusy = false);
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  Widget _maxCard(OkiColors c, AppState state) {
    if (!_maxLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMaxStatus();
      });
    }
    return OkiCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center,
                child: Icon(Icons.chat_bubble_outline_rounded, size: 19, color: c.onContainer),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('MAX', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.text)),
                    const SizedBox(height: 2),
                    Text(
                      _maxLinked ? 'Аккаунт MAX привязан' : 'Вход и уведомления через MAX',
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ],
                ),
              ),
              if (_maxLinked) Icon(Icons.verified_rounded, size: 19, color: c.success),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: _maxLinked
                ? OutlinedButton(onPressed: _maxBusy ? null : _unlinkMax, child: const Text('Отвязать MAX'))
                : FilledButton.tonal(
                    onPressed: _maxBusy ? null : _linkMax,
                    child: Text(_maxBusy ? 'Ожидаем подтверждение…' : 'Привязать MAX'),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _profileSeg(OkiColors c, String id, String label) {
    final active = _profileSection == id;
    return Expanded(
      child: Material(
        color: active ? c.card : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        elevation: active && !c.isDark ? 1 : 0,
        shadowColor: Colors.black.withValues(alpha: 0.1),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: () => setState(() => _profileSection = id),
          child: Container(
            height: 38,
            alignment: Alignment.center,
            child: Text(label, style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? c.text : c.muted)),
          ),
        ),
      ),
    );
  }

  Widget _notifSwitch(OkiColors c, AppState state, String key, String title, String subtitle) {
    final value = state.notificationSettings[key] ?? false;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: c.muted)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: (v) {
              state.saveNotificationSetting(key, v);
              showOkiToast(context, v ? 'Уведомления включены' : 'Уведомления отключены');
            },
          ),
        ],
      ),
    );
  }

  // ─────────────────────────── Мой магазин ───────────────────────────

  List<Widget> _shopTab(OkiColors c, AppState state) {
    Company? company;
    final uid = state.user?.id;
    if (uid != null) {
      for (final co in state.companies) {
        if (co.userId == uid) {
          company = co;
          break;
        }
      }
    }
    company ??= state.companies.isEmpty ? null : state.companies.first;
    if (company == null) {
      return [
        OkiEmptyState(
          icon: Icons.storefront_outlined,
          title: 'Магазин не создан',
          message: 'Откройте магазин, чтобы продавать от имени компании и получить бейдж «Проверен».',
          actionLabel: 'Создать магазин',
          onAction: () => Navigator.of(context).pushNamed('/dashboard/company'),
        ),
      ];
    }
    final count = state.listingsOfCompany(company.id).length;
    return [
      OkiCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 120,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  OkiImage(url: company.coverImage, icon: Icons.storefront_outlined, iconSize: 34),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black.withValues(alpha: 0.05), Colors.black.withValues(alpha: 0.45)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14)),
                          alignment: Alignment.center,
                          child: Text(initialsOf(company.name), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.primary)),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(company.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                        if (company.isVerified)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: c.surface.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(999)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.verified_rounded, size: 13, color: c.primary),
                                const SizedBox(width: 4),
                                Text('Проверен', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.text)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(company.description, style: TextStyle(fontSize: 13, height: 1.5, color: c.muted)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _miniStat(c, '$count', 'объявлений'),
                      _miniStat(c, company.rating.toStringAsFixed(1).replaceAll('.', ','), 'рейтинг'),
                      _miniStat(c, '${company.subscriberCount}', 'подписчиков'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pushNamed('/company/${company!.slug}'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    child: const Text('Открыть страницу магазина'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    child: const Text('Редактировать магазин'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _miniStat(OkiColors c, String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 11, color: c.muted)),
        ],
      ),
    );
  }

  // ─────────────────────────── Режим «Компания» ───────────────────────────

  List<Widget> _companyWorkspace(OkiColors c, AppState state) {
    final companies = state.companies;
    final company = companies.isEmpty ? null : companies.first;
    if (company == null) {
      return [
        OkiEmptyState(
          icon: Icons.apartment_rounded,
          title: 'Компания не создана',
          message: 'Зарегистрируйте компанию, чтобы публиковать объявления от её имени и получить доступ к рабочему пространству.',
          actionLabel: 'Создать компанию',
          onAction: () => Navigator.of(context).pushNamed('/dashboard/company'),
        ),
      ];
    }
    final listings = state.listingsOfCompany(company.id);
    return [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: c.container, borderRadius: BorderRadius.circular(13)),
        child: Row(
          children: [
            for (final e in const [['all', 'Обзор'], ['listings', 'Объявления'], ['promo', 'Реклама']])
              Expanded(
                child: Material(
                  color: _companySection == e[0] ? c.card : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _companySection = e[0]),
                    child: Container(
                      height: 34,
                      alignment: Alignment.center,
                      child: Text(e[1], style: TextStyle(fontSize: 12.5, fontWeight: _companySection == e[0] ? FontWeight.w700 : FontWeight.w500, color: _companySection == e[0] ? c.text : c.muted)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_companySection == 'all') ...[
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(14)),
                    alignment: Alignment.center,
                    child: Text(initialsOf(company.name), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.onContainer)),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text(company.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text))),
                            if (company.isVerified) ...[
                              const SizedBox(width: 4),
                              Icon(Icons.verified_rounded, size: 16, color: c.primary),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text('${company.category} · компания активна', style: TextStyle(fontSize: 12, color: c.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  _miniStat(c, '${listings.length}', 'объявлений'),
                  _miniStat(c, company.rating.toStringAsFixed(1).replaceAll('.', ','), 'рейтинг'),
                  _miniStat(c, '${company.subscriberCount}', 'подписчиков'),
                ],
              ),
              const SizedBox(height: 13),
              FilledButton(
                onPressed: () => Navigator.of(context).pushNamed('/company/${company.slug}'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                child: const Text('Открыть страницу компании'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushNamed('/dashboard/workspace'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                icon: const Icon(Icons.space_dashboard_outlined, size: 17),
                label: const Text('Кабинет компании'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 11),
        OkiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Данные компании', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 10),
              _infoRow(c, Icons.phone_outlined, 'Телефон', company.phone),
              _infoRow(c, Icons.mail_outline_rounded, 'Email', company.email),
              _infoRow(c, Icons.language_rounded, 'Сайт', company.website),
              _infoRow(c, Icons.location_on_outlined, 'Адрес', company.address),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushNamed('/dashboard/company'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('Редактировать компанию'),
              ),
            ],
          ),
        ),
      ] else if (_companySection == 'listings') ...[
        if (listings.isEmpty)
          const OkiEmptyState(icon: Icons.inventory_2_outlined, title: 'Объявлений компании пока нет', message: 'Опубликуйте первое объявление от имени компании.')
        else
          for (var i = 0; i < listings.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            _listingRow(c, state, listings[i]),
          ],
      ] else ...[
        OkiCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Icon(Icons.campaign_outlined, size: 20, color: c.onContainer),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Реклама магазина на главной', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.text)),
                        const SizedBox(height: 2),
                        Text('Магазин выйдет в начало блока «Шопы» с бейджем «Продвигаемый магазин»', style: TextStyle(fontSize: 12, height: 1.4, color: c.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  _miniStat(c, '2 990 ₽', 'стоимость'),
                  _miniStat(c, '7 дней', 'срок'),
                  _miniStat(c, formatPrice(state.walletLoaded ? state.walletBalance : 0.0), 'баланс'),
                ],
              ),
              const SizedBox(height: 13),
              FilledButton.icon(
                onPressed: () {
                  // Реклама оформляется на сервере через платную услугу; локальная
                  // «покупка» без запроса только вводила пользователя в заблуждение.
                  Navigator.of(context).pushNamed('/pricing');
                  showOkiToast(context, 'Выберите услугу «Реклама магазина на главной»');
                },
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                icon: const Icon(Icons.campaign_outlined, size: 18),
                label: const Text('Купить рекламу'),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  Widget _infoRow(OkiColors c, IconData icon, String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: c.muted),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: Text(label, style: TextStyle(fontSize: 12.5, color: c.muted))),
          Expanded(child: Text(value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.text))),
        ],
      ),
    );
  }
}

/// Удаление из избранного в один тап с карточки кабинета (используется в тестах).
Future<void> removeFavoriteFromDashboard(BuildContext context, String id) async {
  await context.read<AppState>().toggleFavorite(id);
}

String _storyStr(Object? v) => v == null ? '' : v.toString();

/// Сколько дней осталось до исчезновения шопса (`daysLeft` из `UserStoriesPanel.tsx`).
int? _storyDaysLeft(Object? expiresAt) {
  final raw = _storyStr(expiresAt);
  if (raw.isEmpty) return null;
  final dt = DateTime.tryParse(raw);
  if (dt == null) return null;
  return (dt.difference(DateTime.now()).inMilliseconds / 86400000).ceil();
}

/// Форма публикации личного шопса (`UserStoriesPanel.tsx`):
/// товар (название, цена, категория) + видео с устройства → `POST /upload` →
/// создание объявления `is_shop_product` → `POST /stories/users`.
class _StoryComposerSheet extends StatefulWidget {
  const _StoryComposerSheet({required this.state});

  final AppState state;

  @override
  State<_StoryComposerSheet> createState() => _StoryComposerSheetState();
}

class _StoryComposerSheetState extends State<_StoryComposerSheet> {
  final _title = TextEditingController();
  final _price = TextEditingController();
  final _caption = TextEditingController();
  String _parentCatId = '';
  String _catId = '';
  XFile? _video;
  bool _uploading = false;
  String? _status;

  // Совпадает с лимитом сервера/nginx (50 МБ) и не даёт прочитать
  // гигабайтное видео в память.
  static const int _maxVideoMb = 50;

  @override
  void dispose() {
    _title.dispose();
    _price.dispose();
    _caption.dispose();
    super.dispose();
  }

  Future<void> _pickVideo() async {
    if (_uploading) return;
    XFile? f;
    try {
      f = await pickGalleryVideo();
    } catch (e) {
      if (mounted) showOkiToast(context, 'Не удалось открыть галерею: ${errorMessage(e)}', error: true);
      return;
    }
    if (f == null || !mounted) return;
    final size = await f.length();
    if (!mounted) return;
    if (size > _maxVideoMb * 1024 * 1024) {
      showOkiToast(context, 'Видео слишком большое. Максимум $_maxVideoMb МБ', error: true);
      return;
    }
    final name = f.name.toLowerCase();
    final isVideo = (f.mimeType ?? '').startsWith('video/') ||
        name.endsWith('.mp4') ||
        name.endsWith('.webm') ||
        name.endsWith('.mov') ||
        name.endsWith('.ogg') ||
        name.endsWith('.m4v');
    if (!isVideo) {
      showOkiToast(context, 'В шопс можно загрузить только видео', error: true);
      return;
    }
    setState(() => _video = f);
  }

  Future<void> _publish() async {
    if (_uploading) return;
    final title = _title.text.trim();
    final price = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    if (title.length < 3) {
      showOkiToast(context, 'Название товара — минимум 3 символа', error: true);
      return;
    }
    if (price == null || price <= 0) {
      showOkiToast(context, 'Укажите цену товара', error: true);
      return;
    }
    if (_catId.isEmpty) {
      showOkiToast(context, 'Выберите категорию товара', error: true);
      return;
    }
    final video = _video;
    if (video == null) {
      showOkiToast(context, 'Добавьте видео', error: true);
      return;
    }
    final caption = _caption.text.trim();
    final api = widget.state.api;
    setState(() {
      _uploading = true;
      _status = 'Создаём товар…';
    });
    try {
      // 1. Создаём товар (новое объявление, на модерацию).
      final listing = await api.createListing({
        'title': title,
        'description': 'Товар из шопса: ${caption.isEmpty ? title : caption}',
        'price': price,
        'category_id': _catId,
        'city': widget.state.city,
        'images': <String>[],
        'status': 'pending',
        'is_shop_product': true,
      });
      final listingId = listing['id']?.toString();
      if (!mounted) return;
      setState(() => _status = 'Загружаем видео…');
      // 2. Загружаем видео на сервер.
      final bytes = await video.readAsBytes();
      final name = video.name.isNotEmpty ? video.name : 'video.mp4';
      final url = await api.uploadFile(bytes: bytes, filename: name, mimeType: mimeTypeForFile(name));
      if (!mounted) return;
      setState(() => _status = 'Публикуем шопс…');
      // 3. Создаём шопс с привязкой к товару.
      final sizeMb = (bytes.length / (1024 * 1024) * 10).round() / 10;
      final story = await api.createUserStory({
        'media_url': url,
        'media_type': 'video',
        'caption': caption,
        'size_mb': sizeMb,
        'city': widget.state.city,
        if (listingId != null && listingId.isNotEmpty) 'listing_id': listingId,
      });
      if (!mounted) return;
      final result = story['id'] != null
          ? story
          : <String, dynamic>{
              'id': 'story-${DateTime.now().millisecondsSinceEpoch}',
              'media_url': url,
              'media_type': 'video',
              'caption': caption,
              'views': 0,
              'expires_at': DateTime.now().add(const Duration(days: 14)).toIso8601String(),
              'is_active': true,
              'user_id': widget.state.user?.id ?? '',
            };
      Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _status = null;
      });
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final roots = widget.state.rootCategories;
    Category? parent;
    for (final r in roots) {
      if (r.id == _parentCatId) {
        parent = r;
        break;
      }
    }
    final subs = parent == null ? const <Category>[] : widget.state.childrenOf(parent);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: c.outline.withValues(alpha: 0.6))),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(17, 10, 17, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(999)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text('Новый шопс', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                    ),
                    IconButton(
                      onPressed: _uploading ? null : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: c.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                OkiLabeledField(
                  label: 'Название товара',
                  child: TextField(
                    controller: _title,
                    enabled: !_uploading,
                    maxLength: 100,
                    style: TextStyle(fontSize: 14, color: c.text),
                    decoration: const InputDecoration(hintText: 'Например: Samsung Galaxy S27 Ultra', counterText: ''),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: OkiLabeledField(
                        label: 'Цена, ₽',
                        child: TextField(
                          controller: _price,
                          enabled: !_uploading,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                          style: TextStyle(fontSize: 14, color: c.text),
                          decoration: const InputDecoration(hintText: '180000'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: OkiLabeledField(
                        label: 'Категория',
                        child: DropdownButtonFormField<String>(
                          initialValue: _parentCatId,
                          isExpanded: true,
                          decoration: const InputDecoration(hintText: 'Выберите категорию'),
                          dropdownColor: c.card,
                          style: TextStyle(fontSize: 14, color: c.text),
                          onChanged: _uploading
                              ? null
                              : (v) => setState(() {
                                    _parentCatId = v ?? '';
                                    _catId = _parentCatId;
                                  }),
                          items: [
                            const DropdownMenuItem(value: '', child: Text('Выберите категорию')),
                            for (final r in roots) DropdownMenuItem(value: r.id, child: Text(r.name, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (subs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  OkiLabeledField(
                    label: 'Подкатегория',
                    optional: true,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey<String>('sub-$_parentCatId'),
                      initialValue: _catId == _parentCatId ? _parentCatId : _catId,
                      isExpanded: true,
                      decoration: const InputDecoration(),
                      dropdownColor: c.card,
                      style: TextStyle(fontSize: 14, color: c.text),
                      onChanged: _uploading
                          ? null
                          : (v) => setState(() => _catId = v ?? _parentCatId),
                      items: [
                        DropdownMenuItem(value: _parentCatId, child: Text('Без подкатегории')),
                        for (final s in subs) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OkiLabeledField(
                  label: 'Видео',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: _uploading ? null : _pickVideo,
                        borderRadius: BorderRadius.circular(13),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          decoration: BoxDecoration(
                            color: c.low,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: _video == null ? c.outline : c.primary.withValues(alpha: 0.6)),
                          ),
                          child: Row(
                            children: [
                              Icon(_video == null ? Icons.video_library_outlined : Icons.movie_creation_outlined, size: 19, color: c.primary),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  _video == null ? 'Выбрать видео' : (_video!.name.isNotEmpty ? _video!.name : 'Видео выбрано'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text),
                                ),
                              ),
                              if (_video != null) ...[
                                const SizedBox(width: 8),
                                Text('Заменить', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary)),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'В шопс можно загрузить только видео (MP4, WebM, MOV, OGG). До 180 сек, до $_maxVideoMb МБ.',
                        style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _caption,
                  enabled: !_uploading,
                  style: TextStyle(fontSize: 14, color: c.text),
                  decoration: const InputDecoration(hintText: 'Подпись к видео (необязательно)'),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _uploading ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        child: const Text('Отмена'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _uploading ? null : _publish,
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_uploading) ...[
                              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                _uploading ? (_status ?? 'Публикация…') : 'Опубликовать',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
