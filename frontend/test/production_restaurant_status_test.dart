import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/business_model.dart';
import 'package:foodapp_user/models/working_hours_model.dart';
import 'package:foodapp_user/services/restaurant_availability_service.dart';

void main() {
  test('Baghdad storefront day advances before UTC midnight', () {
    expect(
      baghdadStoreTime(DateTime.utc(2026, 12, 1, 20, 59)).weekday,
      DateTime.tuesday,
    );
    expect(
      baghdadStoreTime(DateTime.utc(2026, 12, 1, 21)).weekday,
      DateTime.wednesday,
    );
  });

  test('business details preserve the full storefront address', () {
    final business = BusinessModel.fromJson({
      'businessId': 'toast',
      'address': {'district': 'قضاء المناذرة', 'fullAddress': ' حي الزوية '},
    });
    expect(business.fullStoreAddress, 'حي الزوية');
    expect(business.address, contains('قضاء المناذرة'));
  });

  test('store info orders geography, subdistrict, and neighborhood', () {
    final business = BusinessModel.fromJson({
      'businessId': 'toast',
      'address': {
        'district': 'قضاء المناذرة',
        'city': 'النجف',
        'country': 'العراق',
        'region': 'مركز المناذرة',
        'fullAddress': 'حي الجمعية',
      },
    });
    expect(business.storeAddressLines, [
      'قضاء المناذرة، النجف، العراق',
      'مركز المناذرة',
      'حي الجمعية',
    ]);
  });

  test('store info keeps older addresses and omits repeated or blank lines', () {
    expect(
      BusinessModel.fromJson({
        'address': {
          'district': 'قضاء المناذرة',
          'city': 'النجف',
          'fullAddress': 'قضاء المناذرة, النجف',
          'region': ' ',
          'street': 'شارع الجامع',
        },
      }).storeAddressLines,
      ['قضاء المناذرة، النجف', 'شارع الجامع'],
    );
    expect(
      BusinessModel.fromJson({'address': 'حي الجمعية'}).storeAddressLines,
      ['حي الجمعية'],
    );
  });

  test(
    'production detail reads server status without using device timezone',
    () {
      final status = RestaurantAvailabilityService.fromProductionBusiness(
        'toast',
        {
          'business_id': 'toast',
          'acceptingOrders': true,
          'isClosed': false,
          'isAvailableNow': true,
          'workingHoursToday': {
            'weekday': 'Friday',
            'opening': '00:00',
            'closing': '23:00',
          },
        },
      );
      expect(status.isAvailable, isTrue);
      expect(status.isWithinWorkingHours, isTrue);
      expect(status.workingHours['Friday']?.closing, '23:00');
      expect(
        () => RestaurantAvailabilityService.fromProductionBusiness('other', {
          'business_id': 'toast',
          'acceptingOrders': true,
          'isClosed': false,
          'isAvailableNow': true,
        }),
        throwsFormatException,
      );
    },
  );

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
      RestaurantAvailabilityStatus.fromJson(
        status.toJson(),
      ).orderUnavailableMessage,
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
