import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/product_model.dart';
import 'package:foodapp_user/widgets/restaurant_menu_components.dart';

void main() {
  testWidgets('Store menu mirrors the photo and keeps actions in their group', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final product = ProductModel(
      id: 'dish',
      businessId: 'branch',
      categoryId: 'menu',
      name: 'بيتزا خضار',
      description: 'عجينة طازجة وخضار مشوية',
      imageUrl: '',
      price: 4000,
      createdAt: DateTime.utc(2026),
    );
    var added = 0;
    var opened = 0;
    var offers = 0;
    var removed = 0;
    for (final (width, direction) in [
      (320.0, TextDirection.rtl),
      (390.0, TextDirection.ltr),
      (430.0, TextDirection.rtl),
      (600.0, TextDirection.ltr),
      (768.0, TextDirection.rtl),
      (820.0, TextDirection.ltr),
      (1024.0, TextDirection.rtl),
      (1366.0, TextDirection.ltr),
    ]) {
      await tester.binding.setSurfaceSize(Size(width, 640));
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(13),
                  child: RestaurantMenuTile(
                    product: product,
                    detailsFirst: true,
                    showOfferCondition: true,
                    available: true,
                    offerBadge: GestureDetector(
                      onTap: () => offers++,
                      child: const Text('عرض'),
                    ),
                    onDetails: () => opened++,
                    onAdd: () => added++,
                    onRemove: () => removed++,
                    quantity: 2,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final photo = tester.getRect(find.byType(RestaurantProductPhoto));
      final name = tester.getRect(find.text(product.name));
      if (direction == TextDirection.rtl) {
        expect(name.left, greaterThan(photo.right));
      } else {
        expect(name.right, lessThan(photo.left));
      }
      expect(photo.width, photo.height);
      expect(photo.width, greaterThanOrEqualTo(width == 320 ? 110 : 130));
      final nameStyle = tester.widget<Text>(find.text(product.name)).style!;
      expect(nameStyle.fontWeight, FontWeight.w800);
      expect(nameStyle.fontSize, greaterThanOrEqualTo(19));
      expect(photo.contains(tester.getCenter(find.text('عرض'))), isFalse);
      expect(tester.getCenter(find.text('عرض')).dy, greaterThan(name.bottom));
      expect(
        photo.contains(tester.getCenter(find.byIcon(Icons.remove_rounded))),
        isTrue,
      );
      expect(
        photo.contains(tester.getCenter(find.byIcon(Icons.add_rounded))),
        isTrue,
      );
    }
    await tester.tap(find.text(product.name));
    await tester.tap(find.text('عرض'));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.tap(find.byIcon(Icons.remove_rounded));
    expect((opened, offers, added, removed), (1, 1, 1, 1));
  });

  testWidgets('Menu rows align and reflow using the available pane width', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tiles = List.generate(4, (index) => ValueKey('dish-$index'));
    for (final direction in TextDirection.values) {
      for (final (width, columns) in [
        (320.0, 1),
        (390.0, 1),
        (430.0, 1),
        (600.0, 2),
        (768.0, 2),
        (820.0, 2),
        (1024.0, 2),
        (1366.0, 3),
        (1440.0, 3),
      ]) {
        await tester.binding.setSurfaceSize(Size(width, 850));
        await tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: RestaurantMenuFrame(
              child: RestaurantMenuRows(
                itemCount: tiles.length,
                itemBuilder:
                    (context, index) => SizedBox(
                      key: tiles[index],
                      height: index == 0 ? 92 : 48,
                    ),
              ),
            ),
          ),
        );
        final boxes =
            tiles.map((key) => tester.getRect(find.byKey(key))).toList();
        expect(boxes.first.width, greaterThanOrEqualTo(265));
        expect(boxes.first.width, lessThan(510));
        for (var index = 1; index < columns; index++) {
          expect(boxes[index].top, boxes.first.top);
          if (direction == TextDirection.rtl) {
            expect(boxes[index].right, lessThan(boxes[index - 1].left));
          } else {
            expect(boxes[index].left, greaterThan(boxes[index - 1].right));
          }
        }
        expect(boxes[columns].top, greaterThan(boxes.first.bottom));
        expect(boxes[columns].left, boxes.first.left);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('A lone dish stays compact at the start of a wide section', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const key = ValueKey('single-dish');
    for (final width in [390.0, 820.0, 1024.0, 1366.0]) {
      await tester.binding.setSurfaceSize(Size(width, 700));
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: RestaurantMenuFrame(
              child: RestaurantMenuRows(
                itemCount: 1,
                itemBuilder: (_, _) => const SizedBox(key: key, height: 140),
              ),
            ),
          ),
        );
        final tile = tester.getRect(find.byKey(key));
        final pane = tester.getRect(find.byType(RestaurantMenuRows));
        expect(tile.width, width == 390 ? pane.width : 320);
        if (direction == TextDirection.rtl) {
          expect(tile.right, pane.right);
        } else {
          expect(tile.left, pane.left);
        }
      }
    }
  });
}
