import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// Универсальный блок отзывов (порт `ReviewsSection.tsx`): рейтинг,
/// распределение оценок, создание/редактирование/удаление своего отзыва,
/// жалоба на чужой отзыв и ответ компании.
class OkiReviewsSection extends StatefulWidget {
  const OkiReviewsSection({
    super.key,
    required this.targetType,
    required this.targetId,
    this.canRespond = false,
  });

  /// `user` | `company` | `listing`.
  final String targetType;
  final String targetId;

  /// Может ли текущий пользователь отвечать на отзывы компании.
  final bool canRespond;

  @override
  State<OkiReviewsSection> createState() => _OkiReviewsSectionState();
}

class _OkiReviewsSectionState extends State<OkiReviewsSection> {
  bool _loading = true;
  List<Map<String, dynamic>> _reviews = const [];
  Map<String, dynamic> _aggregate = const {};
  bool _busy = false;

  String get _label => widget.targetType == 'user'
      ? 'о пользователе'
      : widget.targetType == 'company'
          ? 'о компании'
          : 'о товаре';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant OkiReviewsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetType != widget.targetType || oldWidget.targetId != widget.targetId) {
      setState(() {
        _loading = true;
        _reviews = const [];
        _aggregate = const {};
      });
      _load();
    }
  }

  Future<void> _load() async {
    final api = context.read<AppState>().api;
    try {
      final results = await Future.wait<dynamic>([
        api.fetchReviews(widget.targetType, widget.targetId),
        api.fetchRatingAggregate(widget.targetType, widget.targetId),
      ]);
      if (!mounted) return;
      setState(() {
        _reviews = (results[0] as List).cast<Map<String, dynamic>>();
        _aggregate = results[1] as Map<String, dynamic>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  bool _ensureAuthed() {
    final state = context.read<AppState>();
    if (state.isAuthed) return true;
    showOkiToast(context, 'Войдите, чтобы оставить отзыв', error: true);
    final route = ModalRoute.of(context)?.settings.name;
    Navigator.of(context).pushNamed(
      '/signin',
      arguments: route != null && route.isNotEmpty ? {'next': route} : const {},
    );
    return false;
  }

  Future<void> _create() async {
    if (!_ensureAuthed()) return;
    final draft = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ReviewFormSheet(title: 'Оставить отзыв', submitLabel: 'Опубликовать'),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.createReview(
            targetType: widget.targetType,
            targetId: widget.targetId,
            rating: asInt(draft['rating'], 5),
            title: (draft['title'] ?? '').toString(),
            comment: (draft['comment'] ?? '').toString(),
          );
      if (!mounted) return;
      showOkiToast(context, 'Отзыв опубликован');
      await _load();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(Map<String, dynamic> review) async {
    final draft = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReviewFormSheet(
        title: 'Редактировать отзыв',
        submitLabel: 'Сохранить',
        initialRating: asInt(review['rating'], 5),
        initialTitle: (review['title'] ?? '').toString(),
        initialComment: (review['comment'] ?? '').toString(),
      ),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.updateReview(
            '${review['id']}',
            rating: asInt(draft['rating'], 5),
            title: (draft['title'] ?? '').toString(),
            comment: (draft['comment'] ?? '').toString(),
          );
      if (!mounted) return;
      showOkiToast(context, 'Отзыв обновлён');
      await _load();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> review) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить отзыв?'),
        content: const Text('Отзыв исчезнет из публичного списка и перестанет влиять на рейтинг. Действие необратимо.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.deleteReview('${review['id']}');
      if (!mounted) return;
      showOkiToast(context, 'Отзыв удалён');
      await _load();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _complain(Map<String, dynamic> review) async {
    if (!_ensureAuthed()) return;
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ComplainSheet(),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.complainReview(
            '${review['id']}',
            result['reason'] ?? 'other',
            comment: result['comment'] ?? '',
          );
      if (!mounted) return;
      showOkiToast(context, 'Жалоба отправлена на модерацию');
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respond(Map<String, dynamic> review) async {
    final existing = (review['response'] ?? '').toString();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _ResponseDialog(initial: existing),
    );
    if (text == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.respondToReview('${review['id']}', text);
      if (!mounted) return;
      showOkiToast(context, 'Ответ опубликован');
      await _load();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteResponse(Map<String, dynamic> review) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить ответ компании?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.deleteReviewResponse('${review['id']}');
      if (!mounted) return;
      showOkiToast(context, 'Ответ удалён');
      await _load();
    } catch (e) {
      if (mounted) showOkiToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    final user = state.user;
    final isAdmin = user?.role == 'admin';
    final average = asDouble(_aggregate['average']);
    final count = asInt(_aggregate['count'], _reviews.length);
    final grid = [
      (5, asInt(_aggregate['dist_5'])),
      (4, asInt(_aggregate['dist_4'])),
      (3, asInt(_aggregate['dist_3'])),
      (2, asInt(_aggregate['dist_2'])),
      (1, asInt(_aggregate['dist_1'])),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Отзывы $_label${count > 0 ? ' ($count)' : ''}',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text),
              ),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _create,
              icon: const Icon(Icons.star_outline_rounded, size: 17),
              label: const Text('Оставить отзыв'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        OkiCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Text(average > 0 ? average.toStringAsFixed(1) : '—', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.1, color: c.text)),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 5; i++)
                        Icon(i < average.round() ? Icons.star_rounded : Icons.star_border_rounded, size: 15, color: const Color(0xFFE0A100)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(formatCount(count, 'отзыв', 'отзыва', 'отзывов'), style: TextStyle(fontSize: 11.5, color: c.muted)),
                ],
              ),
              if (count > 0) ...[
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: [
                      for (final row in grid)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              SizedBox(width: 26, child: Text('${row.$1} ★', style: TextStyle(fontSize: 11, color: c.muted))),
                              const SizedBox(width: 6),
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: count > 0 ? (row.$2 / count).clamp(0.0, 1.0) : 0,
                                    minHeight: 6,
                                    backgroundColor: c.container,
                                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFE0A100)),
                                  ),
                                ),
                              ),
                              SizedBox(width: 24, child: Text('${row.$2}', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: c.muted))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          )
        else if (_reviews.isEmpty)
          OkiEmptyState(
            icon: Icons.rate_review_outlined,
            title: 'Отзывов пока нет',
            message: 'Станьте первым, кто оставит отзыв $_label.',
          )
        else
          for (final r in _reviews) ...[
            _reviewCard(c, r, user, isAdmin),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _reviewCard(OkiColors c, Map<String, dynamic> r, dynamic user, bool isAdmin) {
    final author = nonEmpty(r['reviewer_name']) ?? 'Пользователь';
    final rating = asDouble(r['rating']);
    final title = nonEmpty(r['title']) ?? '';
    final comment = nonEmpty(r['comment']) ?? '';
    final response = nonEmpty(r['response']) ?? '';
    final reviewerId = '${r['reviewer_id'] ?? ''}';
    final myId = '${user?.id ?? ''}';
    final mine = user != null && reviewerId == myId;
    final authenticated = user != null;

    return OkiCard(
      padding: const EdgeInsets.all(14),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
                child: Text(initialsOf(author), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c.onContainer)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(author, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
                    if ((r['created_at'] ?? '').toString().isNotEmpty)
                      Text(formatDate(r['created_at']), style: TextStyle(fontSize: 11, color: c.muted)),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 5; i++)
                    Icon(i < rating.round() ? Icons.star_rounded : Icons.star_border_rounded, size: 14, color: const Color(0xFFE0A100)),
                ],
              ),
            ],
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
          ],
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(comment, style: TextStyle(fontSize: 13, height: 1.55, color: c.text)),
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
                  Text('Ответ компании', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.primary)),
                  const SizedBox(height: 3),
                  Text(response, style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text)),
                  if (widget.canRespond || isAdmin) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        _link(c, 'Изменить', () => _respond(r)),
                        const SizedBox(width: 14),
                        _link(c, 'Удалить', () => _deleteResponse(r), danger: true),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 2,
            children: [
              if (mine) _link(c, 'Редактировать', () => _edit(r)),
              if (mine || isAdmin) _link(c, 'Удалить', () => _delete(r), danger: true),
              if (authenticated && !mine) _link(c, 'Пожаловаться', () => _complain(r), danger: true),
              if (widget.canRespond && response.isEmpty) _link(c, 'Ответить', () => _respond(r)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _link(OkiColors c, String text, VoidCallback onTap, {bool danger = false}) {
    return InkWell(
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: Text(
          text,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: danger ? c.error : c.primary),
        ),
      ),
    );
  }
}

