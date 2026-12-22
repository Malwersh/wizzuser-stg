import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/widgets/offer_replacement_sheet.dart';

void main() {
  for (final accept in [false, true]) {
    final replacesDelivery = !accept;
    testWidgets(
      'comparison requires explicit ${accept ? 'replacement' : 'keep'} choice',
      (t) async {
        bool? result;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder:
                    (c) => TextButton(
                      onPressed: () async {
                        result = await confirmOfferReplacement(
                          c,
                          title: 'عرض',
                          currentTotalMinor: 13500000,
                          replacementTotalMinor:
                              replacesDelivery ? 14000000 : 12500000,
                          replacesDelivery: replacesDelivery,
                        );
                      },
                      child: const Text('open'),
                    ),
              ),
            ),
          ),
        );
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
        expect(
          find.text('الإجمالي سيزيد عند اختيار هذا العرض.'),
          replacesDelivery ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(
            replacesDelivery ? 'استبدال خصم التوصيل؟' : 'عرض أوفر لطلبك',
          ),
          findsOneWidget,
        );
        expect(result, isNull);
        await t.tap(
          find.text(accept ? 'استبدال العرض' : 'الاحتفاظ بخصم التوصيل'),
        );
        await t.pumpAndSettle();
        expect(result, accept);
      },
    );
  }
}
