// lib/models/store_discount.dart
import 'discount_terms.dart';

/// A merchant-managed discount from WhizzMerchants_Discounts,
/// exposed to the customer app via GET /business/{businessId}/discounts.
/// fromJson tolerates both the snake_case table schema and the
/// camelCase normalized shape returned by the backend.
class StoreDiscount {
  final String calculationMode;
  final String pricingRevision;
  final List<MenuUnitPrice> itemPrices;
  final DateTime? itemPricesValidUntil;
  final String discountId;
  final String businessId;
  final String title;
  final String description;
  final String? imageUrl;
  final String
  type; // percentage | fixedAmount | conditional | freeDelivery | buyXGetY
  final double value;
  final String
  applicability; // allItems | specificItems | specificCategories | minimumOrder
  final List<String> applicableItemIds;
  final double minimumOrderAmount;
  final DateTime? validFrom;
  final DateTime? validTo;
  final DiscountTerms terms;
  final StoreDiscountDiscovery? discovery;
  List<String> get applicableCategoryIds => terms.applicableCategoryIds;
  String get termsSummary => terms.summary(
    minimum: minimumOrderAmount,
    applicability: applicability,
    end: validTo,
  );

  const StoreDiscount({
    this.calculationMode = 'order',
    this.pricingRevision = '',
    this.itemPrices = const [],
    this.itemPricesValidUntil,
    required this.discountId,
    required this.businessId,
    required this.title,
    this.description = '',
    this.imageUrl,
    required this.type,
    required this.value,
    this.applicability = 'allItems',
    this.applicableItemIds = const [],
    this.minimumOrderAmount = 0,
    this.validFrom,
    this.validTo,
    this.terms = const DiscountTerms(),
    this.discovery,
  });

