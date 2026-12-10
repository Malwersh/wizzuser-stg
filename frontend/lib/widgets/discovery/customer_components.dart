import 'package:flutter/material.dart';
import '../../models/dish.dart';
import '../../utils/currency_format.dart';

const discoveryInk = Color(0xFF00296B);
const discoveryCanvas = Color(0xFFF5F6F8);
const discoveryGold = Color(0xFFFDC500);

/// Horizontal sections size themselves to their tallest card, including retry
/// controls and accessibility text, rather than clipping to a fixed viewport.
class DiscoveryHorizontalList extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final IndexedWidgetBuilder? separatorBuilder;
  final EdgeInsetsGeometry padding;
  const DiscoveryHorizontalList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.separatorBuilder,
    this.padding = EdgeInsets.zero,
  });
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: padding,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < itemCount; i++) ...[
          if (i > 0 && separatorBuilder != null)
            separatorBuilder!(context, i - 1),
          itemBuilder(context, i),
        ],
      ],
    ),
  );
}

class HomeResultsHeading extends StatelessWidget {
  final int? count;
  final VoidCallback onReset;
  const HomeResultsHeading({
    super.key,
    required this.count,
    required this.onReset,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
    child: Row(
      children: [
        Expanded(
          child: Text(
            count == null
                ? 'جارٍ تحديث النتائج…'
                : 'النتائج: ${MaterialLocalizations.of(context).formatDecimal(count!)}',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: discoveryInk,
            ),
          ),
        ),
        const SizedBox(width: 12),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: discoveryInk,
            backgroundColor: discoveryCanvas,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: const StadiumBorder(),
          ),
          onPressed: onReset,
          child: const Text('إعادة ضبط'),
        ),
      ],
    ),
  );
}

class DiscoverySectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onViewAll;
  const DiscoverySectionHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.onViewAll,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: discoveryInk,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF647184),
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (onViewAll != null)
          IconButton(
            tooltip: 'عرض الكل',
            onPressed: onViewAll,
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: discoveryInk,
              side: const BorderSide(color: Color(0xFFE3E7EE)),
            ),
            icon: Icon(
              textDirection: TextDirection.ltr,
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.arrow_back_rounded
                  : Icons.arrow_forward_rounded,
            ),
          ),
      ],
    ),
  );
}

class MealChoiceGroup extends StatelessWidget {
  final OptionGroup group;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final List<String> quantities;
  final ValueChanged<List<String>>? onQuantitiesChanged;
  const MealChoiceGroup({
    super.key,
    required this.group,
    required this.selected,
    required this.onChanged,
    this.quantities = const [],
    this.onQuantitiesChanged,
  });
  bool get complete =>
      (!group.required || selected.isNotEmpty) &&
      selected.length <= group.maxSelections;
  @override
  Widget build(BuildContext context) {
    final single = group.maxSelections == 1;
    final instruction =
        single
            ? (group.required
                ? 'اختر خيارًا واحدًا'
                : 'اختر خيارًا واحدًا أو تابع بدونه')
            : (group.required
                ? 'اختر خيارًا واحدًا على الأقل، حتى ${formatArabicNumber(group.maxSelections)}'
                : 'اختر حتى ${formatArabicNumber(group.maxSelections)}');
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE4E8EF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  group.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: discoveryInk,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color:
                      complete
                          ? const Color(0xFFEDF5EE)
                          : const Color(0xFFF0F3F8),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  group.required ? (complete ? 'مكتمل' : 'مطلوب') : 'اختياري',
                  style: TextStyle(
                    fontSize: 12,
                    color: complete ? const Color(0xFF24623A) : discoveryInk,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 5, bottom: 12),
            child: Text(
              instruction,
              style: const TextStyle(color: Color(0xFF647184), fontSize: 15),
            ),
          ),
          ...group.options.map((option) {
            final chosen = selected.contains(option.id);
            final enabled =
                option.isAvailable &&
                (chosen ||
                    single ||
                    (selected.length < group.maxSelections &&
                        quantities.length < 40));
            if (option.maxQuantity > 1 && onQuantitiesChanged != null) {
              final quantity = quantities.where((id) => id == option.id).length;
              final canIncrease =
                  enabled &&
                  quantity < option.maxQuantity &&
                  (quantities.length < 40 || (single && !chosen));
              final price = formatIqd(option.unitSurcharge, arabic: true);
              final included = formatArabicNumber(option.includedQuantity);
              final rate =
                  option.includedQuantity == 0
                      ? '$price للوحدة'
                      : '$price للوحدة الزائدة';
              return Container(
                key: ValueKey('quantity-choice-${group.id}-${option.id}'),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                decoration: BoxDecoration(
                  color: chosen ? const Color(0xFFEEF3FA) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: chosen ? discoveryInk : const Color(0xFFE3E7EE),
                    width: chosen ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            option.name,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color:
                                  option.isAvailable
                                      ? discoveryInk
                                      : Colors.grey,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _OptionQuantityControl(
                          quantity: quantity,
                          name: option.name,
                          onDecrease:
                              quantity == 0
                                  ? null
                                  : () {
                                    onQuantitiesChanged!(
                                      [...quantities]..remove(option.id),
                                    );
                                  },
                          onIncrease:
                              !canIncrease
                                  ? null
                                  : () {
                                    onQuantitiesChanged!([
                                      if (!single || chosen) ...quantities,
                                      option.id,
                                    ]);
                                  },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (option.isAvailable)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (option.includedQuantity > 0)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F2EB),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                child: Text(
                                  '$included ضمن السعر',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF24623A),
                                  ),
                                ),
                              ),
                            ),
                          Text(
                            rate,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: discoveryInk,
                            ),
                          ),
                        ],
                      )
                    else
                      const Text(
                        'غير متوفر',
                        style: TextStyle(
                          fontSize: 15,
                          color: Color(0xFF647184),
                        ),
                      ),
                  ],
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                selected: chosen,
                enabled: enabled,
                button: true,
                label: option.name,
                child: Material(
                  color: chosen ? const Color(0xFFEEF3FA) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    key: ValueKey('choice-${group.id}-${option.id}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap:
                        !enabled
                            ? null
                            : () {
                              final next = Set<String>.from(selected);
                              if (single) {
                                next.clear();
                                if (!chosen || group.required)
                                  next.add(option.id);
                              } else {
                                chosen
                                    ? next.remove(option.id)
                                    : next.add(option.id);
                              }
                              onChanged(next);
                            },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color:
                              chosen ? discoveryInk : const Color(0xFFE3E7EE),
                          width: chosen ? 1.5 : 1,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            single
                                ? (chosen
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off)
                                : (chosen
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded),
                            color: enabled ? discoveryInk : Colors.grey,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              option.name,
                              style: TextStyle(
                                color:
                                    option.isAvailable
                                        ? discoveryInk
                                        : Colors.grey,
                                fontSize: 17,
                                fontWeight:
                                    chosen ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              !option.isAvailable
                                  ? 'غير متوفر'
                                  : option.extraPrice > 0
                                  ? '+ ${formatIqd(option.extraPrice, arabic: true)}'
                                  : 'بدون زيادة',
                              style: TextStyle(
                                fontSize: 14,
                                color:
                                    option.isAvailable
                                        ? const Color(0xFF59687B)
                                        : Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _OptionQuantityControl extends StatelessWidget {
  final int quantity;
  final String name;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  const _OptionQuantityControl({
    required this.quantity,
    required this.name,
    required this.onDecrease,
    required this.onIncrease,
  });

  @override
  Widget build(BuildContext context) {
    final buttonStyle = IconButton.styleFrom(
      foregroundColor: discoveryInk,
      disabledForegroundColor: const Color(0xFF8793A5),
      minimumSize: const Size(44, 44),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFDCE5F1)),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            style: buttonStyle,
            tooltip: 'تقليل كمية $name',
            onPressed: onDecrease,
            icon: const Icon(Icons.remove, size: 20),
          ),
          Text(
            formatArabicNumber(quantity),
            style: const TextStyle(
              fontFamily: 'CustomerNumerals',
              fontSize: 21,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: discoveryInk,
            ),
          ),
          IconButton(
            style: buttonStyle,
            tooltip: 'زيادة كمية $name',
            onPressed: onIncrease,
            icon: const Icon(Icons.add, size: 20),
          ),
        ],
      ),
    );
  }
}