class _ReviewFormSheet extends StatefulWidget {
  const _ReviewFormSheet({
    required this.title,
    required this.submitLabel,
    this.initialRating = 5,
    this.initialTitle = '',
    this.initialComment = '',
  });

  final String title;
  final String submitLabel;
  final int initialRating;
  final String initialTitle;
  final String initialComment;

  @override
  State<_ReviewFormSheet> createState() => _ReviewFormSheetState();
}

class _ReviewFormSheetState extends State<_ReviewFormSheet> {
  late int _rating = widget.initialRating.clamp(1, 5);
  late final TextEditingController _titleCtrl = TextEditingController(text: widget.initialTitle);
  late final TextEditingController _commentCtrl = TextEditingController(text: widget.initialComment);

  @override
  void dispose() {
    _titleCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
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
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 14),
          Text(widget.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var s = 1; s <= 5; s++)
                IconButton(
                  onPressed: () => setState(() => _rating = s),
                  icon: Icon(
                    s <= _rating ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 30,
                    color: s <= _rating ? const Color(0xFFE0A100) : c.muted,
                  ),
                  tooltip: 'Оценка $s',
                ),
            ],
          ),
          const SizedBox(height: 8),
          OkiLabeledField(
            label: 'Заголовок',
            optional: true,
            child: TextField(
              controller: _titleCtrl,
              maxLength: 200,
              decoration: const InputDecoration(hintText: 'Коротко о впечатлении', counterText: ''),
            ),
          ),
          const SizedBox(height: 10),
          OkiLabeledField(
            label: 'Комментарий',
            child: TextField(
              controller: _commentCtrl,
              maxLines: 4,
              maxLength: 5000,
              decoration: const InputDecoration(hintText: 'Расскажите о вашем опыте…'),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Отмена'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop({
                    'rating': _rating,
                    'title': _titleCtrl.text.trim(),
                    'comment': _commentCtrl.text.trim(),
                  }),
                  child: Text(widget.submitLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComplainSheet extends StatefulWidget {
  const _ComplainSheet();

  @override
  State<_ComplainSheet> createState() => _ComplainSheetState();
}

class _ComplainSheetState extends State<_ComplainSheet> {
  String _reason = 'spam';
  final _commentCtrl = TextEditingController();

  static const _reasons = <(String, String)>[
    ('spam', 'Спам'),
    ('abuse', 'Оскорбления'),
    ('fake', 'Ложная информация'),
    ('other', 'Другое'),
  ];

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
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
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 14),
          Text('Пожаловаться на отзыв', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in _reasons)
                OkiChip(
                  label: r.$2,
                  selected: _reason == r.$1,
                  onTap: () => setState(() => _reason = r.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),
          OkiLabeledField(
            label: 'Комментарий',
            optional: true,
            child: TextField(
              controller: _commentCtrl,
              maxLines: 3,
              decoration: const InputDecoration(hintText: 'Подробности…'),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена'))),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop({'reason': _reason, 'comment': _commentCtrl.text.trim()}),
                  child: const Text('Отправить жалобу'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResponseDialog extends StatefulWidget {
  const _ResponseDialog({required this.initial});
  final String initial;

  @override
  State<_ResponseDialog> createState() => _ResponseDialogState();
}

class _ResponseDialogState extends State<_ResponseDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial.trim().isEmpty ? 'Ответить на отзыв' : 'Редактировать ответ'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLines: 4,
        decoration: const InputDecoration(hintText: 'Текст ответа…'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton(
          onPressed: () {
            final text = _ctrl.text.trim();
            if (text.isEmpty) return;
            Navigator.of(context).pop(text);
          },
          child: const Text('Опубликовать'),
        ),
      ],
    );
  }
}