  factory StoreDiscount.fromJson(Map<String, dynamic> json) {
    return StoreDiscount(
      calculationMode:
          json['calculationMode'] == 'perItem' ? 'perItem' : 'order',
      pricingRevision: json['pricingRevision']?.toString() ?? '',
      itemPricesValidUntil: DateTime.tryParse(
        json['itemPricesValidUntil']?.toString() ?? '',
      ),
      itemPrices:
          (json['itemPrices'] as List? ?? const [])
              .whereType<Map>()
              .map((v) => MenuUnitPrice.fromJson(Map<String, dynamic>.from(v)))
              .whereType<MenuUnitPrice>()
              .toList(),
      terms: DiscountTerms.fromJson(json),
      discovery:
          json['discovery'] is Map<String, dynamic>
              ? StoreDiscountDiscovery.fromJson(json['discovery'])
              : null,
      discountId: (json['discountId'] ?? json['id'] ?? '').toString(),
      businessId: (json['businessId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      imageUrl:
          (json['imageUrl'] ?? json['image_url'] ?? json['image'])?.toString(),
      type: (json['type'] ?? '').toString(),
      value: double.tryParse(json['value']?.toString() ?? '') ?? 0,
      applicability: (json['applicability'] ?? 'allItems').toString(),
      applicableItemIds:
          (json['applicable_item_ids'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          (json['applicableItemIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      minimumOrderAmount:
          double.tryParse(
            (json['minimum_order_amount'] ?? json['minimumOrderAmount'])
                    ?.toString() ??
                '',
          ) ??
          0,
      validFrom: DateTime.tryParse(
        (json['valid_from'] ?? json['validFrom'] ?? '').toString(),
      ),
      validTo: DateTime.tryParse(
        (json['valid_to'] ?? json['validTo'] ?? '').toString(),
      ),
    );
  }

  StoreDiscount withItemPrices(
    List<MenuUnitPrice> prices, {
    DateTime? validUntil,
  }) => StoreDiscount(
    discountId: discountId,
    businessId: businessId,
    title: title,
    description: description,
    imageUrl: imageUrl,
    type: type,
    value: value,
    calculationMode: calculationMode,
    pricingRevision: pricingRevision,
    itemPrices: prices,
    itemPricesValidUntil:
        validUntil != null &&
                (itemPricesValidUntil == null ||
                    validUntil.isBefore(itemPricesValidUntil!))
            ? validUntil
            : itemPricesValidUntil,
    applicability: applicability,
    applicableItemIds: applicableItemIds,
    minimumOrderAmount: minimumOrderAmount,
    validFrom: validFrom,
    validTo: validTo,
    terms: terms,
    discovery: discovery,
  );

  /// Matching for discovery only. Final eligibility and price remain server-owned.
  bool includesMenuItem({
    required String itemId,
    required String categoryId,
    required String branchId,
    required DateTime now,
  }) {
    if (businessId.isNotEmpty && businessId != branchId) return false;
    if (validFrom != null && now.isBefore(validFrom!)) return false;
    if (validTo != null && !now.isBefore(validTo!)) return false;
    if (!['percentage', 'fixedAmount'].contains(type) || value <= 0)
      return false;
    if (applicability == 'specificItems')
      return applicableItemIds.contains(itemId);
    if (applicability == 'specificCategories')
      return applicableCategoryIds.contains(categoryId);
    return false; // A basket-wide promotion is not a reduced item price.
  }

  /// Short Arabic label describing the discount value.
  String get displayValue {
    switch (type) {
      case 'percentage':
        return 'خصم ${formatDiscountNumber(value)}%${calculationMode == 'perItem' ? ' لكل قطعة' : ''}';
      case 'fixedAmount':
        return 'خصم ${formatDiscountNumber(value)} د.ع${calculationMode == 'perItem' ? ' لكل قطعة' : ''}';
      case 'freeDelivery':
        return 'توصيل مجاني';
      case 'buyXGetY':
      case 'conditional':
        return 'عرض خاص';
      default:
        return title;
    }
  }
}

typedef _WeeklyOfferWindow = ({int day, int start, int end});

class StoreDiscountDiscovery {
  final String area;
  final List<String> includedRegions, excludedRegions;
  final List<_WeeklyOfferWindow> _windows;
  final bool withinWeeklySchedule;
  final int? maxUnits;

  StoreDiscountDiscovery.fromJson(Map<String, dynamic> json)
    : area = json['area'] as String? ?? 'unknown',
      includedRegions =
          (json['includedRegions'] as List? ?? []).whereType<String>().toList(),
      excludedRegions =
          (json['excludedRegions'] as List? ?? []).whereType<String>().toList(),
      _windows =
          (json['weeklySchedule'] as List? ?? [])
              .whereType<Map>()
              .map(_readWindow)
              .whereType<_WeeklyOfferWindow>()
              .toList(),
      withinWeeklySchedule = json['withinWeeklySchedule'] != false,
      maxUnits = json['maxUnits'] as int?;

  List<String> get hours => _windows.map(_windowLabel).toList();

  static _WeeklyOfferWindow? _readWindow(Map window) {
    final day = window['day'];
    final start = window['startMinute'];
    final end = window['endMinute'];
    if (day is! int ||
        day < 1 ||
        day > 7 ||
        start is! int ||
        start < 0 ||
        start >= 1440 ||
        end is! int ||
        end < 0 ||
        end > 1440 ||
        start == end) {
      return null;
    }
    return (day: day, start: start, end: end);
  }

  // A display hint only. The quote service still decides eligibility.
  DateTime? nextWindowInBaghdad(DateTime now, {DateTime? offerEndsAt}) {
    const offset = Duration(hours: 3);
    final local = now.toUtc().add(offset);
    final midnight = DateTime.utc(local.year, local.month, local.day);
    final end = offerEndsAt?.toUtc().add(offset);
    DateTime? next;
    for (final window in _windows) {
      final daysAhead = (window.day - local.weekday) % 7;
      var start = midnight.add(
        Duration(days: daysAhead, minutes: window.start),
      );
      if (!start.isAfter(local)) start = start.add(const Duration(days: 7));
      if (end != null && !start.isBefore(end)) continue;
      if (next == null || start.isBefore(next)) next = start;
    }
    return next;
  }

  static String _windowLabel(_WeeklyOfferWindow window) {
    const days = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    String time(int minute) {
      final clock =
          '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
      const digits = '٠١٢٣٤٥٦٧٨٩';
      return clock.replaceAllMapped(
        RegExp(r'[0-9]'),
        (m) => digits[int.parse(m[0]!)],
      );
    }

    return '${days[window.day - 1]} ${time(window.start)}–${time(window.end)}${window.end < window.start ? ' (اليوم التالي)' : ''}';
  }

  String? get regionTerms {
    if (area == 'unrestricted') return null;
    return [
      if (includedRegions.isNotEmpty)
        'للتوصيل داخل ${includedRegions.join('، ')}',
      if (excludedRegions.isNotEmpty) 'باستثناء ${excludedRegions.join('، ')}',
      if (includedRegions.isEmpty && excludedRegions.isEmpty)
        'لمناطق توصيل محددة',
    ].join(' • ');
  }

  String? get currentRestriction =>
      area == 'outside'
          ? 'العرض غير متاح لعنوان التوصيل الحالي'
          : !withinWeeklySchedule
          ? 'العرض متاح في أوقات محددة'
          : null;
}

class MenuUnitPrice {
  final String productId;
  final int originalFils, netFils;
  const MenuUnitPrice(this.productId, this.originalFils, this.netFils);
  static MenuUnitPrice? fromJson(Map<String, dynamic> json) {
    final original = json['originalUnitFils'], net = json['netUnitFils'];
    if (json['productId'] is! String ||
        original is! int ||
        net is! int ||
        original <= 0 ||
        net < 0 ||
        net >= original)
      return null;
    return MenuUnitPrice(json['productId'], original, net);
  }
}
