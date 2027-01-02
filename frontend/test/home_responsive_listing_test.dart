import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/widgets/discovery/home_responsive.dart';

void main() {
  testWidgets('wide content frame preserves the navigation height', (
    tester,
  ) async {
    const navigation = SizedBox(width: 800, height: 64);
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeResponsive(
          width: 1024,
          child: Scaffold(
            bottomNavigationBar: HomeContentFrame(child: navigation),
            body: SizedBox.expand(),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(HomeContentFrame)).height, 64);
  });
  testWidgets(
    'restaurant cards use the available width and keep the last row aligned',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1366, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final (width, columns) in [(390.0, 1), (768.0, 2), (1194.0, 3)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                width: width,
                child: HomeRestaurantListing(
                  itemCount: 5,
                  itemBuilder:
                      (_, index) => SizedBox(key: ValueKey(index), height: 36),
                ),
              ),
            ),
          ),
        );
        final first = tester.getRect(find.byKey(const ValueKey(0)));
        final followingRow = tester.getRect(find.byKey(ValueKey(columns)));
        expect(first.width, closeTo(width / columns, .01));
        expect(followingRow.left, first.left);
        expect(followingRow.top, greaterThan(first.top));
        expect(tester.takeException(), isNull);
      }
    },
  );
}
