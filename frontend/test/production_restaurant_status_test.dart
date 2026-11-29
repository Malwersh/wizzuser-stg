import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/business_model.dart';
import 'package:foodapp_user/services/restaurant_availability_service.dart';

void main() {
  test('production detail reads server status without using device timezone', () {
    final status = RestaurantAvailabilityService.fromProductionBusiness('toast', {
      'business_id': 'toast',
      'acceptingOrders': true,
      'isClosed': false,
      'isAvailableNow': true,
      'workingHoursToday': {
        'weekday': 'Friday',
        'opening': '00:00',
        'closing': '23:00',
      },
    });
    expect(status.isAvailable, isTrue);
    expect(status.isWithinWorkingHours, isTrue);
    expect(status.workingHours['Friday']?.closing, '23:00');
    expect(() => RestaurantAvailabilityService.fromProductionBusiness('other', {
      'business_id': 'toast',
      'acceptingOrders': true,
      'isClosed': false,
      'isAvailableNow': true,
    }), throwsFormatException);
  });

  test('failed checks ask to retry instead of claiming a branch is closed', () {
    final status = RestaurantAvailabilityStatus(
      businessId: 'toast',
      isAvailable: false,
      acceptingOrders: false,
      isWithinWorkingHours: false,
      workingHours: const {},
      checkedAt: DateTime.utc(2026, 11, 29),
      statusCheckFailed: true,
    );
    expect(status.orderUnavailableMessage, contains('أعد المحاولة'));
    expect(
      RestaurantAvailabilityStatus.fromJson(status.toJson())
          .orderUnavailableMessage,
      status.orderUnavailableMessage,
    );
  });

  test('an empty primary image falls back to the public branch logo', () {
    final branch = BusinessModel.fromJson({
      'business_id': 'toast',
      'businessPhotoUrl': '',
      'logoUrl': 'https://example.test/branch.png',
    });
    expect(branch.businessPhotoUrl, 'https://example.test/branch.png');
  });
}
