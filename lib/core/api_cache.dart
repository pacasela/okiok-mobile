import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Лёгкий офлайн-кэш публичных GET-ответов API.
///
/// Ответы сохраняются в SharedPreferences и используются как fallback, если
/// сети нет или сервер вернул 5xx. Ключи разделены по аккаунту (хэш токена),
/// чтобы данные одного пользователя не показывались другому на том же
/// устройстве. Тяжёлые ответы (>300 КБ, например полное дерево категорий)
/// не кэшируются.
class ApiCache {
  ApiCache._();

  static const String _prefix = 'okiok_api_cache_v2:';
  static const int _maxBytes = 300 * 1024;
  static const Duration _ttl = Duration(days: 7);

  static Future<void> write(String key, dynamic data) async {
    try {
      final payload = jsonEncode({
        't': DateTime.now().millisecondsSinceEpoch,
        'd': data,
      });
      if (payload.length > _maxBytes) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefix$key', payload);
    } catch (_) {
      // Кэш не критичен: ошибка сериализации/хранилища не должна ломать запрос.
    }
  }

  static Future<dynamic> read(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix$key');
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final ts = map['t'];
      if (ts is! num) return null;
      if (DateTime.now().millisecondsSinceEpoch - ts.toInt() > _ttl.inMilliseconds) {
        return null;
      }
      return map['d'];
    } catch (_) {
      return null;
    }
  }
}

/// Пространство кэша для текущего аккаунта (без хранения самого токена).
String apiCacheNamespace(String? token) {
  if (token == null || token.isEmpty) return 'guest';
  var hash = 0x811c9dc5;
  for (final code in token.codeUnits) {
    hash ^= code;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return 'u${hash.toRadixString(16).padLeft(8, '0')}';
}
