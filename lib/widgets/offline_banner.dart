import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/tokens.dart';

/// Полоса «Нет подключения к интернету» под шапкой/подзаголовком.
///
/// Появляется, когда [ApiClient] зафиксировал сетевую ошибку (нет сети,
/// таймаут, обрыв), и исчезает после первого успешного ответа сервера.
/// Пока полоса видна, раз в 5 секунд сама пробует лёгкий `GET /settings`;
/// кнопка «Повторить» запускает проверку сразу.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({super.key});

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  static const Duration retryEvery = Duration(seconds: 5);

  Timer? _retryTimer;
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (!identical(state, _state)) {
      _state?.removeListener(_onState);
      _state = state..addListener(_onState);
      _syncTimer();
    }
  }

  void _onState() => _syncTimer();

  void _syncTimer() {
    final offline = _state?.networkOffline ?? false;
    if (offline) {
      _retryTimer ??= Timer.periodic(retryEvery, (_) {
        final state = _state;
        if (state != null && !state.retryingConnection) unawaited(state.retryConnection());
      });
    } else {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _state?.removeListener(_onState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offline = context.select<AppState, bool>((s) => s.networkOffline);
    if (!offline) return const SizedBox.shrink();
    final retrying = context.select<AppState, bool>((s) => s.retryingConnection);
    final c = context.oki;

    return Material(
      color: c.warningBg,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.warning.withValues(alpha: 0.25))),
        ),
        child: Row(
          children: [
            Icon(Icons.wifi_off_rounded, size: 16, color: c.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Нет подключения к интернету',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.warning),
              ),
            ),
            if (retrying)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: c.warning),
                ),
              )
            else
              TextButton(
                onPressed: () => context.read<AppState>().retryConnection(),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: c.warning,
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                child: const Text('Повторить'),
              ),
          ],
        ),
      ),
    );
  }
}
