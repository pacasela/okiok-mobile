import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge-to-edge: приложение рисует под прозрачным статус-баром, фон берётся
  // из шапки/экрана, а не из системной серой подложки.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(okiSystemUiOverlayStyle(dark: true));
  runApp(
    ChangeNotifierProvider<AppState>(
      create: (_) {
        final state = AppState();
        // Инициализация идёт параллельно: до её завершения `OkiApp`
        // показывает полноэкранный лоадер (`initialized == false`).
        state.init();
        return state;
      },
      child: const OkiApp(),
    ),
  );
}
