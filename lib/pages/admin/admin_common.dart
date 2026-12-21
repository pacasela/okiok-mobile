import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../core/formatters.dart';
import '../../theme/tokens.dart';
import '../../widgets/common.dart';

/// Открывает раздел полной веб-админки в браузере.
Future<void> openAdminWeb(BuildContext context, String section) async {
  final clean = section.trim().isEmpty ? 'dashboard' : section.trim();
  final base = AppConfig.siteUrl;
  if (base.isEmpty) {
    if (context.mounted) {
      showOkiToast(context, 'Не задан публичный адрес сайта (--dart-define=SITE_URL)', error: true);
    }
    return;
  }
  final url = Uri.parse('$base/admin/$clean');
  try {
    final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      showOkiToast(context, 'Не удалось открыть браузер', error: true);
    }
  } catch (_) {
    if (context.mounted) showOkiToast(context, 'Не удалось открыть браузер', error: true);
  }
}

Color adminSuccessText(BuildContext context) => context.oki.success;

/// Цвета статусной плашки для тёмной/светлой темы.
({Color bg, Color fg}) adminStatusColors(BuildContext context, String? status) {
  final c = context.oki;
  switch ((status ?? '').trim()) {
    case 'active':
    case 'approved':
    case 'visible':
    case 'answered':
    case 'resolved':
    case 'completed':
    case 'paid':
      return (bg: c.successBg, fg: c.success);
    case 'pending':
    case 'draft':
    case 'moderation':
    case 'open':
    case 'new':
    case 'warning':
      return (bg: c.warningBg, fg: c.warning);
    case 'blocked':
    case 'rejected':
    case 'hidden':
    case 'deleted':
    case 'banned':
    case 'cancelled':
    case 'urgent':
      return (bg: c.errorBg, fg: c.error);
    case 'boosted':
    case 'featured':
    case 'high':
      return (bg: c.primaryContainer, fg: c.onContainer);
    default:
      return (bg: c.container, fg: c.muted);
  }
}

String adminStatusLabel(String? status) {
  const labels = {
    'active': 'Активно',
    'pending': 'На модерации',
    'draft': 'Черновик',
    'blocked': 'Заблокировано',
    'completed': 'Завершено',
    'rejected': 'Отклонено',
    'boosted': 'Поднято',
    'approved': 'Одобрено',
    'visible': 'Опубликован',
    'hidden': 'Скрыт',
    'deleted': 'Удалён',
    'open': 'Открыт',
    'answered': 'Отвечен',
    'closed': 'Закрыт',
    'resolved': 'Решён',
    'dismissed': 'Отклонена',
    'new': 'Новый',
    'inactive': 'Неактивен',
    'expired': 'Истёк',
    'buy': 'Покупка',
    'rent': 'Аренда',
    'low': 'Низкий',
    'normal': 'Обычный',
    'high': 'Высокий',
    'urgent': 'Срочный',
    'user': 'Пользователь',
    'business': 'Бизнес',
    'admin': 'Админ',
    'operator': 'Оператор',
  };
  final key = (status ?? '').trim();
  if (key.isEmpty) return '—';
  return labels[key] ?? key;
}

/// Цветная плашка статуса.
class AdminStatusPill extends StatelessWidget {
  const AdminStatusPill({super.key, required this.status, this.label});

  final String? status;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = adminStatusColors(context, status);
    return OkiPill(
      label: label ?? adminStatusLabel(status),
      background: colors.bg,
      foreground: colors.fg,
    );
  }
}

/// Строка поиска админки с кнопкой очистки.
class AdminSearchBar extends StatefulWidget {
  const AdminSearchBar({
    super.key,
    required this.controller,
    this.hint = 'Поиск…',
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<AdminSearchBar> createState() => _AdminSearchBarState();
}

class _AdminSearchBarState extends State<AdminSearchBar> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      decoration: BoxDecoration(
        color: c.low,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outline.withValues(alpha: 0.6)),
      ),
      child: TextField(
        controller: widget.controller,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 14, color: c.text),
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: TextStyle(fontSize: 13.5, color: c.muted),
          prefixIcon: Icon(Icons.search_rounded, size: 20, color: c.muted),
          suffixIcon: widget.controller.text.isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                  onPressed: () {
                    widget.controller.clear();
                    widget.onChanged?.call('');
                    widget.onSubmitted?.call('');
                  },
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          isDense: true,
        ),
      ),
    );
  }
}

