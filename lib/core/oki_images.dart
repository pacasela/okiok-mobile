import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_config.dart';

/// Размеры декодирования изображений.
///
/// Раньше `Image.network` декодировал оригинал (например, 800×600) для каждой
/// маленькой карточки. На главной одновременно 20+ карточек, магазины и VIP —
/// это десятки мегабайт decoded-памяти и долгие кадры. Теперь ширина декода
/// считается по фактическому размеру виджета × devicePixelRatio и округляется
/// вверх до сетки 32 px, чтобы одинаковые карточки попадали в один ключ кэша.
const int _decodeBucketPx = 32;
const int _minDecodePx = 64;
const int _maxDecodePx = 1440;

/// Ширина в физических пикселях, до которой нужно декодировать картинку.
int okiDecodeWidthPx(double logicalWidth, double dpr) {
  final px = logicalWidth * dpr;
  if (!px.isFinite || px <= 0) return 512;
  final quantized = (px / _decodeBucketPx).ceil() * _decodeBucketPx;
  return quantized.clamp(_minDecodePx, _maxDecodePx).toInt();
}

/// Относительный путь `/uploads/...` → абсолютный URL сайта.
String okiResolveImageUrl(String raw) {
  if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
  if (raw.startsWith('/')) {
    final origin = AppConfig.siteUrl;
    return origin.isEmpty ? raw : '$origin$raw';
  }
  return raw;
}

/// Приватные вложения чатов (`/api/...`) требуют Bearer-токен; публичные
/// картинки грузятся без заголовка.
Map<String, String>? okiImageHeadersFor(String resolvedUrl, String? token) {
  if (token == null || token.isEmpty) return null;
  final isApiFile = Uri.tryParse(resolvedUrl)?.path.startsWith('/api/') ?? false;
  return isApiFile ? {'Authorization': 'Bearer $token'} : null;
}

/// Провайдер сетевой картинки с декодированием под ширину [widthPx].
/// Тот же ключ используется для предзагрузки на сплэше, поэтому картинки
/// попадают в ImageCache и после сплэша показываются сразу.
ResizeImage? okiNetworkImageProvider(
  String? rawUrl, {
  required int widthPx,
  Map<String, String>? headers,
}) {
  if (rawUrl == null || rawUrl.isEmpty) return null;
  return ResizeImage(
    NetworkImage(okiResolveImageUrl(rawUrl), headers: headers),
    width: widthPx,
    policy: ResizeImagePolicy.fit,
  );
}

/// Дожидается декодирования провайдера и кладёт результат в ImageCache.
/// Никогда не бросает исключение (ошибка сети просто завершает ожидание).
Future<void> okiPrecacheImageProvider(ImageProvider provider) {
  final completer = Completer<void>();
  try {
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void done() {
      if (!completer.isCompleted) completer.complete();
      stream.removeListener(listener);
    }

    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) => done(),
      onError: (Object error, StackTrace? stackTrace) => done(),
    );
    stream.addListener(listener);
  } catch (_) {
    if (!completer.isCompleted) completer.complete();
  }
  return completer.future;
}
