import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/pages/static_page.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Контакты в приложении берутся из настроек сайта, а не из заглушек', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => http.Response('{}', 404)),
    );
    final state = AppState(api: api);
    state.settings = SiteSettings.fromJson({
      'site_name': 'OkiOk',
      'contact_name': 'ИП Иванов Иван Иванович',
      'contact_inn': '123456789012',
      'contact_email': 'help@okiok.ru',
      'contact_phone': '+7 999 123-45-67',
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: const StaticPage(path: '/contacts'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('ИП Иванов Иван Иванович\nИНН: 123456789012'), findsOneWidget);
    expect(find.text('+7 999 123-45-67'), findsOneWidget);
    expect(find.text('help@okiok.ru'), findsOneWidget);
    expect(find.textContaining('help@okiok.ru'), findsWidgets);
    expect(find.textContaining('example.com'), findsNothing);
    expect(find.textContaining('000-00-00'), findsNothing);
  });

  testWidgets('Контакты: заглушка телефона +7 800 000-00-00 не показывается', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = ApiClient(
      baseUrl: 'https://cms.example.test/api',
      client: MockClient((request) async => http.Response('{}', 404)),
    );
    final state = AppState(api: api);
    state.settings = SiteSettings.fromJson({
      'contact_name': 'ИП Иванов Иван Иванович',
      'contact_inn': '123456789012',
      'contact_phone': '+7 800 000-00-00',
      'contact_email': 'help@okiok.ru',
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: buildOkiTheme(ThemeVariant.light),
          home: const StaticPage(path: '/contacts'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('+7 800 000-00-00'), findsNothing);
    expect(find.text('Телефон'), findsNothing);
    expect(find.text('help@okiok.ru'), findsOneWidget);
  });
}
