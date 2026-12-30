import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/store_offer_slot.dart';
import 'package:foodapp_user/models/store_discount.dart';
import 'package:foodapp_user/widgets/store_offers_section.dart';

StoreOffer offer(
  String id, {
  String origin = 'merchant',
  String source = 'merchant',
  String kind = 'items',
  String? end,
}) => StoreOffer.fromJson({
  'id': id,
  'source': source,
  'origin': origin,
  'kind': kind,
  'title': 'خصم حقيقي',
  'type': 'percentage',
  'value': 40,
  'minimumOrder': 10000,
  'maximumSavings': 3000,
  if (end != null) 'endAt': end,
  'applicability': 'specificItems',
  'itemIds': ['p'],
});
void main() {
  test('item badges include overlapping live scopes even outside the area', () {
    final categoryOffer = StoreOffer.fromMerchantDiscount(
      StoreDiscount.fromJson({
        'discountId': 'category',
        'businessId': 'branch',
        'type': 'percentage',
        'value': 10,
        'applicability': 'specificCategories',
        'applicableCategoryIds': ['food'],
        'discovery': {'area': 'outside'},
      }),
    );
    final indexed = indexStoreOffersByProduct(
      offers: [
        offer('item'),
        offer('item'),
        categoryOffer,
        offer('expired', end: '2000-01-01'),
        offer('delivery', kind: 'delivery'),
        offer('order', kind: 'order'),
      ],
      productCategories: {'p': 'food', 'p2': 'food', 'p3': 'drink'},
      now: DateTime.utc(2026, 12, 29),
    );
    expect(indexed['p']!.map((item) => item.id), ['item', 'category']);
    expect(indexed['p2']!.single.id, 'category');
    expect(indexed.containsKey('p3'), isFalse);
  });

  testWidgets(
    'restaurant folio previews offers and opens all 24 across widths',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var openedAll = false;
      String? openedOffer;
      final rows = List.generate(24, (i) => offer('offer-$i'));
      final config = StoreOfferSlot.fromJson({'maxCards': 4});
      for (final size in [
        const Size(320, 640),
        const Size(390, 844),
        const Size(430, 932),
        const Size(600, 380),
        const Size(768, 1024),
        const Size(820, 1180),
        const Size(1024, 768),
        const Size(1280, 800),
        const Size(1440, 900),
      ]) {
        for (final direction in TextDirection.values) {
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            MaterialApp(
              home: Directionality(
                textDirection: direction,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(1.6),
                  ),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      child: StoreOffersSection(
                        title: 'عروض المطعم',
                        description: '',
                        config: config,
                        offers: rows,
                        compact: true,
                        onDetails: (offer) => openedOffer = offer.id,
                        onBrowse: (_) {},
                        onShowAll: () => openedAll = true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final rails = tester.widgetList<SingleChildScrollView>(
            find.byType(SingleChildScrollView),
          );
          expect(
            rails.where((rail) => rail.scrollDirection == Axis.horizontal),
            size.width < 600 ? hasLength(1) : isEmpty,
          );
          expect(find.text('View all (24)'), findsOneWidget);
        }
      }
      await tester.tap(find.text('40% off').first);
      expect(openedOffer, 'offer-0');
      await tester.tap(find.text('View all (24)'));
      expect(openedAll, isTrue);
      expect(
        config.select(rows, DateTime.now(), preview: false),
        hasLength(24),
      );
    },
  );

  test(
    'creative separates real value, unit and scope for every offer type',
    () {
      StoreOffer value(Map<String, dynamic> extra) => StoreOffer.fromJson({
        'id': 'x',
        'source': 'merchant',
        'origin': 'merchant',
        'kind': 'items',
        'type': 'percentage',
        'value': 40,
        ...extra,
      });
      final percentage = value({'calculationMode': 'perItem'});
      expect(percentage.displayValue, '40');
      expect(percentage.displayUnit, '٪');
      expect(percentage.displayCaption, 'خصم لكل قطعة');
      final fixed = value({'type': 'fixed', 'value': 1500, 'kind': 'order'});
      expect(fixed.displayUnit, 'د.ع');
      expect(fixed.displayCaption, 'خصم على الطلب');
      final free = value({'type': 'freeDelivery', 'kind': 'delivery'});
      expect(free.displayValue, 'مجاني');
      expect(free.displayUnit, '');
      expect(free.displayCaption, 'توصيل طلبك');
    },
  );

  test(
    'store cards explain the area, hours and first order separately from price',
    () {
      final offer = StoreOffer.fromMerchantDiscount(
        StoreDiscount.fromJson({
          'discountId': 'koosh',
          'businessId': 'branch',
          'title': 'خصم كووش',
          'type': 'percentage',
          'value': 10,
          'minimumOrderAmount': 20000,
          'firstOrderOnly': true,
          'discovery': {
            'area': 'outside',
            'includedRegions': ['مركز المناذرة'],
            'weeklySchedule': [
              {'day': 4, 'startMinute': 1200, 'endMinute': 60},
            ],
          },
        }),
      );
      expect(offer.brief, contains('لأول طلب فقط'));
      expect(offer.brief, contains('للتوصيل داخل مركز المناذرة'));
      expect(offer.brief, contains('العرض غير متاح لعنوان التوصيل الحالي'));
      expect(offer.fullTerms, contains('الخميس ٢٠:٠٠–٠١:٠٠ (اليوم التالي)'));
      expect(offer.fullTerms, contains('بتوقيت بغداد'));
    },
  );

  testWidgets(
    'merchant section shows all action only beyond eligible preview',
    (tester) async {
      var opened = 0;
      final config = StoreOfferSlot.fromJson({'maxCards': 4});
      final available = List.generate(5, (i) => offer('offer${i + 1}'));
      Future<void> render(List<StoreOffer> offers) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StoreOffersSection(
                title: 'عروض المطعم',
                description: '',
                config: config,
                offers: offers,
                onDetails: (_) {},
                onBrowse: (_) {},
                onShowAll: () => opened++,
              ),
            ),
          ),
        ),
      );
      await render([...available.take(4), offer('expired', end: '2000-01-01')]);
      expect(find.text('عرض جميع العروض'), findsNothing);
      await render(available);
      await tester.tap(find.text('عرض جميع العروض'));
      expect(opened, 1);
      expect(
        config.select(available, DateTime.now(), preview: false).length,
        5,
      );
    },
  );

  testWidgets(
    'image slot spotlight keeps every offer in a single horizontal rail',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: StoreOffersSection(
                title: 'عروض المطعم',
                description: '',
                config: StoreOfferSlot.fromJson({
                  'presentation': 'image',
                  'style': 'spotlight',
                }),
                offers: [offer('a'), offer('b')],
                onDetails: (_) {},
                onBrowse: (_) {},
              ),
            ),
          ),
        ),
      );
      final actions = find.text('التفاصيل');
      expect(actions, findsNWidgets(2));
      expect(
        tester.getTopLeft(actions.at(0)).dy,
        tester.getTopLeft(actions.at(1)).dy,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'image-only without campaign artwork falls back to readable terms',
    (tester) async {
      expect(StoreOfferSlot.fromJson({}).presentation, 'card');
      final config = StoreOfferSlot.fromJson({'presentation': 'image'});
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: StoreOffersSection(
                title: 'عروض المطعم',
                description: '',
                config: config,
                offers: [offer('a')],
                onDetails: (_) {},
                onBrowse: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('التفاصيل'), findsOneWidget);
      expect(find.text(offer('a').displayCaption), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'manual presentation cannot promote ineligible/missing/expired offers or collide by ID',
    () {
      final c = StoreOfferSlot.fromJson({
        'mode': 'manual',
        'refs': [
          {'source': 'platform', 'id': 'same'},
          {'source': 'merchant', 'id': 'same'},
          {'source': 'merchant', 'id': 'missing'},
        ],
      });
      final rows = c.select([
        offer('same'),
        offer('same', origin: 'platform', source: 'platform'),
        offer('expired', end: '2000-01-01'),
      ], DateTime(2026));
      expect(rows.map((o) => o.key), ['platform:same', 'merchant:same']);
    },
  );
  test(
    'source and benefit type filters intersect without changing campaign conditions',
    () {
      final c = StoreOfferSlot.fromJson({
        'sources': ['shared'],
        'kinds': ['order'],
      });
      final rows = c.select([
        offer('a'),
        offer('b', origin: 'shared', kind: 'order'),
        offer('c', origin: 'shared'),
      ], DateTime(2026));
      expect(rows.single.id, 'b');
      expect(rows.single.brief, contains('10,000'));
      expect(rows.single.brief, contains('3,000'));
    },
  );
  test('meal scope and one-goods-offer wording retained', () {
    final o = offer('a');
    expect(o.includes('p', 'c'), true);
    expect(o.includes('foreign', 'c'), false);
    expect(o.fullTerms, contains('عرض بضاعة واحد'));
  });
  for (final style in ['spotlight', 'carousel', 'list'])
    testWidgets(
      'offer slot $style fits narrow RTL and actions remain explicit',
      (tester) async {
        var details = 0, browse = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: StoreOffersSection(
                      title: 'عروض المطعم',
                      description: '',
                      config: StoreOfferSlot.fromJson({'style': style}),
                      offers: [offer('a'), offer('b', origin: 'shared')],
                      onDetails: (_) => details++,
                      onBrowse: (_) => browse++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(details, 0);
        expect(browse, 0);
        await tester.tap(find.text('شاهد الأصناف').first);
        expect(browse, 1);
        expect(details, 0);
        await tester.tap(find.text('التفاصيل').first);
        expect(details, 1);
        expect(tester.takeException(), isNull);
      },
    );
  testWidgets('no eligible offers means no empty promotional space', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StoreOffersSection(
          title: 'hidden',
          description: '',
          config: StoreOfferSlot.fromJson({}),
          offers: [offer('expired', end: '2000-01-01')],
          onDetails: (_) {},
          onBrowse: (_) {},
        ),
      ),
    );
    expect(find.text('hidden'), findsNothing);
  });
}
