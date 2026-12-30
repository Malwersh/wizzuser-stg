import '../utils/currency_format.dart';
import 'package:provider/provider.dart';
import '../providers/app_state_provider.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../services/storefront_pricing.dart';

enum StorefrontField { fee, preparation, arrival, distance }

class StorefrontValue extends StatefulWidget {
  final String branchId;
  final bool compact;
  final bool fitSingleLine;
  final StorefrontField field;
  final List<dynamic>? items;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool hasGoodsDiscount;
  final int? initialPreparationMinutes;
  final StorefrontPricing? pricing;
  final Duration requestDebounce;
  const StorefrontValue({
    super.key,
    required this.branchId,
    this.compact = false,
    this.fitSingleLine = false,
    required this.field,
    this.items,
    this.style,
    this.textAlign,
    this.hasGoodsDiscount = false,
    this.initialPreparationMinutes,
    this.pricing,
    this.requestDebounce = Duration.zero,
  });
  @override
  State<StorefrontValue> createState() => _StorefrontValueState();
}

class _StorefrontValueState extends State<StorefrontValue> {
  late final pricing = widget.pricing ?? StorefrontPricing.instance;
  String? _requested;
  bool _loading = false;
  Timer? _requestTimer;
  @override
  void initState() {
    super.initState();
    pricing.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _requestTimer?.cancel();
    pricing.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items =
        widget.items ??
        context
            .watch<AppStateProvider>()
            .cartItems
            .where((item) => item['store_id'] == widget.branchId)
            .toList();
    final key = pricing.key(
      widget.branchId,
      items,
      hasGoodsDiscount: widget.hasGoodsDiscount,
    );
    final p = pricing.peek(
          widget.branchId,
          items,
          hasGoodsDiscount: widget.hasGoodsDiscount,
        ),
        error = pricing.error(
          widget.branchId,
          items,
          hasGoodsDiscount: widget.hasGoodsDiscount,
        );
    if (key != _requested ||
        (p == null && error == null && !_loading && key != null)) {
      _requested = key;
      _requestTimer?.cancel();
      _loading = key != null;
      if (key != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _requested != key) return;
          _requestTimer = Timer(widget.requestDebounce, () {
            if (!mounted || _requested != key) return;
            unawaited(
              pricing
                  .load(
                    widget.branchId,
                    items,
                    hasGoodsDiscount: widget.hasGoodsDiscount,
                  )
                  .whenComplete(() {
                    if (mounted && _requested == key)
                      setState(() => _loading = false);
                  }),
            );
          });
        });
      }
    }

    String text =
        key == null ? 'يُحدد بعد إكمال عنوان التوصيل' : 'جارٍ الحساب…';
    final preparation = pricing.preparationMinutes(widget.branchId) ??
        widget.initialPreparationMinutes;
    if (widget.field == StorefrontField.preparation && preparation != null)
      text = 'نحو $preparation دقيقة';
    final retained = pricing.peekDisplay(
      widget.branchId,
      items,
      hasGoodsDiscount: widget.hasGoodsDiscount,
    );
    final display = p ?? retained ?? pricing.peekRoute(widget.branchId);
    if (display != null) {
      text = switch (widget.field) {
        StorefrontField.fee => (p ?? retained)?.feeText ?? text,
        StorefrontField.preparation => display.preparationText,
        StorefrontField.arrival => display.arrivalText,
        StorefrontField.distance => display.distanceText,
      };
    }
    final fee =
        pricing.feeIqd(
          widget.branchId,
          items,
          hasGoodsDiscount: widget.hasGoodsDiscount,
        ) ??
        retained?.fee;
    if (widget.field == StorefrontField.fee && fee != null)
      text = fee == 0 ? 'توصيل مجاني' : formatIqd(fee, arabic: true);
    if (error != null &&
        p == null &&
        !(display != null && widget.field != StorefrontField.fee) &&
        !(widget.field == StorefrontField.fee && fee != null) &&
        !(widget.field == StorefrontField.preparation && preparation != null))
      return TextButton(
        style:
            widget.compact
                ? TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                )
                : null,
        onPressed:
            () => pricing.load(
              widget.branchId,
              items,
              hasGoodsDiscount: widget.hasGoodsDiscount,
              force: true,
            ),
        child: Text(
          widget.compact ? 'إعادة المحاولة' : 'إعادة حساب التوصيل',
          style: widget.style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    if (widget.field == StorefrontField.fee &&
        key != null &&
        fee == null &&
        error == null) {
      return Semantics(
        liveRegion: true,
        label: 'جارٍ حساب رسوم التوصيل',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'جارٍ حساب الرسوم…',
                style: widget.style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }
    if (widget.compact && widget.field == StorefrontField.preparation) {
      text = text.startsWith('نحو ') ? text.substring(4) : text;
    }
    String? fullArrivalLabel;
    if (widget.field == StorefrontField.arrival) {
      final range = RegExp(r'^([0-9]+)–([0-9]+) دقيقة$').firstMatch(text);
      fullArrivalLabel = arabicNumericLabel(text.replaceAll('–', ' إلى '));
      text =
          widget.compact && range != null
              ? '\u2066${range[1]}-${range[2]}\u2069 د'
              : fullArrivalLabel;
    }
    final value = Text(
      arabicNumericLabel(text),
      semanticsLabel: fullArrivalLabel,
      textAlign:
          widget.textAlign ??
          (widget.compact ? TextAlign.start : TextAlign.center),
      style: widget.style,
      maxLines: widget.compact || widget.fitSingleLine ? 1 : 2,
      overflow: TextOverflow.ellipsis,
    );
    if (!widget.fitSingleLine) return value;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: value,
    );
  }
}

/// Shared minimum presentation; missing configuration never becomes an invented amount.
class StorefrontMinimum extends StatelessWidget {
  final String branchId;
  final bool metricLayout;
  final double metricSize, metricLabelSize;
  const StorefrontMinimum({
    super.key,
    required this.branchId,
    this.metricLayout = false,
    this.metricSize = 18,
    this.metricLabelSize = 12,
  });
  @override
  Widget build(BuildContext context) {
    final items =
        context
            .watch<AppStateProvider>()
            .cartItems
            .where((item) => item['store_id'] == branchId)
            .toList();
    return ListenableBuilder(
      listenable: StorefrontPricing.instance,
      builder: (context, _) {
        final minimum = StorefrontPricing.instance.minimumIqd(branchId, items);
        if (metricLayout) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                minimum == null ? 'غير محدد' : formatIqd(minimum, arabic: true),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: metricSize,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF00296B),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.shopping_basket_outlined,
                    size: metricLabelSize + 3,
                    color: Color(0xFF647184),
                  ),
                  SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'الحد الأدنى للأصناف',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: metricLabelSize,
                        color: const Color(0xFF647184),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            const Icon(
              Icons.shopping_basket_outlined,
              size: 17,
              color: Colors.black54,
            ),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'الحد الأدنى للأصناف',
                style: TextStyle(fontSize: 12),
              ),
            ),
            Flexible(
              child: Text(
                minimum == null ? 'غير محدد' : formatIqd(minimum, arabic: true),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
