import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/platform_benefit.dart';
import 'package:foodapp_user/services/checkout_offer_comparison.dart';
import 'package:foodapp_user/services/delivery_quote_checkout.dart';

Map<String, dynamic> invoice(int total, {int discount = 0}) => {
  'customerTotal': {'minorAmount': total},
  'discount': {'minorAmount': discount},
};

PlatformBenefit benefit(
  String id,
  String kind, {
  bool stack = true,
  bool open = true,
}) => PlatformBenefit(
  id: id,
  title: id,
  description: '',
  kind: kind,
  startAt: DateTime.now().subtract(const Duration(days: 1)),
  endAt: DateTime.now().add(const Duration(days: 1)),
  amountIqd: 1000,
  maximumPerOrderIqd: 1000,
  minimumGoodsIqd: 0,
  maximumRoadMeters: 5000,
  granted: 1,
  reserved: 0,
  used: open ? 0 : 1,
  remaining: open ? 1 : 0,
  eligible: open,
  reason: null,
  branchIds: const ['branch'],
  allowGoodsStacking: stack,
);

void main() {
  test(
    'only compatible platform pairs are compared and exhausted grants are excluded',
    () {
      final options = platformBenefitChoices([
        benefit('goods', 'GOODS_AMOUNT'),
        benefit('delivery', 'FREE_DELIVERIES'),
        benefit('exclusive', 'DELIVERY_AMOUNT', stack: false),
        benefit('exhausted', 'DELIVERY_AMOUNT', open: false),
      ], 'branch').map((choice) => (choice.goods?.id, choice.delivery?.id));
      expect(options, [
        (null, 'delivery'),
        (null, 'exclusive'),
        ('goods', null),
        ('goods', 'delivery'),
      ]);
    },
  );

  test('equal invoices keep the explicit choice', () async {
    final result = await compareCheckoutInvoices<int>(
      current: 1,
      candidates: [2, 3],
      scopeCurrent: () => true,
      preview: (_) async => invoice(18000000),
    );
    expect(result?.choice, 1);
  });

  test(
    'a smaller goods discount wins with the eligible delivery saving',
    () async {
      final calls = <String?>[];
      final result = await compareCheckoutGoodsOffers(
        publicOfferIds: ['goods-only', 'combined'],
        previousOfferId: null,
        scopeCurrent: () => true,
        preview: (id) async {
          calls.add(id);
          return switch (id) {
            'goods-only' => invoice(19000000, discount: 4000000),
            'combined' => invoice(18000000, discount: 3000000),
            _ => invoice(21000000),
          };
        },
      );
      expect(calls, [null, 'combined', 'goods-only']);
      expect(result?.offerId, 'combined');
    },
  );

  test(
    'ties retain the previous valid selection, then use the stable ID',
    () async {
      for (final previous in [null, 'second']) {
        final result = await compareCheckoutGoodsOffers(
          publicOfferIds: ['second', 'first', 'second'],
          previousOfferId: previous,
          scopeCurrent: () => true,
          preview: (id) async => invoice(id == null ? 23000000 : 18000000),
        );
        expect(result?.offerId, previous ?? 'first');
      }
    },
  );

  test('delivery alone can beat an eligible goods offer', () async {
    final result = await compareCheckoutGoodsOffers(
      publicOfferIds: ['goods'],
      previousOfferId: 'goods',
      scopeCurrent: () => true,
      preview: (id) async => invoice(id == null ? 18000000 : 19000000),
    );
    expect(result, isNotNull);
    expect(result?.offerId, isNull);
  });

  test(
    'a budget rejection excludes only that offer, an outage stops comparison',
    () async {
      Future<Object?> compare(int status) => compareCheckoutGoodsOffers(
        publicOfferIds: ['exhausted'],
        previousOfferId: null,
        scopeCurrent: () => true,
        preview: (id) async {
          if (id == null) return invoice(18000000);
          throw InvoicePreviewUnavailable(
            'GOODS_CAMPAIGN_BUDGET_EXHAUSTED',
            statusCode: status,
          );
        },
      );
      expect(await compare(409), isNotNull);
      await expectLater(
        compare(503),
        throwsA(isA<InvoicePreviewUnavailable>()),
      );
    },
  );

  test(
    'does not use a reply after the customer changes the checkout scope',
    () async {
      var current = true;
      final result = await compareCheckoutGoodsOffers(
        publicOfferIds: ['discount'],
        previousOfferId: null,
        scopeCurrent: () => current,
        preview: (id) async {
          if (id != null) current = false;
          return invoice(id == null ? 22000000 : 18000000);
        },
      );
      expect(result, isNull);
    },
  );
}
