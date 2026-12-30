import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:okiok_mobile/core/motion.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/theme/app_theme.dart';
import 'package:okiok_mobile/theme/tokens.dart';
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
    expect(OkiTabMotionVariantX.fromId('неизвестно'), OkiTabMotionVariant.bounce);
    expect(OkiTabMotionVariantX.fromId(null), OkiTabMotionVariant.bounce);
    expect(OkiLikeMotionVariantX.fromId('confetti'), OkiLikeMotionVariant.confetti);
    expect(OkiLikeMotionVariantX.fromId('неизвестно'), OkiLikeMotionVariant.bounce);
    expect(OkiLikeMotionVariantX.fromId(null), OkiLikeMotionVariant.bounce);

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

  test('анимации фиксированы: пружинный отскок и мягкий отскок, старая настройка игнорируется', () async {
    // Даже если в SharedPreferences остались старые значения от прежней
    // настройки «Анимации», приложение использует фиксированные варианты.
    SharedPreferences.setMockInitialValues({
      'okiok_tab_motion': 'morph',
      'okiok_like_motion': 'confetti',
    });
    final state = AppState();
    await state.init();
    expect(state.tabMotion, OkiTabMotionVariant.bounce);
    expect(state.likeMotion, OkiLikeMotionVariant.bounce);
  });
}
