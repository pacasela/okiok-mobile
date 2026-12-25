// Анимационные варианты OkiOk.
//
// Реестр расширяемый: чтобы добавить новый вариант анимации вкладок или
// реакции, достаточно дописать значение в enum, подпись и рендер в
// `lib/widgets/oki_motion.dart`. Выбор пользователя хранится в
// `AppState` и переключается в меню профиля («Анимации»).

/// Стиль анимации переключения вкладок / сегментированных панелей.
enum OkiTabMotionVariant { pill, morph, underline, bounce }

extension OkiTabMotionVariantX on OkiTabMotionVariant {
  String get id => name;

  String get label => switch (this) {
    OkiTabMotionVariant.pill => 'Скользящая пилюля',
    OkiTabMotionVariant.morph => 'Морфинг вкладок',
    OkiTabMotionVariant.underline => 'Подчёркивание',
    OkiTabMotionVariant.bounce => 'Пружинный отскок',
  };

  String get description => switch (this) {
    OkiTabMotionVariant.pill => 'Индикатор плавно скользит между вкладками',
    OkiTabMotionVariant.morph => 'Активная вкладка раскрывается с иконкой и текстом',
    OkiTabMotionVariant.underline => 'Тонкая полоса под активной вкладкой',
    OkiTabMotionVariant.bounce => 'Индикатор доскакивает с упругим перелётом',
  };

  static OkiTabMotionVariant fromId(String? id) {
    for (final variant in OkiTabMotionVariant.values) {
      if (variant.id == id) return variant;
    }
    return OkiTabMotionVariant.morph;
  }
}

/// Стиль анимации реакции «Нравится».
enum OkiLikeMotionVariant { heartPop, burst, confetti, bounce }

extension OkiLikeMotionVariantX on OkiLikeMotionVariant {
  String get id => name;

  String get label => switch (this) {
    OkiLikeMotionVariant.heartPop => 'Пружинный поп',
    OkiLikeMotionVariant.burst => 'Вспышка частиц',
    OkiLikeMotionVariant.confetti => 'Конфетти',
    OkiLikeMotionVariant.bounce => 'Мягкий отскок',
  };

  String get description => switch (this) {
    OkiLikeMotionVariant.heartPop => 'Сжатие, рывок вверх и лёгкое покачивание',
    OkiLikeMotionVariant.burst => 'Иконка и радиальные искры вокруг',
    OkiLikeMotionVariant.confetti => 'Разлетающиеся цветные частицы',
    OkiLikeMotionVariant.bounce => 'Короткий упругий масштаб без частиц',
  };

  static OkiLikeMotionVariant fromId(String? id) {
    for (final variant in OkiLikeMotionVariant.values) {
      if (variant.id == id) return variant;
    }
    return OkiLikeMotionVariant.heartPop;
  }
}
