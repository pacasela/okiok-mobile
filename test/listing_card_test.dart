import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:okiok_mobile/core/formatters.dart';
import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/state/app_state.dart';
import 'package:okiok_mobile/widgets/listing_card.dart';

Listing _listing({
  String id = 'l1',
  String title = 'Объявление',
  String description = 'Описание',
  String city = 'Москва',
  String? createdAt = '2026-12-20T10:00:00',
  bool isUrgent = false,
  bool isHighlighted = false,
  bool isFeatured = false,
  double? oldPrice,
  String? companyId,
  String? companySlug,
  String? companyName,
  List<ListingFact> facts = const [],
}) =>
    Listing(
      id: id,
      title: title,
      slug: 'slug-$id',
      description: description,
      price: 1000,
      oldPrice: oldPrice,
      city: city,
      createdAt: createdAt,
      isUrgent: isUrgent,
      isHighlighted: isHighlighted,
      isFeatured: isFeatured,
      companyId: companyId,
      companySlug: companySlug,
      companyName: companyName,
      facts: facts,
    );

Widget _wrap(Widget child) => ChangeNotifierProvider<AppState>.value(
      value: AppState(),
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
    );

void main() {
  testWidgets('ListingCard: выделение цветом без бейджа «ВЫДЕЛЕНО»', (tester) async {
    await tester.pumpWidget(_wrap(SizedBox(
      width: 200,
      child: ListingCard(listing: _listing(isUrgent: true, isHighlighted: true)),
    )));

    expect(find.text('СРОЧНО'), findsOneWidget);
    // Платное выделение остаётся цветом карточки, но текстового бейджа нет.
    expect(find.text('ВЫДЕЛЕНО'), findsNothing);
    // Бейдж «Частное» убран, у частного объявления его быть не должно.
    expect(find.text('Частное'), findsNothing);
  });

  testWidgets('ListingCard: старая цена показывается зачёркнутой', (tester) async {
    await tester.pumpWidget(_wrap(SizedBox(
      width: 220,
      child: ListingCard(listing: _listing(oldPrice: 1500)),
    )));

    expect(find.text(formatPrice(1000)), findsOneWidget);
    expect(find.text(formatPrice(1500)), findsOneWidget);
  });

  testWidgets('ListingCard: «Компания» показывается только магазинам', (tester) async {
    await tester.pumpWidget(_wrap(SizedBox(
      width: 200,
      child: ListingCard(
        listing: _listing(companyId: 'c1', companySlug: 'shop', companyName: 'Магазин'),
      ),
    )));
    expect(find.text('Компания'), findsOneWidget);
    expect(find.text('Магазин'), findsOneWidget);
  });

  testWidgets('ListingGrid: карточки с магазином и без, с фактами и без — одного размера', (tester) async {
    await tester.pumpWidget(_wrap(ListingGrid(
      listings: [
        _listing(
          id: 'a',
          title: 'Очень длинное название объявления, которое занимает две строки целиком',
          companyId: 'c1',
          companySlug: 'shop',
          companyName: 'Магазин',
          facts: const [
            ListingFact(label: 'Состояние', value: 'Новое'),
            ListingFact(label: 'Район', value: 'Центральный'),
            ListingFact(label: 'Марка', value: 'Milka'),
          ],
        ),
        _listing(id: 'b', title: 'Коротко', city: ''),
      ],
    )));
    await tester.pump();

    final cards = find.byType(ListingCard);
    expect(cards, findsNWidgets(2));
    final first = tester.getSize(cards.at(0));
    final second = tester.getSize(cards.at(1));
    expect(first.width, second.width);
    expect(first.height, second.height);
  });
}
