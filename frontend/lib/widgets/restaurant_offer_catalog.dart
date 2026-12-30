import 'restaurant_layout.dart';
import 'package:flutter/material.dart';
import '../models/store_offer_slot.dart';
import '../utils/currency_format.dart';

const _navy = Color(0xFF0B3054);
const _blue = Color(0xFF235C86);
const _muted = Color(0xFF526B80);
const _line = Color(0xFFE0E6EB);
const _yellow = Color(0xFFFFCB27);

String offerText(BuildContext context, String ar, String en) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

String _count(BuildContext context, int count) =>
    offerText(context, formatArabicNumber(count), '$count');

enum _OfferGroup { all, items, order, gift, delivery }

_OfferGroup _group(StoreOffer offer) {
  if (offer.kind == 'delivery') return _OfferGroup.delivery;
  if (offer.kind == 'gift' || offer.type == 'gift') return _OfferGroup.gift;
  if (offer.kind == 'items') return _OfferGroup.items;
  return _OfferGroup.order;
}

String _groupName(BuildContext context, _OfferGroup group) => switch (group) {
  _OfferGroup.all => offerText(context, 'الكل', 'All'),
  _OfferGroup.items => offerText(context, 'الأصناف', 'Items'),
  _OfferGroup.order => offerText(context, 'الطلب', 'Order'),
  _OfferGroup.gift => offerText(context, 'الهدايا', 'Gifts'),
  _OfferGroup.delivery => offerText(context, 'التوصيل', 'Delivery'),
};

IconData _offerIcon(StoreOffer offer) => switch (_group(offer)) {
  _OfferGroup.delivery => Icons.delivery_dining_outlined,
  _OfferGroup.gift => Icons.card_giftcard_outlined,
  _ => Icons.local_offer_outlined,
};

String offerHeadline(BuildContext context, StoreOffer offer) {
  final fixed = formatIqd(offer.value).replaceAll('د.ع', 'IQD');
  final arabic = arabicNumericLabel(offer.headline);
  return switch (offer.type) {
    'buyGet' || 'buyXGetY' => offerText(context, 'اشترِ واحصل', 'Buy and get'),
    'gift' => offerText(context, 'هدية مع الطلب', 'Gift with order'),
    'bundle' ||
    'mealBundle' => offerText(context, 'باقة بسعر خاص', 'Meal bundle'),
    _ when offer.freeDelivery => offerText(context, arabic, 'Free delivery'),
    'DELIVERY_AMOUNT' => offerText(context, arabic, 'Save $fixed on delivery'),
    'percentage' => offerText(context, arabic, '${offer.displayValue}% off'),
    'fixedAmount' || 'fixed' => offerText(context, arabic, 'Save $fixed'),
    _ =>
      offer.title.isEmpty
          ? offerText(context, 'عرض المطعم', 'Restaurant offer')
          : offer.title,
  };
}

String? offerRestriction(BuildContext context, StoreOffer offer) {
  final discovery = offer.discovery;
  if (discovery?.area == 'outside') {
    return offerText(
      context,
      'العرض غير متاح لعنوان التوصيل الحالي',
      'Unavailable for your delivery address',
    );
  }
  if (discovery?.withinWeeklySchedule == false) {
    return offerText(
      context,
      'العرض متاح في أوقات محددة',
      'Available at selected times',
    );
  }
  return null;
}

String? offerNextScheduleLabel(BuildContext context, StoreOffer offer) {
  final discovery = offer.discovery;
  if (discovery == null ||
      discovery.area == 'outside' ||
      discovery.withinWeeklySchedule) {
    return null;
  }
  final next = discovery.nextWindowInBaghdad(
    DateTime.now(),
    offerEndsAt: offer.endAt,
  );
  if (next == null) return null;
  final locale = MaterialLocalizations.of(context);
  final when =
      '${locale.formatShortDate(next)} · '
      '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(next))}';
  return offerText(
    context,
    'الموعد المجدول التالي ${arabicNumericLabel(when)} بتوقيت بغداد',
    'Next scheduled time $when (Baghdad time)',
  );
}

