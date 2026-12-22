import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/models/order_model.dart';

void main() {
  test('displays saved size and quantities instead of option IDs', () {
    final item = OrderItem.fromJson({
      'name': 'بيتزا خضار',
      'selectedOptions': {
        '25c0e85f-30a4-4321-a586-7391bd901998': [
          '8175ea0c-6aec-4df5-8433-d2869ba0e2fd',
        ],
        'opt_123': ['opt_456', 'opt_456'],
      },
      'optionSummary': ['الحجم: وسط', 'إضافات جانبية: صوص × 2'],
    });

    expect(item.displayedOptions, ['الحجم: وسط', 'إضافات جانبية: صوص × 2']);
    expect(
      OrderItem.fromJson(item.toJson()).displayedOptions,
      item.displayedOptions,
    );
  });

  test('older orders hide opaque IDs and retain readable modifiers', () {
    final item = OrderItem.fromJson({
      'customizations': {
        '25c0e85f-30a4-4321-a586-7391bd901998': [
          '8175ea0c-6aec-4df5-8433-d2869ba0e2fd',
        ],
        'opt_123': ['opt_456'],
        'الحجم': ['وسط'],
      },
    });

    expect(item.displayedOptions, ['الحجم: وسط']);
  });
}
