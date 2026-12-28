import 'dart:async';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_rustore_push/flutter_rustore_push.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';

/// Глобальный ключ навигатора — для перехода по deep link из push.
final GlobalKey<NavigatorState> okiNavigatorKey = GlobalKey<NavigatorState>();

/// Глобальный ключ ScaffoldMessenger — для всплывающих push-уведомлений,
/// когда приложение открыто.
final GlobalKey<ScaffoldMessengerState> okiMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Путь приложения, на который ведёт push-уведомление.
///
/// Сервер присылает веб-ссылки (`link`) и тип уведомления (`type`). Здесь они
/// приводятся к маршрутам мобильного приложения:
/// - `/messages/:id` → конкретный диалог;
/// - `/profile` → `/dashboard/profile`;
/// - `/company/:id/join/:code` → `/company/join/:code`;
/// - `/admin/...` → соответствующий раздел мобильной админки;
/// - пустые link и type (обычный запуск, а не нажатие на push) → `null`,
///   чтобы приложение не уводило на «Уведомления»;
/// - пустая ссылка, но известный тип → маршрут по типу уведомления.
String? resolvePushLink(String link, String type) {
  var path = link.trim();
  final typ = type.trim();
  if (path.isEmpty) {
    if (typ.isEmpty) return null;
    switch (typ) {
      case 'message':
      case 'support':
        return '/messages';
      default:
        return '/notifications';
    }
  }
  final uri = Uri.tryParse(path);
  if (uri != null && uri.hasScheme) {
    // Поддерживаем и обычные пути сайта, и старые hash-ссылки из писем
    // (`https://okiok.ru/#/reset-password?token=...`).
    final fragment = uri.fragment.startsWith('/')
        ? uri.fragment
        : (uri.fragment.startsWith('#/') ? uri.fragment.substring(1) : '');
    if ((uri.path.isEmpty || uri.path == '/') && fragment.isNotEmpty) {
      path = fragment;
    } else {
      path = uri.path + (uri.hasQuery ? '?${uri.query}' : '');
    }
  }
  if (path == '/admin' || path.startsWith('/admin/') || path.startsWith('/admin?')) {
    // Админские ссылки ведут в разделы приложения; старый формат
    // `/admin?tab=support&id=...` тоже поддерживаем.
    if (path.startsWith('/admin?')) {
      final q = Uri.parse(path).queryParameters;
      final section = (q['tab'] ?? '').trim().isEmpty ? 'dashboard' : q['tab']!.trim();
      final id = (q['id'] ?? '').trim();
      return id.isEmpty ? '/admin/$section' : '/admin/$section/$id';
    }
    return path;
  }
  if (path == '/profile') return '/dashboard/profile';
  final join = RegExp(r'^/company/[^/]+/join/([^/?#]+)').firstMatch(path);
  if (join != null) return '/company/join/${join.group(1)}';
  return path;
}

/// Push-уведомления RuStore: регистрация токена устройства на сервере OkiOk
/// (`POST /auth/push-token`) и переход по deep link из уведомления.
///
/// ID проекта задаётся в одном месте — `android/gradle.properties`
/// (`rustorePushProjectId`), откуда попадает в AndroidManifest и читается здесь.
class OkiPush {
  OkiPush._();

  static const MethodChannel _channel = MethodChannel('ru.okiok.mobile/push');
  static bool _initialized = false;
  static String _token = '';
  static String _projectId = '';
  static bool? _wasAuthed;

  static Future<void> init(AppState state, void Function(String link) onOpen) async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPushClick') {
        _handlePayload(call.arguments, onOpen);
      }
    });

    // Токен регистрируем на сервере при входе и удаляем при выходе.
    _wasAuthed = state.isAuthed;
    state.addListener(() {
      final authed = state.isAuthed;
      if (authed == _wasAuthed) return;
      _wasAuthed = authed;
      if (authed && _token.isNotEmpty) {
        unawaited(_registerToken(state, _token));
      }
      // При выходе токен отвязывает AppState.signOut, пока сессия ещё
      // действительна (здесь она уже сброшена).
    });

    // Приложение запущено нажатием на уведомление.
    try {
      final initial = await _channel.invokeMethod<Object?>('getInitialLink');
      _handlePayload(initial, onOpen);
    } catch (_) {}

    try {
      _projectId = await _channel.invokeMethod<String>('getPushProjectId') ?? '';
    } catch (_) {
      _projectId = '';
    }
    // Без ID проекта RuStore SDK не инициализируем: пустой project_id
    // приводит к ошибке нативной инициализации.
    if (_projectId.isEmpty) return;

    try {
      await RustorePushClient.attachCallbacks(
        onNewToken: (value) {
          _token = '$value';
          unawaited(_registerToken(state, _token));
        },
        onError: (_) {},
        onMessageReceived: (value) {
          // Системное push-уведомление уже показано ОС; в приложении
          // дополнительно ничего не всплывает — только обновляем список.
          unawaited(state.refreshNotifications());
        },
        onMessageOpenedApp: (value) {
          _handleData(value?.data, onOpen);
        },
      );
      final available = await RustorePushClient.available();
      if (!available) return;
      // Уведомление, из которого запустили приложение (data-режим).
      try {
        final initialMessage = await RustorePushClient.getInitialMessage();
        final data = initialMessage?.data;
        if (data != null) _handleData(data, onOpen);
      } catch (_) {}
      _token = await RustorePushClient.getToken();
      await _registerToken(state, _token);
    } catch (_) {
      // Нет RuStore на устройстве или push отключён — приложение работает без push.
    }
  }

  static void _handlePayload(Object? payload, void Function(String link) onOpen) {
    if (payload == null) return;
    if (payload is String) {
      if (payload.trim().isEmpty) return;
      final route = resolvePushLink(payload, '');
      if (route != null && route.isNotEmpty) onOpen(route);
      return;
    }
    if (payload is Map) {
      _handleData(payload.map((k, v) => MapEntry(k.toString(), v?.toString())), onOpen);
    }
  }

  static void _handleData(Map<String?, String?>? data, void Function(String link) onOpen) {
    if (data == null) return;
    final type = (data['type'] ?? '').trim();
    final link = (data['link'] ?? '').trim();
    // Пустой payload (обычный запуск приложения) игнорируем.
    if (link.isEmpty && type.isEmpty) return;
    final route = resolvePushLink(link, type);
    if (route != null && route.isNotEmpty) onOpen(route);
  }

  static Future<void> _registerToken(AppState state, String token) async {
    if (token.isEmpty || !state.isAuthed || _projectId.isEmpty) return;
    try {
      await state.api.send('POST', '/auth/push-token', body: {
        'token': token,
        'platform': 'android',
        'project': _projectId,
      });
      state.pushToken = token;
    } catch (_) {
      // Зарегистрируем при следующем событии токена/входа.
    }
  }

}
