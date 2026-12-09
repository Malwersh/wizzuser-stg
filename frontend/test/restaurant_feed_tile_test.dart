import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/widgets/discovery/restaurant_feed_tile.dart';

void main() {
  testWidgets(
    'full-width restaurant photo preserves RTL hierarchy and separate favorite action',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opened = 0, saved = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: RestaurantFeedTile(
                name: 'فروج المدينة',
                photo: const ColoredBox(
                  key: ValueKey('photo'),
                  color: Colors.grey,
                ),
                favorite: IconButton(
                  onPressed: () => saved++,
                  icon: const Icon(Icons.favorite_border),
                ),
                status: const Text('مشغول'),
                rating: '٢٫٥',
                metadata: const Text('مطعم'),
                arrival: const Text('٢٤-٢٩ د'),
                delivery: const Text('١٬٥٠٠ د.ع'),
                onTap: () => opened++,
              ),
            ),
          ),
        ),
      );
      final photo = tester.getSize(find.byKey(const ValueKey('photo')));
      expect(photo.width, 280);
      expect(photo.width / photo.height, closeTo(1.55, 0.01));
      expect(
        tester.getTopLeft(find.text('فروج المدينة')).dy,
        greaterThan(photo.height),
      );
      final photoBounds = tester.getRect(find.byKey(const ValueKey('photo')));
      final favoriteBounds = tester.getRect(find.byIcon(Icons.favorite_border));
      expect(photoBounds.contains(favoriteBounds.center), isTrue);
      expect(favoriteBounds.center.dx, lessThan(photoBounds.center.dx));
      expect(find.text('٢٫٥'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('مطعم')).dy,
        greaterThan(tester.getTopLeft(find.text('فروج المدينة')).dy),
      );
      final name = tester.getRect(find.text('فروج المدينة'));
      final rating = tester.getRect(find.text('٢٫٥'));
      final status = tester.getRect(find.text('مشغول'));
      final fee = tester.getRect(find.text('١٬٥٠٠ د.ع'));
      final arrival = tester.getRect(find.text('٢٤-٢٩ د'));
      final star = tester.getRect(find.byIcon(Icons.star_rounded));
      final ratingGroup = rating.expandToInclude(star);
      expect(arrival.center.dy, closeTo(fee.center.dy, 2));
      expect(
        arrival.center.dx - fee.center.dx,
        closeTo(fee.center.dx - ratingGroup.center.dx, 1),
      );
      expect(find.byType(VerticalDivider), findsNWidgets(2));
      expect(status.center.dy, closeTo(name.center.dy, 2));
      expect(status.center.dx, lessThan(name.center.dx));
      expect(rating.center.dy, closeTo(fee.center.dy, 2));
      expect(rating.center.dy, greaterThan(name.center.dy));
      await tester.tap(find.byIcon(Icons.favorite_border));
      expect(saved, 1);
      expect(opened, 0);
      await tester.tap(find.text('فروج المدينة'));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('horizontal card leaves space before the next section', (
    tester,
  ) async {
    const metrics = ValueKey('metrics');
    const nextSection = ValueKey('next section');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 228,
                child: RestaurantFeedTile(
                  compact: true,
                  name: 'فروج المدينة',
                  photo: ColoredBox(color: Colors.grey),
                  metadata: Text('مطعم'),
                  delivery: Text('رسوم التوصيل', key: metrics),
                ),
              ),
              SizedBox(key: nextSection, height: 24),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(nextSection)).dy -
          tester.getBottomLeft(find.byKey(metrics)).dy,
      greaterThanOrEqualTo(20),
    );
    expect(find.byIcon(Icons.star_rounded), findsNothing);
  });
}
