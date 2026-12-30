import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/core/oki_images.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/widgets/common.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('okiDecodeWidthPx: квантование под 32px, границы и DPR', () {
    expect(okiDecodeWidthPx(100, 3), 320); // 300 → 320
    expect(okiDecodeWidthPx(160, 2.75), 448); // 440 → 448
    expect(okiDecodeWidthPx(1, 1), 64);
    expect(okiDecodeWidthPx(4000, 3), 1440);
    expect(okiDecodeWidthPx(0, 3), 512);
    expect(okiDecodeWidthPx(double.nan, 3), 512);
  });

  testWidgets('OkiImage декодирует картинку под ширину виджета (ResizeImage)', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: AppState(),
        child: MaterialApp(
          home: Center(
            child: SizedBox(
              width: 100,
              height: 80,
              child: OkiImage(url: 'https://example.test/photo.jpg'),
            ),
          ),
        ),
      ),
    );
    final img = tester.widget<Image>(find.byType(Image));
    expect(img.image, isA<ResizeImage>());
    final resize = img.image as ResizeImage;
    expect(resize.width, okiDecodeWidthPx(100, 3));
    expect(resize.policy, ResizeImagePolicy.fit);
    expect(resize.imageProvider, isA<NetworkImage>());
    // Пока картинка не загрузилась, нет анимированного спиннера.
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
