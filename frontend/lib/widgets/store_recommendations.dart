import 'restaurant_layout.dart';
import 'package:flutter/material.dart';

import '../models/recommendation_cart_reference.dart';
import '../models/product_model.dart';
import 'restaurant_menu_components.dart';
import 'recommendation_exposure.dart';

class StoreRecommendations extends StatefulWidget {
  const StoreRecommendations({
    super.key,
    required this.data,
    required this.products,
    required this.canAdd,
    this.activeDealProductIds = const {},
    required this.onOpen,
    required this.onAdd,
    required this.badge,
    this.onRecommendationEvent,
    this.recommendationSession,
  });

  final Map<String, dynamic> data;
  final Map<String, ProductModel> products;
  final bool canAdd;
  final Set<String> activeDealProductIds;
  final void Function(
    ProductModel, {
    VoidCallback? onAdded,
    RecommendationCartReference? recommendation,
  }) onOpen,
      onAdd;
  final Widget? Function(ProductModel) badge;

  final ValueChanged<RecommendationEvent>? onRecommendationEvent;
  final String? recommendationSession;

  @override
  State<StoreRecommendations> createState() => _StoreRecommendationsState();
}

class _StoreRecommendationsState extends State<StoreRecommendations> {
  RecommendationExposureTracker? _tracker;
  Map<String, dynamic> get data => widget.data;

  @override
  void initState() {
    super.initState();
    _syncTracker();
  }

