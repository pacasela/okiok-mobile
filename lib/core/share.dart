import 'package:flutter/services.dart';

const MethodChannel _shareChannel = MethodChannel('ru.okiok.mobile/share');

/// Системное меню «Поделиться» (`ACTION_SEND` на Android).
///
/// Возвращает `true`, если меню открыто, и `false`, если платформа/канал
/// недоступны (например, в тестах или на не-Android) — тогда вызывающий код
/// копирует ссылку в буфер обмена.
Future<bool> shareText({
  required String text,
  String? subject,
  String title = 'Поделиться',
}) async {
  if (text.trim().isEmpty) return false;
  try {
    final ok = await _shareChannel.invokeMethod<bool>('shareText', {
      'text': text,
      'subject': subject ?? '',
      'title': title,
    });
    return ok ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
