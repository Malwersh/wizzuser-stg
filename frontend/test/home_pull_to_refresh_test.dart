import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/widgets/discovery/home_discovery_scroll.dart';

void main() {
  testWidgets('pulling down refreshes even when the restaurant list is short', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final fetch = Completer<void>();
    var calls = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: HomeDiscoveryScroll(
            header: const Text('العنوان'),
            filters: const Text('التصفية'),
            content: const SizedBox(height: 120, child: Text('المطاعم')),
            controller: controller,
            onRefresh: () {
              calls++;
              return fetch.future;
            },
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('المطاعم')),
    );
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, 55));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(calls, 1);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    fetch.complete();
    await tester.pumpAndSettle();
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });
}