/// Горизонтальный ряд чипов-фильтров.
class AdminFilterRow extends StatelessWidget {
  const AdminFilterRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  /// Пары «значение — подпись».
  final List<(String, String)> options;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding),
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (_, i) {
          final (value, label) = options[i];
          return OkiChip(
            label: label,
            selected: selected == value,
            onTap: () => onSelect(value),
          );
        },
      ),
    );
  }
}

/// Ошибка загрузки с кнопкой повтора.
class AdminErrorView extends StatelessWidget {
  const AdminErrorView({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OkiMetrics.pagePadding),
      child: OkiCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Icon(Icons.cloud_off_rounded, size: 36, color: c.error),
            const SizedBox(height: 10),
            Text('Не удалось загрузить', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 4),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.4, color: c.muted)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Повторить'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Скелетоны списка на время загрузки.
class AdminSkeletonList extends StatelessWidget {
  const AdminSkeletonList({super.key, this.count = 4, this.height = 92});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Skeleton(height: height, radius: 18),
        ],
      ],
    );
  }
}

/// Кнопка «Показать ещё» для постраничной загрузки.
class AdminLoadMoreButton extends StatelessWidget {
  const AdminLoadMoreButton({super.key, required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        child: loading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Показать ещё'),
      ),
    );
  }
}

/// Диалог подтверждения действия.
Future<bool> adminConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Подтвердить',
  bool destructive = false,
}) async {
  final c = context.oki;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
      content: message == null
          ? null
          : Text(message, style: TextStyle(fontSize: 13.5, height: 1.45, color: c.muted)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('Отмена', style: TextStyle(color: c.muted)),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: destructive ? c.error : c.primary,
            foregroundColor: destructive ? Colors.white : c.onPrimary,
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

/// Диалог ввода причины/комментария. Возвращает текст или null (отмена).
/// Если [required] = true и поле пустое — показывает ошибку и не закрывается.
Future<String?> adminAskText(
  BuildContext context, {
  required String title,
  String? message,
  String? initial,
  String hint = 'Введите текст…',
  String confirmLabel = 'Подтвердить',
  bool required = false,
  bool destructive = false,
  int maxLines = 3,
}) async {
  final c = context.oki;
  final ctrl = TextEditingController(text: initial ?? '');
  String? error;
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void submit() {
          final text = ctrl.text.trim();
          if (required && text.isEmpty) {
            setState(() => error = 'Заполните поле');
            return;
          }
          Navigator.of(ctx).pop(text);
        }

        return AlertDialog(
          backgroundColor: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message != null) ...[
                Text(message, style: TextStyle(fontSize: 13, height: 1.4, color: c.muted)),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 1,
                maxLines: maxLines,
                style: TextStyle(fontSize: 14, height: 1.4, color: c.text),
                decoration: InputDecoration(hintText: hint, errorText: error),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: Text('Отмена', style: TextStyle(color: c.muted)),
            ),
            FilledButton(
              onPressed: submit,
              style: FilledButton.styleFrom(
                backgroundColor: destructive ? c.error : c.primary,
                foregroundColor: destructive ? Colors.white : c.onPrimary,
              ),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ),
  );
  ctrl.dispose();
  return result;
}

/// Нижняя шторка со списком действий. Возвращает выбранный ключ.
Future<String?> adminActionSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<({String value, String label, IconData icon, bool destructive})> actions,
}) {
  final c = context.oki;
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 10, 0, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.muted)),
                    ],
                  ],
                ),
              ),
              for (final a in actions)
                InkWell(
                  onTap: () => Navigator.of(ctx).pop(a.value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                    child: Row(
                      children: [
                        Icon(a.icon, size: 20, color: a.destructive ? c.error : c.primary),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Text(
                            a.label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: a.destructive ? c.error : c.text,
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 18, color: c.muted),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Строка «подпись — значение» для деталей.
class AdminDetailRow extends StatelessWidget {
  const AdminDetailRow({super.key, required this.label, required this.value, this.selectable = false});

  final String label;
  final String value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 122,
            child: Text(label, style: TextStyle(fontSize: 12.5, color: c.muted)),
          ),
          Expanded(
            child: selectable
                ? SelectableText(value.isEmpty ? '—' : value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text, height: 1.35))
                : Text(value.isEmpty ? '—' : value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text, height: 1.35)),
          ),
        ],
      ),
    );
  }
}

