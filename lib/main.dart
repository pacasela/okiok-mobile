import 'dart:async';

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

  final state = AppState();
  // Инициализация и загрузка главной стартуют ДО первого кадра — сетевые
  // запросы уходят параллельно показу сплэша, а не после него. Сплэш
  // закрывается, когда первая загрузка главной уже завершена.
  unawaited(state.init());

  runApp(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const OkiApp(),
    ),
  );
}