String _offerMoney(BuildContext context, num amount) => offerText(
  context,
  formatIqd(amount, arabic: true),
  formatIqd(amount).replaceAll('د.ع', 'IQD'),
);

String offerConditions(
  BuildContext context,
  StoreOffer offer, {
  bool full = false,
}) {
  final discovery = offer.discovery;
  final minimum = offer.minimumOrder;
  final maximum = offer.maximumSavings;
  return [
    if (_group(offer) == _OfferGroup.items)
      offerText(context, 'على أصناف محددة', 'Selected items'),
    if (minimum > 0)
      offerText(
        context,
        'للطلبات من ${_offerMoney(context, minimum)}',
        'Orders from ${_offerMoney(context, minimum)}',
      ),
    if (maximum != null)
      offerText(
        context,
        'حتى ${_offerMoney(context, maximum)}',
        'Up to ${_offerMoney(context, maximum)}',
      ),
    if (offer.terms.firstOrderOnly)
      offerText(context, 'لأول طلب فقط', 'First order only'),
    if (offer.terms.newCustomerOnly && !offer.terms.firstOrderOnly)
      offerText(context, 'للزبائن الجدد فقط', 'New customers only'),
    if (discovery != null && discovery.includedRegions.isNotEmpty)
      offerText(
        context,
        'للتوصيل داخل ${discovery.includedRegions.join('، ')}',
        'Delivery to ${discovery.includedRegions.join(', ')}',
      ),
    if (discovery != null && discovery.excludedRegions.isNotEmpty)
      offerText(
        context,
        'باستثناء ${discovery.excludedRegions.join('، ')}',
        'Excludes ${discovery.excludedRegions.join(', ')}',
      ),
    if (discovery != null && discovery.hours.isNotEmpty)
      full
          ? offerText(
            context,
            '${discovery.hours.join('، ')} بتوقيت بغداد',
            '${discovery.hours.join(', ')} (Baghdad time)',
          )
          : offerText(context, 'في أوقات محددة', 'Selected times'),
  ].join(' · ');
}

class RestaurantOfferTerms extends StatelessWidget {
  const RestaurantOfferTerms({super.key, required this.offer});

  final StoreOffer offer;

  @override
  Widget build(BuildContext context) {
    final discovery = offer.discovery;
    final terms = offer.terms;
    final minimum = offer.minimumOrder;
    final maximum = offer.maximumSavings;
    final shortTerms = [
      if (maximum != null)
        offerText(
          context,
          'أقصى توفير ${_offerMoney(context, maximum)}',
          'Maximum savings ${_offerMoney(context, maximum)}',
        ),
      if (minimum > 0)
        offerText(
          context,
          'للطلبات من ${_offerMoney(context, minimum)}',
          'Orders from ${_offerMoney(context, minimum)}',
        ),
      if (terms.firstOrderOnly)
        offerText(context, 'لأول طلب فقط', 'First order only')
      else if (terms.newCustomerOnly)
        offerText(context, 'للزبائن الجدد فقط', 'New customers only'),
    ];
    final detailedTerms = offerText(
      context,
      arabicNumericLabel(offer.fullTerms),
      [
        offerConditions(context, offer, full: true),
        if (terms.singleUse || terms.perCustomerLimit == 1)
          'One use per customer'
        else if (terms.perCustomerLimit case final limit?)
          'Up to $limit uses per customer',
        if (terms.customerSegments.isNotEmpty &&
            !terms.customerSegments.contains('all'))
          'For eligible customers only',
        if (discovery?.maxUnits case final units?)
          'Up to $units items per order',
        if (offer.endAt case final end?)
          'Ends ${MaterialLocalizations.of(context).formatCompactDate(end.toUtc().add(const Duration(hours: 3)))} '
              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(end.toUtc().add(const Duration(hours: 3))))} (Baghdad time)',
        if (offer.benefit case final benefit?) ...[
          '${benefit.remaining} uses remaining',
          if (benefit.maximumRoadMeters > 0)
            'Delivery up to ${(benefit.maximumRoadMeters / 1000).toStringAsFixed(1)} km',
        ],
        if (offer.kind != 'delivery')
          'One merchandise offer per order. Discounts do not stack.',
      ].where((term) => term.isNotEmpty).join(' • '),
    );
    const style = TextStyle(height: 1.5, color: Color(0xFF526B80));
    if (shortTerms.isEmpty && detailedTerms.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (shortTerms.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(shortTerms.join(' · '), style: style),
        ],
        if (detailedTerms.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: Text(
              offerText(context, 'شروط العرض', 'Offer terms'),
              style: const TextStyle(
                color: Color(0xFF0B3054),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            children: [
              for (final term in detailedTerms.split(RegExp(r' [•·] ')))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(term, style: style),
                ),
            ],
          ),
      ],
    );
  }
}

