import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'common.dart';

const _ink = Color(0xFF080B12);
const _ink900 = Color(0xFF111722);
const _cream = Color(0xFFFFF8E7);
const _cream70 = Color(0xB3FFF8E7);
const _cream50 = Color(0x80FFF8E7);
const _gold = Color(0xFFE8B84B);

/// Встроенный вертикальный плеер шопса.
///
/// Один экземпляр владеет одним [VideoPlayerController]: автозапуск,
/// зацикливание, звук по умолчанию выключен, пауза по тапу, прогресс и
/// аккуратная заглушка с повтором при ошибке. Контроллер освобождается
/// при смене URL/слайда и в [dispose].
class ShopVideoPlayer extends StatefulWidget {
  const ShopVideoPlayer({super.key, required this.url, this.posterUrl});

  /// Абсолютный адрес ролика. Пустая строка или невалидный URL показывают
  /// заглушку без обращения к сети.
  final String url;

  /// Обложка шопса: показывается, пока видео грузится, и под заглушкой ошибки.
  final String? posterUrl;

  @override
  State<ShopVideoPlayer> createState() => _ShopVideoPlayerState();
}

class _ShopVideoPlayerState extends State<ShopVideoPlayer> {
  VideoPlayerController? _controller;
  int _generation = 0;
  bool _muted = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(covariant ShopVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _failed = false;
      _open();
    }
  }

  @override
  void dispose() {
    // Инвалидируем незавершённую инициализацию: её результат не должен
    // трогать setState после освобождения.
    _generation++;
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  Uri? get _uri {
    final raw = widget.url.trim();
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  Future<void> _open() async {
    final generation = ++_generation;
    final previous = _controller;
    _controller = null;
    if (previous != null) unawaited(previous.dispose());

    final uri = _uri;
    if (uri == null) {
      if (!mounted) return;
      setState(() => _failed = true);
      return;
    }

    final controller = VideoPlayerController.networkUrl(uri);
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted || generation != _generation) {
        unawaited(controller.dispose());
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(_muted ? 0 : 1);
      await controller.play();
      if (!mounted || generation != _generation) return;
      setState(() => _failed = false);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    _open();
  }

  void _toggleMute(VideoPlayerController controller) {
    setState(() => _muted = !_muted);
    unawaited(controller.setVolume(_muted ? 0 : 1));
  }

  void _togglePlayback(VideoPlayerController controller) {
    if (controller.value.isPlaying) {
      unawaited(controller.pause());
    } else {
      unawaited(controller.play());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_failed || controller == null) {
      return _VideoPlaceholder(
        posterUrl: widget.posterUrl,
        title: 'Видео недоступно',
        subtitle: _uri == null
            ? 'У шопса нет рабочей ссылки на ролик.'
            : 'Не удалось загрузить ролик. Проверьте соединение.',
        onRetry: _uri == null ? null : _retry,
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        if (value.hasError) {
          return _VideoPlaceholder(
            posterUrl: widget.posterUrl,
            title: 'Видео недоступно',
            subtitle: 'Не удалось загрузить ролик. Проверьте соединение.',
            onRetry: _retry,
          );
        }
        if (!value.isInitialized) {
          return _VideoLoading(posterUrl: widget.posterUrl);
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            _video(controller, value),
            if (value.isBuffering)
              const IgnorePointer(
                child: Center(
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: _gold),
                  ),
                ),
              ),
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _togglePlayback(controller),
              ),
            ),
            if (!value.isPlaying)
              const IgnorePointer(
                child: Center(
                  child: _RoundBadge(
                    icon: Icons.play_arrow_rounded,
                    semantic: 'Продолжить',
                  ),
                ),
              ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 64,
              right: 12,
              child: _RoundBadge(
                icon: _muted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                semantic: _muted ? 'Включить звук' : 'Выключить звук',
                onTap: () => _toggleMute(controller),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom,
              child: _ProgressBar(
                value: value,
                onSeek: (position) => unawaited(controller.seekTo(position)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _video(VideoPlayerController controller, VideoPlayerValue value) {
    final size = value.size;
    if (size.width <= 0 || size.height <= 0) {
      return const ColoredBox(color: _ink900);
    }
    // Вертикальный шопс заполняет экран без искажений: масштабируем кадр
    // по принципу cover и обрезаем лишнее.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        alignment: Alignment.center,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.onSeek});

  final VideoPlayerValue value;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final total = value.duration.inMilliseconds;
    final progress = total <= 0
        ? 0.0
        : (value.position.inMilliseconds / total).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        void seekTo(double dx) {
          if (total <= 0 || constraints.maxWidth <= 0) return;
          final ratio = (dx / constraints.maxWidth).clamp(0.0, 1.0);
          onSeek(Duration(milliseconds: (total * ratio).round()));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => seekTo(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => seekTo(d.localPosition.dx),
          child: SizedBox(
            height: 18,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(height: 3, color: Colors.white24),
                FractionallySizedBox(
                  widthFactor: progress,
                  child: Container(height: 3, color: _gold),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _VideoLoading extends StatelessWidget {
  const _VideoLoading({this.posterUrl});

  final String? posterUrl;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _Poster(url: posterUrl),
        const Center(
          child: SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: _gold),
          ),
        ),
      ],
    );
  }
}

class _VideoPlaceholder extends StatelessWidget {
  const _VideoPlaceholder({
    required this.title,
    required this.subtitle,
    this.posterUrl,
    this.onRetry,
  });

  final String title;
  final String subtitle;
  final String? posterUrl;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _Poster(url: posterUrl),
        ColoredBox(color: const Color(0xB3000000)),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.videocam_off_rounded,
                      size: 26,
                      color: _cream70,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _cream,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: _cream50,
                    ),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: onRetry,
                      style: FilledButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: _ink,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Повторить'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final value = url;
    if (value == null || value.isEmpty) {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1B2333), Color(0xFF0B1019)],
          ),
        ),
      );
    }
    return OkiImage(
      url: value,
      fallbackColor: _ink900,
      icon: Icons.storefront_rounded,
      iconSize: 44,
    );
  }
}

class _RoundBadge extends StatelessWidget {
  const _RoundBadge({required this.icon, required this.semantic, this.onTap});

  final IconData icon;
  final String semantic;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = SizedBox(
      width: 40,
      height: 40,
      child: Icon(icon, size: 21, color: _cream, semanticLabel: semantic),
    );
    if (onTap == null) {
      return Container(
        decoration: const BoxDecoration(
          color: Color(0x66000000),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: badge,
      );
    }
    return Material(
      color: const Color(0x66000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: badge),
    );
  }
}
