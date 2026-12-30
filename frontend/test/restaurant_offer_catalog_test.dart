import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/store_discount.dart';
import 'package:foodapp_user/models/store_offer_slot.dart';
import 'package:foodapp_user/widgets/restaurant_offer_catalog.dart';

StoreOffer _offer(int index, String kind, String type, String title) =>
    StoreOffer.fromJson({
      'id': 'offer-$index',
      'source': 'merchant',
      'origin': 'merchant',
      'kind': kind,
      'type': type,
      'title': title,
      'value': 10,
      'minimumOrder': 4000,
      'applicability': kind == 'items' ? 'specificItems' : 'allItems',
      'itemIds': kind == 'items' ? ['fish'] : <String>[],
    });

void main() {
  test('next scheduled window uses Baghdad time and respects offer end', () {
    final discovery = StoreDiscountDiscovery.fromJson({
      'weeklySchedule': [
        {'day': 1, 'startMinute': 720, 'endMinute': 120},
      ],
    });
    final now = DateTime.utc(2026, 12, 28, 10);
    expect(discovery.nextWindowInBaghdad(now), DateTime.utc(2027, 1, 4, 12));
    expect(
      discovery.nextWindowInBaghdad(
        now,
        offerEndsAt: DateTime.utc(2027, 1, 4, 8),
      ),
      isNull,
    );
  });

  testWidgets('summary shows key terms and expands the delivery schedule', (
    tester,
  ) async {
    final offer = StoreOffer.fromMerchantDiscount(
      StoreDiscount.fromJson({
        'discountId': 'scheduled',
        'businessId': 'branch',
        'title': 'عرض التجربة',
        'type': 'percentage',
        'value': 35,
        'minimumOrderAmount': 20000,
        'maxDiscountAmount': 1500,
        'firstOrderOnly': true,
        'perCustomerLimit': 1,
        'discovery': {
          'area': 'outside',
          'includedRegions': ['مركز المناذرة'],
          'withinWeeklySchedule': false,
          'weeklySchedule': [
            {'day': 1, 'startMinute': 720, 'endMinute': 960},
          ],
        },
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar', 'IQ'),
        supportedLocales: const [Locale('ar', 'IQ')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
            builder:
                (context) => Column(
                  children: [
                    RestaurantOfferTerms(offer: offer),
                    RestaurantOfferNotice(
                      text: offerRestriction(context, offer)!,
                    ),
                  ],
                ),
          ),
        ),
      ),
    );
    expect(find.textContaining('١٬٥٠٠'), findsOneWidget);
    expect(find.textContaining('٢٠٬٠٠٠'), findsOneWidget);
    expect(find.textContaining('لأول طلب فقط'), findsOneWidget);
    expect(find.textContaining('مركز المناذرة'), findsNothing);
    expect(find.textContaining('الاثنين'), findsNothing);
    await tester.tap(find.text('شروط العرض'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مركز المناذرة'), findsOneWidget);
    expect(find.textContaining('الاثنين'), findsOneWidget);
    expect(find.text('مرة واحدة لكل عميل'), findsOneWidget);
    expect(find.text('العرض غير متاح لعنوان التوصيل الحالي'), findsOneWidget);
  });

  final templates = [
    _offer(1, 'order', 'percentage', 'First order welcome'),
    _offer(2, 'order', 'percentage', 'Weekday lunch'),
    _offer(3, 'items', 'buyGet', 'Third piece free'),
    _offer(4, 'order', 'percentage', 'Welcome back'),
    _offer(5, 'gift', 'gift', 'Gift with your meal'),
    _offer(6, 'items', 'mealBundle', 'Dinner combo'),
    _offer(7, 'items', 'fixedAmount', 'Per item discount'),
    _offer(8, 'order', 'percentage', 'Loyal customers'),
    _offer(9, 'delivery', 'DELIVERY_AMOUNT', 'Delivery saving'),
    _offer(10, 'order', 'percentage', 'Thursday nights'),
  ];
  final offers = [
    ...templates,
    ...List.generate(
      14,
      (i) => _offer(11 + i, 'order', 'percentage', 'Extra deal ${i + 11}'),
    ),
  ];

  testWidgets('catalog filters and searches 24 results, then shows more', (
    tester,
  ) async {
    StoreOffer? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RestaurantOfferCatalog(
            offers: offers,
            onClose: () {},
            onDetails: (offer) => selected = offer,
            onBrowse: (_) {},
            canBrowse: (_) => false,
          ),
        ),
      ),
    );
    expect(find.text('24 offers'), findsOneWidget);
    final results = find.descendant(
      of: find.byKey(const Key('restaurant-offer-results')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Show more (12)').hitTestable(),
      380,
      scrollable: results,
    );
    await tester.tap(find.text('Show more (12)'));
    await tester.pumpAndSettle();
    expect(find.text('Show more (12)'), findsNothing);
    final position = tester.state<ScrollableState>(results).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Extra deal 24'), findsOneWidget);
    await tester.tap(find.text('Gifts'));
    await tester.pumpAndSettle();
    expect(find.text('1 offer'), findsOneWidget);
    await tester.tap(find.text('Gift with your meal'));
    expect(selected?.id, 'offer-5');
    await tester.tap(find.text('All'));
    for (final offer in templates) {
      await tester.enterText(
        find.byKey(const Key('restaurant-offer-search')),
        offer.title,
      );
      await tester.pumpAndSettle();
      expect(find.text(offer.title), findsWidgets);
      expect(find.text('1 offer'), findsOneWidget);
    }
    await tester.enterText(
      find.byKey(const Key('restaurant-offer-search')),
      'THURSDAY',
    );
    await tester.pumpAndSettle();
    expect(find.text('Thursday nights'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('restaurant-offer-search')),
      'does not exist',
    );
    expect(find.text('No matching offers'), findsNothing);
    await tester.pump();
    expect(find.text('No matching offers'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('24 offers'), findsOneWidget);
  });

  testWidgets(
    'all template presentations and an out-of-area offer fit both directions',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final restricted = StoreOffer.fromMerchantDiscount(
        StoreDiscount.fromJson({
          'discountId': 'outside',
          'businessId': 'branch',
          'title': 'Koosh',
          'type': 'percentage',
          'value': 10,
          'discovery': {
            'area': 'outside',
            'includedRegions': ['مركز المناذرة'],
          },
        }),
      );
      for (final width in [
        320.0,
        390.0,
        430.0,
        600.0,
        768.0,
        820.0,
        1024.0,
        1366.0,
      ]) {
        for (final language in ['ar', 'en']) {
          final size = Size(width, language == 'ar' ? 850 : 380);
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('$width-$language'),
              locale: Locale(language),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder:
                  (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: const TextScaler.linear(1.55)),
                    child: child!,
                  ),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: (width - 20).clamp(0.0, 920.0),
                    child: RestaurantOfferCatalog(
                      offers: [restricted, ...templates],
                      onClose: () {},
                      onDetails: (_) {},
                      onBrowse: (_) {},
                      canBrowse: (o) => o.kind == 'items',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.text(
              language == 'ar'
                  ? 'العرض غير متاح لعنوان التوصيل الحالي'
                  : 'Unavailable for your delivery address',
            ),
            findsOneWidget,
          );
          for (final offer in templates) {
            expect(
              offerHeadline(
                tester.element(find.byType(RestaurantOfferCatalog)),
                offer,
              ),
              isNotEmpty,
            );
          }
        }
      }
    },
  );
}
