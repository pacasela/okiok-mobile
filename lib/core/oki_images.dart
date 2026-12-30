import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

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

/// Стабильное имя файла для дискового кэша публичной картинки.
String okiImageCacheFileName(String url) {
  final bytes = utf8.encode(url);
  var hash = 0x811c9dc5;
  for (final b in bytes) {
    hash ^= b;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return '${bytes.length}_${hash.toRadixString(16).padLeft(8, '0')}.img';
}

/// Провайдер изображения с дисковым кэшем для публичных картинок.
///
/// Раньше при каждом холодном старте приложения все картинки скачивались
/// заново (Flutter ImageCache живёт только в памяти). Теперь успешно
/// загруженные публичные файлы (`/uploads/...`) сохраняются в cache-dir
/// приложения и переиспользуются между запусками. Приватные `/api/...`
/// (вложения чатов) на диск не пишутся — только память и сеть с Bearer.
@immutable
class OkiDiskImage extends ImageProvider<OkiDiskImage> {
  const OkiDiskImage(this.url, {this.scale = 1.0, this.headers});

  final String url;
  final double scale;
  final Map<String, String>? headers;

  bool get _cacheable {
    final path = Uri.tryParse(url)?.path ?? '';
    return path.startsWith('/uploads/') || path.startsWith('/static/');
  }

  String get _headerKey {
    final h = headers;
    if (h == null || h.isEmpty) return '';
    final keys = h.keys.toList()..sort();
    return keys.map((k) => '$k=${h[k]}').join('&');
  }

  @override
  Future<OkiDiskImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<OkiDiskImage>(this);

  @override
  ImageStreamCompleter loadImage(OkiDiskImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () sync* {
        yield ErrorDescription('URL: ${key.url}');
      },
    );
  }

  Future<ui.Codec> _loadAsync(OkiDiskImage key, ImageDecoderCallback decode) async {
    final bytes = await _bytesFor(key);
    if (bytes.isEmpty) {
      throw Exception('Пустой ответ изображения: ${key.url}');
    }
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (_) {
      // Битый файл в кэше — удаляем, чтобы следующий запуск скачал заново.
      if (key._cacheable) unawaited(_deleteCached(key.url));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is OkiDiskImage &&
      other.url == url &&
      other.scale == scale &&
      other._headerKey == _headerKey;

  @override
  int get hashCode => Object.hash(url, scale, _headerKey);

  @override
  String toString() => 'OkiDiskImage("$url", scale: $scale)';
}

const Duration _imageNetworkTimeout = Duration(seconds: 18);
const String _cacheDirName = 'okiok_images';
const int _maxCachedFiles = 400;
const int _pruneToFiles = 300;

Future<Directory?>? _cacheDirFuture;
final Map<String, Future<Uint8List>> _inFlight = {};

Future<Directory?> _cacheDir() {
  return _cacheDirFuture ??= () async {
    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory('${tmp.path}${Platform.pathSeparator}$_cacheDirName');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      // В unit-тестах плагин path_provider недоступен — работаем без диска.
      return null;
    }
  }();
}

Future<Uint8List?> _readCached(String url) async {
  try {
    final dir = await _cacheDir();
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}${okiImageCacheFileName(url)}');
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

Future<void> _writeCached(String url, Uint8List bytes) async {
  try {
    final dir = await _cacheDir();
    if (dir == null) return;
    final suffix = okiImageCacheFileName(url);
    final tmp = File('${dir.path}${Platform.pathSeparator}$suffix.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    final dest = File('${dir.path}${Platform.pathSeparator}$suffix');
    try {
      await tmp.rename(dest.path);
    } catch (_) {
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
    }
    unawaited(_pruneCache(dir));
  } catch (_) {
    // Кэш — не критичная часть: при ошибке просто грузим из сети.
  }
}

Future<void> _deleteCached(String url) async {
  try {
    final dir = await _cacheDir();
    if (dir == null) return;
    final file = File('${dir.path}${Platform.pathSeparator}${okiImageCacheFileName(url)}');
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

Future<void> _pruneCache(Directory dir) async {
  try {
    final files = await dir.list().where((e) => e is File && e.path.endsWith('.img')).cast<File>().toList();
    if (files.length <= _maxCachedFiles) return;
    final stats = <(File, DateTime)>[];
    for (final f in files) {
      try {
        stats.add((f, (await f.stat()).modified));
      } catch (_) {}
    }
    stats.sort((a, b) => a.$2.compareTo(b.$2));
    final removeCount = stats.length - _pruneToFiles;
    for (var i = 0; i < removeCount && i < stats.length; i++) {
      try {
        await stats[i].$1.delete();
      } catch (_) {}
    }
  } catch (_) {}
}

Future<Uint8List> _bytesFor(OkiDiskImage key) async {
  if (key._cacheable) {
    final cached = await _readCached(key.url);
    if (cached != null) return cached;
  }
  // Дедупликация одновременных запросов одной картинки (например, прекеш
  // на сплэше + виджет на главной).
  final dedupeKey = '${key.url}\n${key._headerKey}';
  final existing = _inFlight[dedupeKey];
  if (existing != null) return existing;
  final fut = _fetch(key);
  _inFlight[dedupeKey] = fut;
  try {
    return await fut;
  } finally {
    _inFlight.remove(dedupeKey);
  }
}

Future<Uint8List> _fetch(OkiDiskImage key) async {
  final response = await http
      .get(Uri.parse(key.url), headers: key.headers)
      .timeout(_imageNetworkTimeout);
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw Exception('HTTP ${response.statusCode}: ${key.url}');
  }
  final bytes = response.bodyBytes;
  if (bytes.isNotEmpty && key._cacheable) {
    unawaited(_writeCached(key.url, bytes));
  }
  return bytes;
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
    OkiDiskImage(okiResolveImageUrl(rawUrl), headers: headers),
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
