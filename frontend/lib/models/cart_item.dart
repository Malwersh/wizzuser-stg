// lib/models/cart_item.dart

import 'package:foodapp_user/models/dish.dart';
import 'dart:convert';

class CartItem {
  /// معرّف المتجر الذي انبثق منه الطلب
  final String storeId;
  final Dish dish;
  final int quantity;
  final double unitPrice;
  final double totalPrice;
  final Map<String, List<String>> selectedOptions;
  final String? specialInstructions;

  CartItem({
    required this.storeId,
    required this.dish,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    required Map<String, Iterable<String>> selectedOptions,
    this.specialInstructions,
  }) : selectedOptions = selectedOptions.map(
         (key, ids) => MapEntry(key, List.unmodifiable(ids)),
       );

  /// Stable identity for a configured line; quantity is deliberately excluded.
  String get lineKey {
    final keys = selectedOptions.keys.toList()..sort();
    return jsonEncode([
      storeId,
      dish.id,
      {for (final k in keys) k: selectedOptions[k]!.toList()..sort()},
      specialInstructions,
    ]);
  }

  factory CartItem.fromJson(Map<String, dynamic> json, Dish dish) => CartItem(
    storeId: json['storeId'] as String,
    dish: dish,
    quantity: json['quantity'] as int,
    unitPrice: (json['unitPrice'] as num).toDouble(),
    totalPrice: (json['totalPrice'] as num).toDouble(),
    selectedOptions: (json['selectedOptions'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, List<String>.from(v as List<dynamic>)),
    ),
    specialInstructions: json['specialInstructions'] as String?,
  );

  // Factory للإنشاء من JSON مع بيانات الطبق المضمنة
  factory CartItem.fromFullJson(Map<String, dynamic> json) => CartItem(
    storeId: json['storeId'] as String,
    dish: Dish.fromJson(json['dish'] as Map<String, dynamic>),
    quantity: json['quantity'] as int,
    unitPrice: (json['unitPrice'] as num).toDouble(),
    totalPrice: (json['totalPrice'] as num).toDouble(),
    selectedOptions: (json['selectedOptions'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, List<String>.from(v as List<dynamic>)),
    ),
    specialInstructions: json['specialInstructions'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'storeId': storeId,
    'dish': dish.toJson(),
    'quantity': quantity,
    'unitPrice': unitPrice,
    'totalPrice': totalPrice,
    'selectedOptions': selectedOptions.map((k, v) => MapEntry(k, v.toList())),
    'specialInstructions': specialInstructions,
  };
}
