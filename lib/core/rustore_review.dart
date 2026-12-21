import 'package:flutter/foundation.dart';
import 'package:flutter_rustore_review/flutter_rustore_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// RuStore In-app Review SDK.
///
/// По рекомендациям RuStore:
/// - не добавляем кнопку «Оценить приложение» и не задаём вопросов перед показом;
/// - запускаем сценарий после того, как пользователь совершил несколько
///   полезных действий (избранное, чат с продавцом, публикация объявления);
/// - не чаще одного раза в 30 дней (дополнительно SDK сам ограничивает частоту
///   ошибками RuStoreRequestLimitReached / RuStoreReviewExists).
///
/// Любые ошибки (RuStore не установлен, пользователь не авторизован, лимит
/// показа, отзыв уже оставлен и т.д.) молча игнорируются.
class RuStoreReview {
  static const _kActions = 'rustore_review_actions';
  static const _kLastAttempt = 'rustore_review_last_attempt_ms';
  static const int _minActions = 3;
  static const Duration _cooldown = Duration(days: 30);

  static bool _initialized = false;
  static bool _running = false;

  /// Инициализация плагина (нужна перед показом формы оценки).
  static Future<void> init() async {
    if (_initialized) return;
    try {
      await RustoreReviewClient.initialize();
      _initialized = true;
    } catch (e) {
      debugPrint('[rustore-review] initialize failed: $e');
    }
  }

  /// Отмечает полезное действие пользователя и при достаточной вовлечённости
  /// запускает сценарий оценки и отзыва.
  static Future<void> recordAction() async {
    if (_running) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final actions = (prefs.getInt(_kActions) ?? 0) + 1;
      await prefs.setInt(_kActions, actions);
      if (actions < _minActions) return;

      final lastAttempt = prefs.getInt(_kLastAttempt) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - lastAttempt < _cooldown.inMilliseconds) return;

      _running = true;
      // Фиксируем попытку заранее, чтобы ошибки лимита/авторизации не
      // приводили к повторным запросам на каждом действии.
      await prefs.setInt(_kLastAttempt, now);
      await prefs.remove(_kActions);
      try {
        await init();
        await RustoreReviewClient.request();
        await RustoreReviewClient.review();
      } catch (e) {
        debugPrint('[rustore-review] request/review failed: $e');
      }
    } catch (e) {
      debugPrint('[rustore-review] recordAction failed: $e');
    } finally {
      _running = false;
    }
  }
}
