import 'package:flutter_test/flutter_test.dart';

import 'package:foodapp_user/services/recommendation_event_batch.dart';
import 'package:foodapp_user/widgets/recommendation_exposure.dart';

RecommendationEvent event(
  String id, {
  String request = 'request',
  RecommendationAction action = RecommendationAction.impression,
}) => RecommendationEvent(
  action,
  RecommendationPlacement(
    requestId: request,
    branchId: 'branch',
    sectionId: 'deals',
    productId: id,
    rank: 1,
    policyVersion: 2,
    rankingVersion: 1,
  ),
  DateTime.utc(2026, 12, 31),
);

void main() {
  testWidgets(
    'coalesces and deduplicates events, isolates feed and retries once',
    (tester) async {
      final calls = <List<Map<String, Object>>>[];
      final batch = RecommendationEventBatch(
        requestId: 'request',
        send: (rows) async {
          calls.add(rows);
          return calls.length != 1;
        },
      );
      batch.record(event('a'));
      batch.record(event('a'));
      batch.record(event('different-feed', request: 'other'));
      batch.record(event('b'));
      await tester.pump(const Duration(milliseconds: 399));
      expect(calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(calls.length, 2);
      expect(calls[0], calls[1]);
      expect(calls.first.map((row) => row['productId']), ['a', 'b']);
      expect(calls.first.first.containsKey('requestId'), isFalse);
      batch.close();
      batch.record(event('after-close'));
      await tester.pump(const Duration(seconds: 1));
      expect(calls.length, 2);
      batch.record(event('a', action: RecommendationAction.cartRemove));
      batch.record(event('a', action: RecommendationAction.cartRemove));
      await tester.pump();
      expect(calls.length, 3);
      expect(calls.last.single['action'], 'cartRemove');
    },
  );
}
