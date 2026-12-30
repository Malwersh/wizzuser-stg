import 'restaurant_layout.dart';
import '../services/restaurant_availability_service.dart';
import '../utils/currency_format.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'menu_item_price.dart';
import 'storefront_value.dart';
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../models/store.dart';
import '../models/product_model.dart';
import '../models/store_discount.dart';

class RestaurantHeroDetails extends StatelessWidget {
  final Store store;
  final bool overImage;
  final VoidCallback onDetails;
  final String? ratingOverride;
  final String? reviewsOverride;
  final String? addressOverride;
  final RestaurantDisplayStatus? displayStatus;
  const RestaurantHeroDetails({
    super.key,
    required this.store,
    required this.onDetails,
    this.overImage = false,
    this.ratingOverride,
    this.reviewsOverride,
    this.addressOverride,
    this.displayStatus,
  });
  @override
  Widget build(BuildContext context) {
    final layout = RestaurantLayout.of(context);
    final ink = overImage ? Colors.white : const Color(0xFF00296B);
    final muted = overImage ? Colors.white70 : const Color(0xFF647184);
    final rating = ratingOverride ?? store.ratingLabel;
    final reviews = reviewsOverride ?? store.reviews;
    final address = addressOverride ?? store.address;
    return Padding(
      padding: EdgeInsets.only(top: 4, bottom: layout.sectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: layout.logo,
                height: layout.logo,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F5F8),
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                child:
                    store.logoUrl.isEmpty
                        ? Icon(Icons.restaurant_rounded, color: ink)
                        : Image.network(
                          store.logoUrl,
                          fit: BoxFit.cover,
                          errorBuilder:
                              (_, __, ___) =>
                                  Icon(Icons.restaurant_rounded, color: ink),
                        ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      store.name,
                      style: TextStyle(
                        fontSize: layout.storeTitle,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                        color: ink,
                      ),
                    ),
                    if (store.categoryLabelAr != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        store.categoryLabelAr!,
                        style: TextStyle(
                          fontSize: layout.secondary + 1,
                          color: muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: onDetails,
                tooltip: 'معلومات المطعم',
                icon: Icon(
                  Icons.info_outline_rounded,
                  color: ink,
                  size: layout.icon + 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.star_rounded, color: ink, size: layout.icon - 2),
                    Text(
                      arabicNumericLabel(rating),
                      style: TextStyle(
                        fontSize: layout.body,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    if (int.tryParse(reviews) != null && int.parse(reviews) > 0)
                      Text(
                        '(${arabicNumericLabel(reviews)} تقييم)',
                        style: TextStyle(fontSize: layout.secondary),
                      ),
                  ],
                ),
              ),
              if (displayStatus case final status?)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: switch (status) {
                      RestaurantDisplayStatus.open => const Color(0xFF23744C),
                      RestaurantDisplayStatus.busy => const Color(0xFF984A18),
                      RestaurantDisplayStatus.closed => const Color(0xFFC62828),
                      RestaurantDisplayStatus.unavailable => const Color(
                        0xFF536175,
                      ),
                    },
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    status.label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: layout.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          if (address.isNotEmpty)
            InkWell(
              onTap: onDetails,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: layout.icon - 4,
                      color: muted,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        address,
                        style: TextStyle(fontSize: layout.secondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(Icons.route_outlined, size: layout.icon - 4, color: muted),
                const SizedBox(width: 5),
                Flexible(
                  child: StorefrontValue(
                    branchId: store.id,
                    field: StorefrontField.distance,
                    items: const [],
                    style: TextStyle(
                      fontSize: layout.body,
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class RestaurantSummaryCard extends StatelessWidget {
  final Store store;
  final VoidCallback onDetails;
  final String? ratingOverride;
  final String? reviewsOverride;
  const RestaurantSummaryCard({
    super.key,
    required this.store,
    required this.onDetails,
    this.ratingOverride,
    this.reviewsOverride,
  });
  @override
  Widget build(BuildContext context) {
    final layout = RestaurantLayout.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE6E9EE)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context);
          final stackMetrics =
              constraints.maxWidth < scale.scale(layout.metricValue) * 15;
          final metrics = [
            _metric(
              layout,
              'رسوم التوصيل',
              StorefrontField.fee,
              Icons.delivery_dining_rounded,
            ),
            StorefrontMinimum(
              branchId: store.id,
              metricLayout: true,
              metricSize: layout.metricValue,
              metricLabelSize: layout.secondary,
            ),
            _metric(
              layout,
              'وقت التحضير',
              StorefrontField.preparation,
              Icons.restaurant_outlined,
            ),
          ];
          if (stackMetrics) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < metrics.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, color: Color(0xFFE6E9EE)),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: metrics[index],
                  ),
                ],
              ],
            );
          }
          return Padding(
            padding: EdgeInsets.symmetric(vertical: layout.tablet ? 17 : 13),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  for (var index = 0; index < metrics.length; index++) ...[
                    if (index > 0)
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: Color(0xFFE6E9EE),
                      ),
                    Expanded(child: metrics[index]),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _metric(
    RestaurantLayout layout,
    String title,
    StorefrontField field,
    IconData icon,
  ) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      StorefrontValue(
        branchId: store.id,
        field: field,
        initialPreparationMinutes: store.averagePreparationMinutes,
        style: TextStyle(
          fontSize: layout.metricValue,
          fontWeight: FontWeight.w700,
          color: Color(0xFF00296B),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: layout.secondary + 3,
            color: const Color(0xFF647184),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: layout.secondary,
                color: Color(0xFF647184),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Shared image and add control for both horizontal cards and vertical menu rows.
class RestaurantProductPhoto extends StatelessWidget {
  final ProductModel product;
  final Widget? offerBadge;
  final bool available;
  final VoidCallback onAdd;
  final VoidCallback? onRemove;
  final int quantity;
  final bool square;
  final bool compact;
  const RestaurantProductPhoto({
    super.key,
    required this.product,
    this.offerBadge,
    required this.available,
    required this.onAdd,
    this.onRemove,
    this.quantity = 0,
    this.square = false,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: square ? 1 : 1.12,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(square ? 14 : 16),
          child: ColoredBox(
            color: const Color(0xFFF1F3F6),
            child:
                product.imageUrl.isEmpty
                    ? const Icon(
                      Icons.restaurant_outlined,
                      color: Color(0xFF8B97A8),
                      size: 32,
                    )
                    : Image.network(
                      product.imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder:
                          (_, __, ___) => const Icon(
                            Icons.restaurant_outlined,
                            color: Color(0xFF8B97A8),
                            size: 32,
                          ),
                    ),
          ),
        ),
        if (!available)
          ClipRRect(
            borderRadius: BorderRadius.circular(square ? 14 : 16),
            child: const ColoredBox(color: Color(0x88FFFFFF)),
          ),
        if (offerBadge != null)
          PositionedDirectional(
            start: 6,
            end: 6,
            top: 6,
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: offerBadge,
            ),
          ),
        if (square && available && quantity > 0 && onRemove != null)
          PositionedDirectional(
            end: 4,
            bottom: 4,
            child: Material(
              borderRadius: BorderRadius.circular(9),
              color: Colors.white,
              elevation: 2,
              shadowColor: const Color(0x30182F48),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _quantityButton(context, Icons.remove_rounded, onRemove!),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      maxWidth: 25,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        NumberFormat.decimalPattern(
                          Localizations.maybeLocaleOf(context)?.languageCode,
                        ).format(quantity),
                        style: const TextStyle(
                          color: Color(0xFF132C45),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  _quantityButton(context, Icons.add_rounded, onAdd),
                ],
              ),
            ),
          )
        else if (!square || available)
          PositionedDirectional(
            end: square ? 7 : 8,
            bottom: square ? 7 : 8,
            child: Material(
              color: Colors.white,
              elevation: 2,
              shadowColor: const Color(0x3000296B),
              shape: const CircleBorder(),
              child: IconButton(
                tooltip:
                    square
                        ? _actionLabel(
                          context,
                          'إضافة إلى السلة',
                          'Add to cart',
                        )
                        : 'إضافة إلى السلة',
                onPressed: available ? onAdd : null,
                icon: const Icon(Icons.add_rounded),
                color: square ? const Color(0xFF0C3862) : AppColors.secondary,
                constraints: BoxConstraints.tightFor(
                  width: square && !compact ? 44 : 40,
                  height: square && !compact ? 44 : 40,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _quantityButton(
    BuildContext context,
    IconData icon,
    VoidCallback tap,
  ) {
    final add = icon == Icons.add_rounded;
    final size = Size(compact ? 28 : 32, compact ? 34 : 36);
    return SizedBox.fromSize(
      size: size,
      child: IconButton(
        icon: Icon(icon, size: 18),
        color: const Color(0xFF132C45),
        tooltip:
            add
                ? _actionLabel(context, 'زيادة الكمية', 'Increase quantity')
                : _actionLabel(context, 'إنقاص الكمية', 'Decrease quantity'),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        padding: EdgeInsets.zero,
        onPressed: tap,
      ),
    );
  }
}

String _actionLabel(BuildContext context, String ar, String en) =>
    Localizations.maybeLocaleOf(context)?.languageCode == 'ar' ? ar : en;

class RestaurantProductCard extends StatelessWidget {
  final ProductModel product;
  final Widget? offerBadge;
  final bool available, showDescription;
  final VoidCallback onDetails;
  final VoidCallback onAdd;
  final String? unavailableReason;
  const RestaurantProductCard({
    super.key,
    required this.product,
    this.offerBadge,
    this.showDescription = false,
    required this.available,
    required this.onDetails,
    required this.onAdd,
    this.unavailableReason,
  });
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: available ? onDetails : null,
    borderRadius: BorderRadius.circular(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RestaurantProductPhoto(
          product: product,
          offerBadge: offerBadge,
          available: available,
          onAdd: onAdd,
        ),
        const SizedBox(height: 9),
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            height: 1.4,
            color: Color(0xFF172338),
          ),
        ),
        if (showDescription && product.description.isNotEmpty)
          Text(
            product.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF687986),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        const SizedBox(height: 4),
        MenuItemPrice(
          branch: product.businessId,
          product: product.id,
          original: product.price,
          showOfferCondition: showDescription,
        ),
        if (!available)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              unavailableReason ?? 'غير متاح حالياً',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Color(0xFF697587)),
            ),
          ),
      ],
    ),
  );
}

/// Keep dishes in aligned rows, including when one card wraps onto more lines.
class RestaurantMenuRows extends StatelessWidget {
  const RestaurantMenuRows({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = RestaurantLayout.menuColumns(width);
      if (width >= 552 && itemCount == 1) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              width: RestaurantLayout.singleDishWidth(width),
              child: itemBuilder(context, 0),
            ),
          ),
        );
      }
      final gap = columns == 3 ? 26.0 : 22.0;
      return Column(
        children: [
          for (var start = 0; start < itemCount; start += columns) ...[
            if (start > 0) const Divider(height: 1, color: Color(0xFFEDF0F2)),
            Padding(
              padding: EdgeInsets.symmetric(vertical: width < 552 ? 10 : 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) SizedBox(width: gap),
                    Expanded(
                      child:
                          start + column < itemCount
                              ? itemBuilder(context, start + column)
                              : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class RestaurantMenuTile extends StatelessWidget {
  final ProductModel product;
  final Widget? offerBadge;
  final bool available;
  final bool isBestseller;
  final bool detailsFirst, showOfferCondition;
  final String? unavailableReason;
  final VoidCallback onDetails;
  final String? ratingOverride;
  final String? reviewsOverride;
  final VoidCallback onAdd;
  final VoidCallback? onRemove;
  final int quantity;

  const RestaurantMenuTile({
    super.key,
    required this.product,
    this.offerBadge,
    required this.available,
    required this.onDetails,
    this.ratingOverride,
    this.reviewsOverride,
    required this.onAdd,
    this.unavailableReason,
    this.isBestseller = false,
    this.detailsFirst = false,
    this.quantity = 0,
    this.onRemove,
    this.showOfferCondition = false,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final compact = width <= 300;
      final relaxed = width >= 460;
      final menuNameSize =
          compact
              ? 19.0
              : relaxed
              ? 22.0
              : 21.0;
      final menuDescriptionSize = compact ? 13.0 : 15.0;
      final menuPriceSize = compact ? 16.0 : 18.0;
      final imageWidth =
          detailsFirst
              ? (width * .42)
                  .clamp(0.0, relaxed ? 154.0 : 142.0)
                  .roundToDouble()
              : width >= 330
              ? 165.0
              : width * .47;
      final direction = Directionality.of(context);
      return InkWell(
        onTap: available ? onDetails : null,
        borderRadius: BorderRadius.circular(16),
        child: Row(
          textDirection:
              detailsFirst
                  ? (direction == TextDirection.rtl
                      ? TextDirection.ltr
                      : TextDirection.rtl)
                  : direction,
          crossAxisAlignment:
              detailsFirst
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: imageWidth,
              child: RestaurantProductPhoto(
                product: product,
                offerBadge: detailsFirst ? null : offerBadge,
                square: detailsFirst,
                compact: compact,
                quantity: quantity,
                onRemove: onRemove,
                available: available,
                onAdd: onAdd,
              ),
            ),
            SizedBox(width: detailsFirst && relaxed ? 18 : 14),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: detailsFirst ? 0 : 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: detailsFirst ? null : 2,
                      overflow: detailsFirst ? null : TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: detailsFirst ? menuNameSize : 15,
                        fontWeight:
                            detailsFirst ? FontWeight.w800 : FontWeight.w700,
                        height: detailsFirst ? 1.28 : 1.4,
                        color:
                            detailsFirst
                                ? const Color(0xFF132C45)
                                : const Color(0xFF172338),
                      ),
                    ),
                    if (product.description.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: detailsFirst ? 5 : 6),
                        child: Text(
                          product.description,
                          maxLines: detailsFirst ? 2 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: detailsFirst ? menuDescriptionSize : 12,
                            height: 1.5,
                            color:
                                detailsFirst
                                    ? const Color(0xFF687781)
                                    : const Color(0xFF697587),
                          ),
                        ),
                      ),
                    SizedBox(height: detailsFirst ? 7 : 8),
                    MenuItemPrice(
                      branch: product.businessId,
                      product: product.id,
                      original: product.price,
                      showOfferCondition: showOfferCondition,
                      menuFontSize: detailsFirst ? menuPriceSize : null,
                    ),
                    if (detailsFirst && offerBadge != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: offerBadge!,
                      ),
                    if (!available)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          unavailableReason ??
                              (detailsFirst
                                  ? _actionLabel(
                                    context,
                                    'غير متوفر الآن',
                                    'Unavailable now',
                                  )
                                  : 'غير متاح حالياً'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF697587),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// بطاقة كوبون / عرض بنمط تذكرة مطابق لتصميم طلبات
class RestaurantCouponCard extends StatelessWidget {
  final StoreDiscount offer;
  final VoidCallback onTap;

  const RestaurantCouponCard({
    super.key,
    required this.offer,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isPercentage =
        offer.type == 'percentage' || offer.title.contains('%');

    return Container(
      width: 250,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe8eaed)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Icon badge
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color:
                          isPercentage
                              ? const Color(0xffe8f5e9)
                              : const Color(0xfffff3e0),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isPercentage
                          ? Icons.percent_rounded
                          : Icons.confirmation_number_outlined,
                      color:
                          isPercentage
                              ? const Color(0xff2e7d32)
                              : const Color(0xffe65100),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          offer.title.isNotEmpty
                              ? offer.title
                              : offer.displayValue,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xff1a1a1a),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          offer.termsSummary.isNotEmpty
                              ? offer.termsSummary
                              : (offer.description.isNotEmpty
                                  ? offer.description
                                  : offer.displayValue),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const Divider(height: 1, color: Color(0xfff0f0f0)),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  isPercentage ? 'المزيد من التفاصيل' : 'تطبيق العرض',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isPercentage ? Colors.black87 : AppColors.primary,
                    decoration: isPercentage ? TextDecoration.underline : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