class CustomerOrderActionBar extends StatelessWidget {
  final int quantity;
  final double total;
  final bool busy;
  final String? hint;
  final VoidCallback? onAdd;
  final ValueChanged<int> onQuantity;
  const CustomerOrderActionBar({
    super.key,
    required this.quantity,
    required this.total,
    required this.onQuantity,
    required this.onAdd,
    this.busy = false,
    this.hint,
  });
  @override
  Widget build(BuildContext context) {
    final stepper = Container(
      decoration: BoxDecoration(
        color: discoveryCanvas,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'تقليل الكمية',
            onPressed:
                busy || quantity <= 1 ? null : () => onQuantity(quantity - 1),
            icon: const Icon(Icons.remove, size: 20),
          ),
          Text(
            formatArabicNumber(quantity),
            style: const TextStyle(
              fontFamily: 'CustomerNumerals',
              color: discoveryInk,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          IconButton(
            tooltip: 'زيادة الكمية',
            onPressed:
                busy || quantity >= 1000
                    ? null
                    : () => onQuantity(quantity + 1),
            icon: const Icon(Icons.add, size: 20),
          ),
        ],
      ),
    );
    final action = FilledButton(
      key: const ValueKey('add-meal-to-cart'),
      onPressed: busy ? null : onAdd,
      style: FilledButton.styleFrom(
        backgroundColor: discoveryGold,
        foregroundColor: discoveryInk,
        disabledBackgroundColor: const Color(0xFFE7EAF0),
        disabledForegroundColor: const Color(0xFF66758A),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        minimumSize: const Size(0, 54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      ),
      child:
          busy
              ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: discoveryInk,
                ),
              )
              : Row(
                textDirection: TextDirection.rtl,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Flexible(
                    flex: 5,
                    child: Text(
                      'أضف إلى السلة',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 4,
                    child: Container(
                      key: const ValueKey('meal-total-label'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color:
                            onAdd == null
                                ? const Color(0xFFDCE1E9)
                                : const Color(0xFFFFDE66),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatIqd(total, arabic: true),
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE4E8EF))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    hint!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF59687B),
                      fontSize: 12,
                    ),
                  ),
                ),
              LayoutBuilder(
                builder:
                    (context, c) =>
                        c.maxWidth < 320 ||
                                MediaQuery.textScalerOf(context).scale(1) > 1.3
                            ? Column(
                              children: [
                                stepper,
                                const SizedBox(height: 8),
                                SizedBox(width: double.infinity, child: action),
                              ],
                            )
                            : Row(
                              children: [
                                stepper,
                                const SizedBox(width: 12),
                                Expanded(child: action),
                              ],
                            ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
