import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:foodapp_user/widgets/recommendation_exposure.dart';

const first = RecommendationPlacement(
  requestId: 'request',
  branchId: 'branch',
  sectionId: 'value',
  productId: 'first',
  rank: 1,
  policyVersion: 2,
  rankingVersion: 1,
);
const second = RecommendationPlacement(
  requestId: 'request',
  branchId: 'branch',
  sectionId: 'value',
  productId: 'second',
  rank: 2,
  policyVersion: 2,
  rankingVersion: 1,
);

Future<void> tick(WidgetTester tester, int samples) async {
  for (var i = 0; i < samples; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets(
    'exposure waits one second and measures the clipped scroll viewport',
    (tester) async {
      final events = <RecommendationEvent>[];
      final tracker = RecommendationExposureTracker(events.add);
      addTearDown(tracker.dispose);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget card(RecommendationPlacement placement) => RecommendationExposure(
        tracker: tracker,
        placement: placement,
        child: const SizedBox(width: 100, height: 100),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 140,
                height: 100,
                child: SingleChildScrollView(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [card(first), card(second)]),
                ),
              ),
            ),
          ),
        ),
      );
      await tick(tester, 5);
      expect(events, isEmpty);
      await tick(tester, 1);
      expect(events.map((e) => e.placement.productId), ['first']);
      await tick(tester, 6);
      expect(events.length, 1);
      controller.jumpTo(60);
      await tester.pump();
      await tick(tester, 6);
      expect(events.map((e) => e.placement.productId), ['first', 'second']);
    },
  );

  testWidgets(
    'visibility resets when the card is hidden and impression deduplicates on remount',
    (tester) async {
      final events = <RecommendationEvent>[];
      final tracker = RecommendationExposureTracker(events.add);
      addTearDown(tracker.dispose);
      Future<void> render(bool hidden) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body:
                hidden
                    ? const SizedBox()
                    : RecommendationExposure(
                      tracker: tracker,
                      placement: first,
                      child: const SizedBox(width: 100, height: 100),
                    ),
          ),
        ),
      );
      await render(false);
      await tick(tester, 4);
      await render(true);
      await tick(tester, 4);
      await render(false);
      await tick(tester, 5);
      expect(events, isEmpty);
      await tick(tester, 1);
      expect(events.single.action, RecommendationAction.impression);
      await render(true);
      await render(false);
      await tick(tester, 8);
      expect(events.length, 1);
    },
  );
}
