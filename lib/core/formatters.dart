import '../theme/tokens.dart';

/// `formatPrice` из `src/lib/utils.ts`.
String formatPrice(num? price, [String currency = 'RUB']) {
  const symbols = {'RUB': '₽', 'USD': '\$', 'EUR': '€'};
  final safe = price ?? 0;
  return '${formatNumber(safe)} ${symbols[currency] ?? currency}';
}

const _monthsGen = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
  'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
];

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  final dt = DateTime.tryParse(value.toString());
  return dt?.toLocal();
}

/// `formatDate` из `src/lib/utils.ts`: «только что», «5 мин назад», «2 ч назад»,
/// «3 дн назад», иначе «12 декабря».
String formatDate(dynamic value) {
  final d = _parseDate(value);
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  final minutes = diff.inMinutes;
  if (minutes < 1) return 'только что';
  if (minutes < 60) return '$minutes мин назад';
  final hours = diff.inHours;
  if (hours < 24) return '$hours ч назад';
  final days = diff.inDays;
  if (days < 7) return '$days дн назад';
  return '${d.day} ${_monthsGen[d.month - 1]}';
}

/// Абсолютная дата: «12 декабря 2026».
String formatExpiryDate(dynamic value) {
  final d = _parseDate(value);
  if (d == null) return 'бессрочно';
  return '${d.day} ${_monthsGen[d.month - 1]} ${d.year}';
}

/// Дата и время: «12 декабря, 14:30».
String formatDateTime(dynamic value) {
  final d = _parseDate(value);
  if (d == null) return '';
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_monthsGen[d.month - 1]}, $hh:$mm';
}

String formatTime(dynamic value) {
  final d = _parseDate(value);
  if (d == null) return '';
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Компактное время в пузыре чата (`formatChatTime` из `src/lib/utils.ts`):
/// сегодня — «14:05», вчера — «вчера 14:05», раньше — «22.12 14:05».
String formatChatTime(dynamic value) {
  final d = _parseDate(value);
  if (d == null) return '';
  final time = formatTime(d);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  if (day == today) return time;
  if (day == today.subtract(const Duration(days: 1))) return 'вчера $time';
  final dd = d.day.toString().padLeft(2, '0');
  final mm = d.month.toString().padLeft(2, '0');
  return '$dd.$mm $time';
}

/// Длительность голосового сообщения: «0:12».
String formatDuration(int seconds) {
  final s = seconds.clamp(0, 3600);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Размер вложения: «1,2 МБ» / «340 КБ» / «420 Б».
String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes Б';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} КБ';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} МБ';
}

String plural(int n, String one, String few, String many) {
  final mod10 = n.abs() % 10;
  final mod100 = n.abs() % 100;
  if (mod10 == 1 && mod100 != 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return few;
  return many;
}

String formatCount(int n, String one, String few, String many) => '${formatNumber(n)} ${plural(n, one, few, many)}';

String getStatusLabel(String status) {
  const labels = {
    'pending': 'На модерации',
    'active': 'Активно',
    'boosted': 'Поднято',
    'blocked': 'Заблокировано',
    'completed': 'Завершено',
    'draft': 'Черновик',
    'rejected': 'Отклонено',
  };
  return labels[status] ?? status;
}

String getConditionLabel(String condition) {
  const labels = {
    'new': 'Новое',
    'used': 'Б/у',
    'excellent': 'Отличное',
    'good': 'Хорошее',
    'refurbished': 'Восстановленное',
  };
  return labels[condition] ?? condition;
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  String first(String s) => s.isEmpty ? '' : s.substring(0, 1).toUpperCase();
  if (parts.length == 1) return first(parts.first);
  return '${first(parts[0])}${first(parts[1])}';
}

String? nonEmpty(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.toInt() ?? fallback;
  return fallback;
}

double asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '.')) ?? fallback;
  return fallback;
}

bool asBool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == 'true' || v == '1' || v == 't';
  return false;
}
