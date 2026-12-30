import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:foodapp_user/models/product_model.dart';
import 'package:foodapp_user/widgets/store_recommendations.dart';
import 'package:foodapp_user/widgets/recommendation_exposure.dart';

void main() {
  final products = <String, ProductModel>{
    for (final id in ['p1', 'p2', 'p3'])
      id: ProductModel(
        id: id,
        businessId: 'b',
        categoryId: 'c',
        name: 'صنف طويل الاسم للتأكد من استيعاب البطاقة $id',
        description: '',
        imageUrl: '',
        price: 3000,
        createdAt: DateTime.utc(2026, 12, 28),
      ),
  };
  const data = <String, dynamic>{
    'branchId': 'b',
    'sections': [
      {
        'sectionId': 'value',
        'titleKey': 'value',
        'previewIds': ['p1', 'p2'],
        'items': [
          {'productId': 'p1'},
          {'productId': 'p2'},
          {'productId': 'p3'},
        ],
      },
    ],
  };

  const evidenceDirectory = String.fromEnvironment(
    'WIZZ_RECOMMENDATION_EVIDENCE_DIR',
  );

  if (evidenceDirectory.isNotEmpty) {
    setUpAll(() async {
      for (final (family, path) in [
        (
          'WizzEvidence',
          const String.fromEnvironment(
            'WIZZ_RECOMMENDATION_EVIDENCE_ARABIC_FONT',
          ),
        ),
        (
          'MaterialIcons',
          const String.fromEnvironment(
            'WIZZ_RECOMMENDATION_EVIDENCE_ICON_FONT',
          ),
        ),
      ]) {
        final font = FontLoader(family)
          ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
        await font.load();
      }
    });
    for (final (width, height) in [(390, 844), (820, 1180), (1366, 820)]) {
      testWidgets('capture recommendation rail at $width × $height', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(
          Size(width.toDouble(), height.toDouble()),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final boundary = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: ThemeData(
              fontFamily: 'WizzEvidence',
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF00296B),
              ),
              scaffoldBackgroundColor: Colors.white,
            ),
            home: RepaintBoundary(
              key: boundary,
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                  body: StoreRecommendations(
                    data: data,
                    products: products,
                    canAdd: true,
                    onOpen: (_, {onAdded, recommendation}) {},
                    onAdd: (_, {onAdded, recommendation}) {},
                    badge: (_) => null,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final image = await render.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            '$evidenceDirectory/flutter-fixture-$width.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('deal rail disappears as public item links expire', (
    tester,
  ) async {
    final dealData = {
      'branchId': 'b',
      'sections': [
        {
          'sectionId': 'deals',
          'titleKey': 'deals',
          'previewIds': ['p1', 'p2'],
          'items': [
            {'productId': 'p1'},
            {'productId': 'p2'},
          ],
        },
      ],
    };
    Future<void> render(Set<String> active) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreRecommendations(
            data: dealData,
            products: products,
            canAdd: true,
            activeDealProductIds: active,
            onOpen: (_, {onAdded, recommendation}) {},
            onAdd: (_, {onAdded, recommendation}) {},
            badge: (_) => null,
          ),
        ),
      ),
    );
    await render({'p1', 'p2'});
    expect(find.text('Item offers'), findsOneWidget);
    await render({'p1'});
    expect(find.text('Item offers'), findsNothing);
  });

  testWidgets(
    'store card emits feed placement fields and leaves add separate',
    (tester) async {
      final events = <RecommendationEvent>[];
      final opened = <String>[];
      final added = <String>[];
      VoidCallback? confirmAddition;
      final feed = <String, dynamic>{
        ...data,
        'requestId': 'req',
        'policyVersion': 7,
        'rankingVersion': 1,
        'sections': [
          {
            'sectionId': 'value',
            'titleKey': 'value',
            'previewIds': ['p1', 'p2'],
            'items': [
              {'productId': 'p1', 'rank': 1},
              {'productId': 'p2', 'rank': 2},
              {'productId': 'p3', 'rank': 3},
            ],
          },
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoreRecommendations(
              data: feed,
              products: products,
              canAdd: true,
              badge: (_) => null,
              onOpen:
                  (product, {onAdded, recommendation}) =>
                      opened.add(product.id),
              onAdd: (product, {onAdded, recommendation}) {
                added.add(product.id);
                confirmAddition = onAdded;
              },
              onRecommendationEvent: events.add,
            ),
          ),
        ),
      );
      final addButton = find.byIcon(Icons.add_rounded).first;
      await tester.tap(addButton);
      expect(added, ['p1']);
      expect(events, isEmpty);
      confirmAddition!();
      expect(events.single.action, RecommendationAction.cartAdd);
      expect(events.single.placement.productId, 'p1');
      await tester.tap(find.textContaining('p1'));
      expect(opened, ['p1']);
      final click = events.last;
      expect(click.action, RecommendationAction.click);
      expect(click.placement.identity, ('req', 'b', 'value', 'p1'));
      expect(click.placement.policyVersion, 7);
      expect(click.placement.rank, 1);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      final impressions = events.where(
        (event) => event.action == RecommendationAction.impression,
      );
      expect(impressions.map((event) => event.placement.productId), [
        'p1',
        'p2',
      ]);
    },
  );

  for (final width in [320, 390, 430, 600, 768, 820, 1024, 1366, 1440]) {
    for (final direction in [TextDirection.rtl, TextDirection.ltr]) {
      testWidgets('store rail and show all fit $width in $direction', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width.toDouble(), 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Directionality(
                textDirection: direction,
                child: Scaffold(
                  body: StoreRecommendations(
                    data: data,
                    products: products,
                    canAdd: true,
                    onOpen: (_, {onAdded, recommendation}) {},
                    onAdd: (_, {onAdded, recommendation}) {},
                    badge: (_) => null,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Good value'), findsOneWidget);
        await tester.tap(find.text('See all'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('p3'), findsOneWidget);
      });
    }
  }
}
