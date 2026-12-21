import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/rustore_review.dart';
import 'package:okiok_mobile/core/rustore_update.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RuStore Update: при отсутствии плагина info() не падает, а возвращает null', () async {
    final info = await RuStoreUpdate.info();
    expect(info, isNull);
    final res = await RuStoreUpdate.download();
    expect(res, isNull);
  });

  test('RuStore Review: запуск после 3 полезных действий и пауза 30 дней', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await RuStoreReview.recordAction();
    await RuStoreReview.recordAction();
    expect(prefs.getInt('rustore_review_actions'), 2);
    expect(prefs.getInt('rustore_review_last_attempt_ms'), isNull);

    await RuStoreReview.recordAction();
    final firstAttempt = prefs.getInt('rustore_review_last_attempt_ms');
    expect(firstAttempt, isNotNull);
    expect(prefs.getInt('rustore_review_actions'), isNull);

    // Повторные действия в течение 30 дней не запускают запрос заново.
    await RuStoreReview.recordAction();
    await RuStoreReview.recordAction();
    await RuStoreReview.recordAction();
    expect(prefs.getInt('rustore_review_last_attempt_ms'), firstAttempt);
    expect(prefs.getInt('rustore_review_actions'), 3);
  });
}
