/// Конфигурация сборки: адрес API и публичный адрес сайта.
///
/// Домен не зашит в код. Передаётся при сборке:
///
/// ```
/// flutter build apk --dart-define=API_BASE_URL=https://your-cms.example/api
/// ```
///
/// При необходимости публичный адрес сайта (для ссылок «поделиться» и
/// подсказок в интерфейсе) можно задать отдельно:
///
/// ```
/// --dart-define=SITE_URL=https://your-cms.example
/// ```
///
/// Если `SITE_URL` не задан, он выводится из `API_BASE_URL`.
class AppConfig {
  const AppConfig._();

  /// Базовый адрес REST API (например, `https://cms.example/api`).
  static const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static const String _siteUrlOverride = String.fromEnvironment('SITE_URL');

  static Uri? get apiUri {
    final raw = apiBaseUrl.trim();
    return raw.isEmpty ? null : Uri.tryParse(raw);
  }

  /// Публичный адрес сайта без `/api` (без завершающего слэша).
  static String get siteUrl {
    final override = _siteUrlOverride.trim().replaceAll(RegExp(r'/+$'), '');
    if (override.isNotEmpty) return override;
    final uri = apiUri;
    if (uri == null || uri.host.isEmpty) return '';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port';
  }

  static String get siteHost => Uri.tryParse(siteUrl)?.host ?? '';

  /// Корневой домен магазинов: `api.example.com` → `example.com`.
  static String get rootDomain {
    final host = siteHost;
    return host.startsWith('api.') ? host.substring(4) : host;
  }

  /// Полный адрес магазина по поддомену (или сам поддомен, если домен неизвестен).
  static String shopDomain(String subdomain) {
    final sub = subdomain.trim();
    if (sub.isEmpty) return '';
    final root = rootDomain;
    return root.isEmpty ? sub : '$sub.$root';
  }

  /// Абсолютный URL из относительного пути; пустая строка, если домен не задан.
  static String absolute(String path) {
    final base = siteUrl;
    if (base.isEmpty) return '';
    if (path.isEmpty) return base;
    return path.startsWith('/') ? '$base$path' : '$base/$path';
  }
}
