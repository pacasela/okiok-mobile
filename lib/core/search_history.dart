import 'package:shared_preferences/shared_preferences.dart';

/// История поисковых запросов на устройстве.
///
/// Хранится локально в SharedPreferences: последние [maxItems] запросов,
/// новые сверху, повторы (без учёта регистра) не дублируются.
class SearchHistory {
  SearchHistory._();

  static const String storageKey = 'okiok_search_history_v1';
  static const int maxItems = 8;

  /// Чистит список: обрезает пробелы, схлопывает повторяющиеся пробелы,
  /// убирает пустые строки и дубли без учёта регистра, оставляет первые
  /// [maxItems] записей.
  static List<String> normalize(Iterable<String> raw) {
    final out = <String>[];
    final seen = <String>{};
    for (final item in raw) {
      final q = _clean(item);
      if (q.isEmpty) continue;
      if (!seen.add(q.toLowerCase())) continue;
      out.add(q);
      if (out.length >= maxItems) break;
    }
    return out;
  }

  static String _clean(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static Future<List<String>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return normalize(prefs.getStringList(storageKey) ?? const []);
    } catch (_) {
      // Хранилище недоступно (например, в тестах без плагина) — истории нет.
      return const [];
    }
  }

  /// Добавляет запрос в начало истории и возвращает обновлённый список.
  static Future<List<String>> add(String query) async {
    final q = _clean(query);
    final current = await load();
    if (q.isEmpty) return current;
    final next = normalize([q, ...current]);
    await _save(next);
    return next;
  }

  /// Удаляет один запрос (без учёта регистра) и возвращает обновлённый список.
  static Future<List<String>> remove(String query) async {
    final q = _clean(query).toLowerCase();
    final current = await load();
    final next = current.where((item) => item.toLowerCase() != q).toList();
    if (next.length == current.length) return current;
    await _save(next);
    return next;
  }

  /// Полностью очищает историю.
  static Future<List<String>> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(storageKey);
    } catch (_) {}
    return const [];
  }

  static Future<void> _save(List<String> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(storageKey, items);
    } catch (_) {}
  }
}
