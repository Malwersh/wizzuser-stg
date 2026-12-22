import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/services/offer_checkout_failures.dart';

void main() {
  test('campaign and weekly schedule boundaries release the rejected attempt',
      () {
    for (final code in [
      'OFFER_NOT_STARTED',
      'OFFER_EXPIRED',
      'OFFER_OUTSIDE_WEEKLY_SCHEDULE',
    ]) {
      expect(isDefinitiveOfferRejection(code, 409), isTrue);
      expect(isDefinitiveOfferRejection(code, 503), isFalse);
    }
  });

  test('only explicit precommit offer failures release an attempt', () {
    for (final code in rejectedOfferCodes) {
      expect(isDefinitiveOfferRejection(code, 409), true);
      for (final status in [200, 302, 500, 503]) {
        expect(isDefinitiveOfferRejection(code, status), false);
      }
    }
    for (final code in [null, 'OFFER_HISTORY_UNAVAILABLE', 'OFFER_ACCOUNT_REQUIRED', 'UNKNOWN']) {
      expect(isDefinitiveOfferRejection(code, 409), false);
    }
  });
}
