import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/services/delivery_quote_checkout.dart';
import 'package:foodapp_user/utils/currency_format.dart';
import 'package:foodapp_user/widgets/commercial_confirmation_sheet.dart';
import 'package:http/http.dart' as http;

typedef Data = Map<String, dynamic>;

const _port = int.fromEnvironment('WIZZ_CHECKOUT_LOCAL_PORT');
const _token = String.fromEnvironment('WIZZ_CHECKOUT_LOCAL_TOKEN');
const _offer = String.fromEnvironment('WIZZ_CHECKOUT_DISCOUNT_ID');
const _clock = String.fromEnvironment('WIZZ_CHECKOUT_TEST_NOW');
const _account = String.fromEnvironment(
  'WIZZ_CHECKOUT_ACCOUNT',
  defaultValue: 'u1',
);
const _branch = String.fromEnvironment(
  'WIZZ_CHECKOUT_BRANCH',
  defaultValue: 'b1',
);
const _product = String.fromEnvironment(
  'WIZZ_CHECKOUT_PRODUCT',
  defaultValue: 'meal',
);
const _productQuantity = int.fromEnvironment(
  'WIZZ_CHECKOUT_PRODUCT_QUANTITY',
  defaultValue: 1,
);
const _includeSide = bool.fromEnvironment(
  'WIZZ_CHECKOUT_INCLUDE_SIDE',
  defaultValue: true,
);
const _sideProduct = String.fromEnvironment(
  'WIZZ_CHECKOUT_SIDE_PRODUCT',
  defaultValue: 'side',
);
const _offerCode = String.fromEnvironment('WIZZ_CHECKOUT_OFFER_CODE');
const _discountIqd = int.fromEnvironment(
  'WIZZ_CHECKOUT_DISCOUNT_IQD',
  defaultValue: 3000,
);
const _giftProduct = String.fromEnvironment('WIZZ_CHECKOUT_GIFT_PRODUCT');
const _expectDeliverySupport = bool.fromEnvironment(
  'WIZZ_CHECKOUT_EXPECT_DELIVERY_SUPPORT',
);
const _totalIqd = int.fromEnvironment(
  'WIZZ_CHECKOUT_TOTAL_IQD',
  defaultValue: 20600,
);

class _LocalNetwork extends HttpOverrides {}

class _CheckoutLoopback extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final endpoint = request.url.pathSegments.last;
    expect(request.method, 'POST');
    expect(endpoint, isIn(['delivery-quotes', 'commercial-preview', 'orders']));
    final body = await request.finalize().toBytes();
    final response = await Zone.root
        .run(
          () => HttpOverrides.runWithHttpOverrides(() async {
            final client = HttpClient();
            try {
              final outgoing = await client.postUrl(
                Uri(
                  scheme: 'http',
                  host: '127.0.0.1',
                  port: _port,
                  path: '/$endpoint',
                ),
              );
              request.headers.forEach(
                (name, value) => outgoing.headers.set(name, value),
              );
              outgoing.add(body);
              final incoming = await outgoing.close();
              final bytes = await incoming.expand((chunk) => chunk).toList();
              return (incoming.statusCode, bytes);
            } finally {
              client.close(force: true);
            }
          }, _LocalNetwork()),
        )
        .timeout(const Duration(seconds: 12));
    return http.StreamedResponse(Stream.value(response.$2), response.$1);
  }
}

void main() {
  testWidgets('cash review sends the approved amount to the local service', (
    tester,
  ) async {
    expect(_token, isNotEmpty);
    final now = DateTime.parse(_clock);
    final saved = <String, String>{};
    final client = _CheckoutLoopback();
    final checkout = DeliveryQuoteCheckout(
      account: () => _account,
      token: () => _token,
      now: () => now,
      read: (key) async => saved[key],
      write: (key, value) async => saved[key] = value,
      remove: (key) async => saved.remove(key),
      client: client,
    );
    addTearDown(checkout.dispose);
    addTearDown(client.close);
    final approval = Zone.root.run(Completer<bool>.new);
    addTearDown(() {
      if (!approval.isCompleted) approval.complete(false);
    });
    final review = Zone.root.run(Completer<Data>.new);
    late Future<http.Response> confirmation;
    final proposal =
        (await tester.runAsync(() async {
          await checkout.restore();
          await checkout.load(_branch, 'a1');
          expect(checkout.ready, isTrue, reason: checkout.error);
          confirmation = checkout.confirm(
            {
              'userId': _account,
              'storeId': _branch,
              'deliveryAddress': {'id': 'a1'},
              'items': [
                {'productId': _product, 'quantity': _productQuantity},
                if (_includeSide) {'productId': _sideProduct, 'quantity': 1},
              ],
              if (_offer.isNotEmpty) 'discountId': _offer,
              if (_offerCode.isNotEmpty) 'merchantOfferCode': _offerCode,
              'paymentMethod': 'cash',
            },
            approveCommercial: (value) {
              review.complete(value);
              return approval.future;
            },
          );
          return Future.any([
            review.future,
            confirmation.then<Data>(
              (_) =>
                  throw StateError(
                    'Expected a review before creating the order',
                  ),
            ),
          ]).timeout(const Duration(seconds: 15));
        }))!;
    expect(proposal['discount']['minorAmount'], _discountIqd * 1000);
    expect(proposal['customerTotal']['minorAmount'], _totalIqd * 1000);
    if (_giftProduct.isNotEmpty) {
      expect(proposal['merchantGift']['lineId'], 'GIFT#$_giftProduct');
    }
    if (_expectDeliverySupport) {
      expect(proposal['referenceDeliveryFee']['minorAmount'], 3100000);
      expect(proposal['deliveryFee']['minorAmount'], 2000000);
    }
    expect(saved, isEmpty);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () async {
                  final result = await showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    builder:
                        (_) => CommercialConfirmationSheet(
                          proposal: proposal,
                          storeName: 'مطعم الاختبار',
                          customerName: '',
                          phone: '',
                          address: 'عنوان الاختبار',
                          paymentLabel: 'نقدًا',
                          items: const [
                            {'name': 'الوجبة'},
                            if (_includeSide) {'name': 'الصنف الجانبي'},
                          ],
                          clock: () => now,
                        ),
                  );
                  approval.complete(result == true);
                },
                child: const Text('مراجعة'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('مراجعة'));
    await tester.pumpAndSettle();
    expect(find.text('الإجمالي النهائي'), findsOneWidget);
    if (_giftProduct.isNotEmpty) {
      expect(find.text('هدية مجانية'), findsOneWidget);
    }
    final total = formatIqd(_totalIqd, arabic: true);
    await tester.tap(find.text('تأكيد الطلب • $total'));
    await tester.pumpAndSettle();
    final response =
        (await tester.runAsync(
          () => confirmation.timeout(const Duration(seconds: 15)),
        ))!;
    expect(response.statusCode, 201);
    expect(
      jsonDecode(response.body)['order']['pricing']['total'],
      _totalIqd * 1000,
    );
    expect(saved, isEmpty);
  }, skip: _port == 0);
}
