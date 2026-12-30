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
}