class RestaurantOfferPhoto extends StatelessWidget {
  const RestaurantOfferPhoto({
    super.key,
    required this.offer,
    required this.width,
    required this.height,
  });
  final StoreOffer offer;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: const Color(0xFFEDF3F8),
      child: Center(child: Icon(_offerIcon(offer), color: _blue)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        height: height,
        child:
            offer.imageUrl.isEmpty
                ? fallback
                : Image.network(
                  offer.imageUrl,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => fallback,
                ),
      ),
    );
  }
}

/// The discovery results are supplied by the current store or selected item.
class RestaurantOfferCatalog extends StatefulWidget {
  const RestaurantOfferCatalog({
    super.key,
    this.itemName,
    required this.offers,
    required this.onClose,
    required this.onDetails,
    required this.onBrowse,
    required this.canBrowse,
  });

  final String? itemName;
  final List<StoreOffer> offers;
  final VoidCallback onClose;
  final ValueChanged<StoreOffer> onDetails, onBrowse;
  final bool Function(StoreOffer) canBrowse;

  @override
  State<RestaurantOfferCatalog> createState() => _RestaurantOfferCatalogState();
}

class _RestaurantOfferCatalogState extends State<RestaurantOfferCatalog> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  _OfferGroup _selected = _OfferGroup.all;
  int _limit = 12;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _applyFilters([_OfferGroup? group]) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _selected = group ?? _selected;
      _limit = 12;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final narrow = box.maxWidth < 348;
      final columns = box.maxWidth >= 712 ? 2 : 1;
      final groups = {_OfferGroup.all, ...widget.offers.map(_group)};
      final query = _search.text.trim().toLowerCase();
      final matches =
          widget.offers.where((offer) {
            if (_selected != _OfferGroup.all && _selected != _group(offer))
              return false;
            return query.isEmpty ||
                [
                  offer.title,
                  offerHeadline(context, offer),
                  offerConditions(context, offer),
                  offer.description,
                ].any((value) => value.toLowerCase().contains(query));
          }).toList();
      final visible = matches.take(_limit).toList();
      final count = _count(context, widget.offers.length);
      final name = widget.itemName;
      final title =
          name == null
              ? offerText(
                context,
                'عروض المطعم · $count',
                'Restaurant offers · $count',
              )
              : offerText(context, 'عروض $name', '$name offers');
      final resultCount = _count(context, matches.length);
      final gap = columns == 2 ? 13.0 : 10.0;
      final controls = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('restaurant-offer-search'),
            controller: _search,
            onChanged: (_) => _applyFilters(),
            style: const TextStyle(color: _navy, fontSize: 15),
            decoration: InputDecoration(
              hintText: offerText(context, 'ابحث في العروض', 'Search offers'),
              prefixIcon: const Icon(Icons.search, size: 20, color: _muted),
              suffixIcon:
                  query.isEmpty
                      ? null
                      : IconButton(
                        tooltip: offerText(
                          context,
                          'مسح البحث',
                          'Clear search',
                        ),
                        onPressed: () {
                          _search.clear();
                          _applyFilters();
                        },
                        icon: const Icon(Icons.close, size: 18, color: _blue),
                      ),
              filled: true,
              fillColor: const Color(0xFFF1F4F7),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final group in _OfferGroup.values.where(groups.contains))
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      showCheckmark: false,
                      selected: _selected == group,
                      onSelected: (_) => _applyFilters(group),
                      selectedColor: const Color(0xFFFFF2BF),
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color:
                            _selected == group
                                ? const Color(0xFFF1CA55)
                                : _line,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                      label: Text(_groupName(context, group)),
                      labelStyle: TextStyle(
                        fontSize: narrow ? 13 : 14,
                        color: _selected == group ? _navy : _muted,
                        fontWeight:
                            _selected == group
                                ? FontWeight.w700
                                : FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
      final scrollControls =
          box.maxHeight < 400 ||
          MediaQuery.textScalerOf(context).scale(16) > 25;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 21,
                      height: 1.45,
                      color: _navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: offerText(context, 'إغلاق', 'Close'),
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, color: _navy),
                ),
              ],
            ),
            if (name == null && !scrollControls) controls,
            Flexible(
              child: CustomScrollView(
                shrinkWrap: true,
                key: const Key('restaurant-offer-results'),
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (name == null && scrollControls)
                    SliverToBoxAdapter(child: controls),
                  if (name == null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            offerText(
                              context,
                              '$resultCount ${matches.length == 1 ? 'عرض' : 'عروض'}',
                              '$resultCount ${matches.length == 1 ? 'offer' : 'offers'}',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: _muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          offerText(
                            context,
                            'لا توجد عروض مطابقة',
                            'No matching offers',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: _muted),
                        ),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: (visible.length + columns - 1) ~/ columns,
                    itemBuilder:
                        (context, row) => Padding(
                          padding: EdgeInsets.only(bottom: gap),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (
                                var column = 0;
                                column < columns;
                                column++
                              ) ...[
                                if (column > 0) SizedBox(width: gap),
                                Expanded(
                                  child:
                                      row * columns + column < visible.length
                                          ? _card(
                                            visible[row * columns + column],
                                            narrow,
                                            columns > 1,
                                          )
                                          : const SizedBox.shrink(),
                                ),
                              ],
                            ],
                          ),
                        ),
                  ),
                  if (matches.length > visible.length)
                    SliverToBoxAdapter(
                      child: OutlinedButton.icon(
                        onPressed: () => setState(() => _limit += 12),
                        icon: const Icon(Icons.keyboard_arrow_down),
                        label: Text(
                          offerText(
                            context,
                            'عرض المزيد (${_count(context, matches.length - visible.length)})',
                            'Show more (${matches.length - visible.length})',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _card(StoreOffer offer, bool narrow, bool wide) {
    final text = offerHeadline(context, offer);
    final conditions = offerConditions(context, offer);
    final restriction = offerRestriction(context, offer);
    final photo =
        narrow
            ? 63.0
            : wide
            ? 84.0
            : 76.0;
    final browse = widget.canBrowse(offer);
    return Container(
      padding: EdgeInsets.all(
        narrow
            ? 9
            : wide
            ? 14
            : 12,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => widget.onDetails(offer),
            child: Row(
              children: [
                RestaurantOfferPhoto(offer: offer, width: photo, height: photo),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text,
                        style: TextStyle(
                          fontSize:
                              narrow
                                  ? 15
                                  : wide
                                  ? 17
                                  : 16,
                          color: _navy,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (offer.title.isNotEmpty &&
                          offer.title.trim() != text.trim())
                        Text(
                          offer.title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF466077),
                            height: 1.45,
                          ),
                        ),
                      if (conditions.isNotEmpty)
                        Text(
                          conditions,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: _muted,
                            height: 1.5,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left
                      : Icons.chevron_right,
                  size: 16,
                  color: const Color(0xFF7990A2),
                ),
              ],
            ),
          ),
          if (restriction != null)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: RestaurantOfferNotice(text: restriction),
            ),
          const Divider(height: 13, color: Color(0xFFEDF0F3)),
          Wrap(
            alignment:
                browse ? WrapAlignment.spaceBetween : WrapAlignment.start,
            spacing: 6,
            children: [
              if (browse)
                TextButton.icon(
                  onPressed: () => widget.onBrowse(offer),
                  icon: const Icon(Icons.restaurant_menu, size: 16),
                  label: Text(offerText(context, 'شاهد الأصناف', 'See items')),
                ),
              TextButton(
                onPressed: () => widget.onDetails(offer),
                child: Text(
                  browse
                      ? offerText(context, 'التفاصيل', 'Details')
                      : offerText(context, 'تفاصيل العرض', 'Offer details'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RestaurantOfferNotice extends StatelessWidget {
  const RestaurantOfferNotice({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8E2),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, color: Color(0xFF73551A), size: 16),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFF73551A),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}

class RestaurantOfferFolio extends StatelessWidget {
  const RestaurantOfferFolio({
    super.key,
    required this.title,
    required this.offers,
    this.onShowAll,
    required this.onDetails,
  });
  final String title;
  final List<StoreOffer> offers;
  final VoidCallback? onShowAll;
  final ValueChanged<StoreOffer> onDetails;

  @override
  Widget build(BuildContext context) => RestaurantContentFrame(
    child: LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final layout = RestaurantLayout.of(context);
        final priority = offers.where(
          (o) => o.kind == 'order' || o.kind == 'delivery',
        );
        final first =
            priority
                .where((o) => offerRestriction(context, o) == null)
                .firstOrNull ??
            priority.firstOrNull ??
            offers.first;
        final rest = offers.where((o) => o.key != first.key);
        final second =
            rest.where((o) => o.kind == 'delivery').firstOrNull ??
            rest.where((o) => o.kind == 'order').firstOrNull ??
            rest.firstOrNull;
        final shown = [first, if (second != null) second];
        final tiles = [
          for (final offer in shown)
            _folioCard(
              context,
              offer,
              layout: layout,
              first: offer.key == first.key,
            ),
        ];
        return Padding(
          padding: EdgeInsets.only(top: layout.sectionGap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: _navy,
                        fontSize: layout.sectionTitle,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (onShowAll != null)
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: onShowAll,
                          child: Text(
                            offerText(
                              context,
                              'عرض الكل (${_count(context, offers.length)})',
                              'View all (${offers.length})',
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (layout.tablet)
                Row(
                  children: [
                    for (var i = 0; i < tiles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 13),
                      Expanded(child: tiles[i]),
                    ],
                  ],
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < tiles.length; i++) ...[
                        if (i > 0) const SizedBox(width: 11),
                        SizedBox(
                          width: width.clamp(0.0, 306.0) * .88,
                          child: tiles[i],
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 13),
              const Divider(height: 1, color: Color(0xFFE8EDF0)),
            ],
          ),
        );
      },
    ),
  );

  Widget _folioCard(
    BuildContext context,
    StoreOffer offer, {
    required bool first,
    required RestaurantLayout layout,
  }) {
    final conditions = offerConditions(context, offer);
    final restriction = offerRestriction(context, offer);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _line),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onDetails(offer),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border:
                first
                    ? const BorderDirectional(
                      start: BorderSide(color: _yellow, width: 3),
                    )
                    : null,
          ),
          child: Container(
            constraints: BoxConstraints(minHeight: layout.tablet ? 78 : 68),
            padding: EdgeInsets.all(layout.tablet ? 13 : 10),
            child: Row(
              children: [
                Container(
                  width: layout.icon + 11,
                  height: layout.icon + 11,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F6F8),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    _offerIcon(offer),
                    color: _blue,
                    size: layout.icon - 3,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        offerHeadline(context, offer),
                        style: TextStyle(
                          color: _navy,
                          fontSize: layout.body,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        restriction ??
                            (conditions.isEmpty ? offer.title : conditions),
                        style: TextStyle(
                          color: _muted,
                          fontSize: layout.secondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left
                      : Icons.chevron_right,
                  color: _blue,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
