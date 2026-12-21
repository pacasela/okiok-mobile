import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_rustore_update/flutter_rustore_update.dart';

/// Обёртка над RuStore In-app Updates SDK.
///
/// Все ошибки плагина (RuStore не установлен, устаревшая версия RuStore,
/// пользователь не авторизован, нет данных о приложении в консоли и т.д.)
/// перехватываются здесь и только логируются: приложение должно продолжать
/// работать и на устройствах без RuStore (например, при установке APK напрямую).
class RuStoreUpdate {
  static StreamSubscription<RequestResponse>? _subscription;

  /// Запрашивает информацию о доступности обновления.
  /// Возвращает `null`, если SDK недоступен или запрос завершился ошибкой.
  static Future<UpdateInfo?> info() async {
    try {
      return await RustoreUpdateClient.info();
    } catch (e) {
      debugPrint('[rustore-update] info unavailable: $e');
      return null;
    }
  }

  /// Подписка на статусы загрузки/установки обновления.
  static void listen({
    required void Function(RequestResponse state) onState,
    void Function(Object error)? onError,
  }) {
    _subscription?.cancel();
    try {
      _subscription = RustoreUpdateClient.stateStream.listen(
        onState,
        onError: (Object error) {
          debugPrint('[rustore-update] state stream error: $error');
          onError?.call(error);
        },
      );
    } catch (e) {
      debugPrint('[rustore-update] state stream unavailable: $e');
    }
  }

  /// Запускает сценарий отложенного обновления (с UI RuStore).
  ///
  /// Перед запуском заново запрашивает `info()`: объект `AppUpdateInfo` после
  /// однократного использования становится невалидным, а плагин хранит его
  /// внутри нативного слоя.
  static Future<DownloadResponse?> download() async {
    try {
      await RustoreUpdateClient.info();
      return await RustoreUpdateClient.download();
    } catch (e) {
      debugPrint('[rustore-update] download failed: $e');
      return null;
    }
  }

  /// Гибкое завершение обновления: диалог RuStore и перезапуск приложения.
  static Future<bool> completeUpdateFlexible() async {
    try {
      await RustoreUpdateClient.completeUpdateFlexible();
      return true;
    } catch (e) {
      debugPrint('[rustore-update] completeUpdateFlexible failed: $e');
      return false;
    }
  }

  /// Отписывается от потока статусов (вызывается при dispose корневого виджета).
  static Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
