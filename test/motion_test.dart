import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/motion.dart';
import 'package:okiok_mobile/data/api_client.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
import 'package:okiok_mobile/widgets/header.dart';
import 'package:okiok_mobile/widgets/oki_motion.dart';

const _tabs = [
  OkiMotionTab('foryou', 'Для вас', icon: Icons.play_arrow_rounded),
  OkiMotionTab('following', 'Подписки', icon: Icons.people_rounded),
];

void _setSize(WidgetTester tester, [double width = 320]) {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _wrap(Widget child, {AppState? state}) => ChangeNotifierProvider<AppState>.value(
      value: state ?? AppState(),
      child: MaterialApp(
        theme: buildOkiTheme(ThemeVariant.light),
        home: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('реестр анимаций: известные id и безопасные значения по умолчанию', () {
    expect(OkiTabMotionVariantX.fromId('bounce'), OkiTabMotionVariant.bounce);
    expect(OkiTabMotionVariantX.fromId('неизвестно'), OkiTabMotionVariant.morph);
    expect(OkiTabMotionVariantX.fromId(null), OkiTabMotionVariant.morph);
    expect(OkiLikeMotionVariantX.fromId('confetti'), OkiLikeMotionVariant.confetti);
    expect(OkiLikeMotionVariantX.fromId('неизвестно'), OkiLikeMotionVariant.heartPop);
    expect(OkiLikeMotionVariantX.fromId(null), OkiLikeMotionVariant.heartPop);

    for (final variant in OkiTabMotionVariant.values) {
      expect(variant.label, isNotEmpty);
      expect(variant.description, isNotEmpty);
      expect(OkiTabMotionVariantX.fromId(variant.id), variant);
    }
    for (final variant in OkiLikeMotionVariant.values) {
      expect(variant.label, isNotEmpty);
      expect(variant.description, isNotEmpty);
      expect(OkiLikeMotionVariantX.fromId(variant.id), variant);
    }
  });

  for (final variant in OkiTabMotionVariant.values) {
    testWidgets('320px: вкладки «${variant.label}» переключаются без переполнения', (tester) async {
      _setSize(tester);
      var selected = 'foryou';
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 320,
              child: OkiSegmentedTabs(
                tabs: _tabs,
                value: selected,
                onChanged: (v) => setState(() => selected = v),
                variant: variant,
                compact: true,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      if (variant == OkiTabMotionVariant.morph) {
        // Морфинг-вкладка в неактивном состоянии показывает только иконку.
        await tester.tap(find.byIcon(Icons.people_rounded));
      } else {
        await tester.tap(find.text('Подписки'));
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(selected, 'following');
      expect(tester.takeException(), isNull);
    });
  }

  for (final variant in OkiLikeMotionVariant.values) {
    testWidgets('320px: реакция «${variant.label}» запускается на лайке без переполнения', (tester) async {
      _setSize(tester);
      final liked = ValueNotifier<bool>(false);
      await tester.pumpWidget(
        _wrap(
          ValueListenableBuilder<bool>(
            valueListenable: liked,
            builder: (context, value, _) => SizedBox(
              width: 320,
              child: OkiLikeReaction(
                liked: value,
                variant: variant,
                child: const Icon(Icons.favorite_border_rounded, size: 24),
              ),
            ),
          ),
        ),
      );
      liked.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('меню «Анимации»: варианты выбираются и сохраняются', (tester) async {
    _setSize(tester);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(
      api: ApiClient(
        baseUrl: 'https://cms.example.test/api',
        client: MockClient((request) async => http.Response.bytes(
              utf8.encode(jsonEncode({})),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      ),
    );
    await state.init();

    await tester.pumpWidget(_wrap(const SizedBox.shrink(key: Key('motion-host')), state: state));
    unawaited(showMotionSheet(tester.element(find.byKey(const Key('motion-host')))));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Анимации'), findsWidgets);
    expect(find.text('Предпросмотр'), findsOneWidget);
    expect(find.text('Анимация вкладок'), findsOneWidget);
    expect(find.text('Реакция «Нравится»'), findsOneWidget);

    await tester.tap(find.text('Пружинный отскок').first);
    await tester.pumpAndSettle();
    expect(state.tabMotion, OkiTabMotionVariant.bounce);

    await tester.ensureVisible(find.text('Конфетти').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Конфетти').first);
    await tester.pumpAndSettle();
    expect(state.likeMotion, OkiLikeMotionVariant.confetti);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('okiok_tab_motion'), 'bounce');
    expect(prefs.getString('okiok_like_motion'), 'confetti');
    Navigator.of(tester.element(find.byKey(const Key('motion-host')))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