  @override
  void didUpdateWidget(StoreRecommendations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data['requestId'] != data['requestId']) {
      _tracker?.dispose();
      _tracker = null;
    }
    _syncTracker();
  }

  void _syncTracker() {
    if (widget.onRecommendationEvent != null) {
      _tracker ??= RecommendationExposureTracker(
        (event) => widget.onRecommendationEvent?.call(event),
      );
    } else {
      _tracker?.dispose();
      _tracker = null;
    }
  }

  @override
  void dispose() {
    _tracker?.dispose();
    super.dispose();
  }

  static const _titles = {
    'popular': ('الأكثر طلبًا', 'Most ordered'),
    'suggested': ('نقترح عليك', 'Suggested for you'),
    'deals': ('عروض على الأصناف', 'Item offers'),
    'value': ('خيارات بسعر مناسب', 'Good value'),
    'new': ('أضيف حديثًا', 'Recently added'),
    'trending': ('رائج هذا الأسبوع', 'Trending this week'),
  };

  @override
  Widget build(BuildContext context) {
    final sections = data['sections'];
    if (sections is! List || sections.isEmpty) return const SizedBox.shrink();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final allLabel = arabic ? 'عرض الكل' : 'See all';
    return RestaurantContentFrame(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final (min, max) =
              w < 600
                  ? (122.0, 176.0)
                  : w < 1024
                  ? (160.0, 210.0)
                  : (185.0, 225.0);
          final cardWidth =
              (w /
                      (w < 600
                          ? 2.65
                          : w < 1024
                          ? 4.0
                          : 5.4))
                  .clamp(min, max)
                  .toDouble();
          return Column(
            children: [
              for (final section in sections.take(3))
                if (section is Map)
                  if (_titles[section['titleKey']] case final title?)
                    _rail(
                      context,
                      section,
                      arabic ? title.$1 : title.$2,
                      allLabel,
                      cardWidth,
                    ),
            ],
          );
        },
      ),
    );
  }

  Widget _rail(
    BuildContext context,
    Map section,
    String title,
    String allLabel,
    double width,
  ) {
    final rawPreview = section['previewIds'];
    final rawItems = section['items'];
    if (rawPreview is! List || rawItems is! List) {
      return const SizedBox.shrink();
    }
    ProductModel? productFor(Object? id) {
      if (id is! String ||
          (section['sectionId'] == 'deals' &&
              !widget.activeDealProductIds.contains(id))) {
        return null;
      }
      return widget.products[id];
    }

    final preview =
        rawPreview.map(productFor).whereType<ProductModel>().take(6).toList();
    final all =
        rawItems
            .whereType<Map>()
            .map((item) => productFor(item['productId']))
            .whereType<ProductModel>()
            .take(20)
            .toList();
    if (preview.length < 2) return const SizedBox.shrink();
    final placements = <String, RecommendationPlacement>{
      if (_tracker != null &&
          data['requestId'] is String &&
          data['branchId'] is String &&
          data['policyVersion'] is int &&
          data['rankingVersion'] is int &&
          section['sectionId'] is String)
        for (final item in rawItems.whereType<Map>())
          if (item['productId'] is String && item['rank'] is int)
            item['productId'] as String: RecommendationPlacement(
              requestId: data['requestId'],
              branchId: data['branchId'],
              sectionId: section['sectionId'],
              productId: item['productId'],
              rank: item['rank'],
              policyVersion: data['policyVersion'],
              rankingVersion: data['rankingVersion'],
            ),
    };
    final layout = RestaurantLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: layout.sectionGap,
        bottom: layout.sectionGap,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: layout.sectionTitle,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (all.length > preview.length)
                TextButton(
                  onPressed: () => _showAll(context, title, all, placements),
                  child: Text(allLabel),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            key: PageStorageKey(
              'recommendations-${data['branchId']}-${section['sectionId']}',
            ),
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, product) in preview.indexed) ...[
                  if (index > 0) SizedBox(width: layout.sectionGap),
                  SizedBox(
                    width: width,
                    child: _card(product, placements[product.id]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    ProductModel product,
    RecommendationPlacement? placement, {
    VoidCallback? close,
  }) {
    final tracker = _tracker;
    final report = widget.onRecommendationEvent;
    VoidCallback? onCartAction(RecommendationAction action) =>
        placement == null || report == null
            ? null
            : () => report(
              RecommendationEvent(action, placement, DateTime.now().toUtc()),
            );
    final onAdded = onCartAction(RecommendationAction.cartAdd);
    RecommendationCartReference? recommendation() =>
        placement == null || widget.recommendationSession == null
            ? null
            : RecommendationCartReference.read(
              {
                'receipt': widget.data['eventReceipt'],
                'session': widget.recommendationSession,
                'sectionId': placement.sectionId,
                'rank': placement.rank,
              },
              branchId: placement.branchId,
              productId: placement.productId,
              now: DateTime.now(),
            );
    final card = RestaurantProductCard(
      product: product,
      available: widget.canAdd,
      offerBadge: widget.badge(product),
      onDetails: () {
        if (placement != null) tracker?.click(placement);
        close?.call();
        widget.onOpen(
          product,
          onAdded: onAdded,
          recommendation: recommendation(),
        );
      },
      onAdd:
          () => widget.onAdd(
            product,
            onAdded: onAdded,
            recommendation: recommendation(),
          ),
    );
    if (tracker == null || placement == null) return card;
    return RecommendationExposure(
      tracker: tracker,
      placement: placement,
      child: card,
    );
  }

  void _showAll(
    BuildContext context,
    String title,
    List<ProductModel> all,
    Map<String, RecommendationPlacement> placements,
  ) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 960),
      builder:
          (sheetContext) => FractionallySizedBox(
            heightFactor: .88,
            child: LayoutBuilder(
              builder: (_, constraints) {
                final w = constraints.maxWidth - 32;
                final columns =
                    w < 270
                        ? 1
                        : w < 530
                        ? 2
                        : w < 750
                        ? 3
                        : 4;
                final cardWidth = (w - (columns - 1) * 12) / columns;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 16,
                      children: [
                        for (final product in all)
                          SizedBox(
                            width: cardWidth,
                            child: _card(
                              product,
                              placements[product.id],
                              close: () => Navigator.pop(sheetContext),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
    );
  }
}