/// Метрика на дашборде (число + подпись).
class AdminMetricCard extends StatelessWidget {
  const AdminMetricCard({super.key, required this.label, required this.value, this.icon, this.accent, this.sub});

  final String label;
  final String value;
  final IconData? icon;
  final Color? accent;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final color = accent ?? c.primary;
    return OkiCard(
      padding: const EdgeInsets.all(13),
      radius: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 17, color: color),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.25, color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text),
          ),
          if (sub != null && sub!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.muted)),
          ],
        ],
      ),
    );
  }
}

/// Показ детальной информации в нижней шторке.
Future<void> showAdminSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<Widget> children,
}) {
  final c = context.oki;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.94,
      expand: false,
      builder: (ctx, scrollController) => Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 10, 6),
              child: Column(
                children: [
                  Container(width: 36, height: 4, decoration: BoxDecoration(color: c.outline, borderRadius: BorderRadius.circular(4))),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.2, color: c.text)),
                            if (subtitle != null && subtitle.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(subtitle, style: TextStyle(fontSize: 12.5, color: c.muted)),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded, color: c.muted),
                        tooltip: 'Закрыть',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.outline.withValues(alpha: 0.4)),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Строка списка с иконкой/аватаром, заголовком, подзаголовком и шевроном.
class AdminTile extends StatelessWidget {
  const AdminTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.badges = const [],
    this.footer,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final List<Widget> badges;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OkiCard(
      padding: const EdgeInsets.all(13),
      radius: 18,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.3, color: c.text)),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.4, color: c.muted)),
                ],
                if (badges.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Wrap(spacing: 6, runSpacing: 5, children: badges),
                ],
                if (footer != null) ...[
                  const SizedBox(height: 8),
                  footer!,
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else if (onTap != null) ...[
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.chevron_right_rounded, size: 19, color: c.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Аватар-заглушка с инициалами для пользователей/компаний.
class AdminAvatar extends StatelessWidget {
  const AdminAvatar({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, size: 20, color: c.onContainer)
          : Text(
              initialsOf(text),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.onContainer),
            ),
    );
  }
}

/// Форматирование даты создания/обновления с запасом на null.
String adminDate(dynamic value) {
  final s = nonEmpty(value);
  if (s == null) return '';
  final dt = formatDateTime(s);
  return dt.isEmpty ? s : dt;
}

/// Рубли/валюта для карточек.
String adminMoney(dynamic amount, [dynamic currency]) {
  final cur = (currency ?? 'RUB').toString();
  return formatPrice(asDouble(amount), cur.isEmpty ? 'RUB' : cur);
}

/// Первая картинка из массива `images` или обложка шопса/медиа.
String? adminFirstImage(Map<String, dynamic> row) {
  final images = row['images'];
  if (images is List && images.isNotEmpty) {
    for (final img in images) {
      final s = nonEmpty(img);
      if (s != null) return s;
    }
  }
  return nonEmpty(row['story_cover_image']) ?? nonEmpty(row['story_media_url']) ?? nonEmpty(row['cover_image']) ?? nonEmpty(row['media_url']);
}

/// Кнопка-ссылка на полную веб-админку раздела.
class AdminWebLinkButton extends StatelessWidget {
  const AdminWebLinkButton({super.key, required this.section, this.label = 'Полная версия в веб-админке'});

  final String section;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    return OutlinedButton.icon(
      onPressed: () => openAdminWeb(context, section),
      icon: Icon(Icons.open_in_new_rounded, size: 16, color: c.primary),
      label: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(44),
        side: BorderSide(color: c.outline),
        foregroundColor: c.primary,
      ),
    );
  }
}
