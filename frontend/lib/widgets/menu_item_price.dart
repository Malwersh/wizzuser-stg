import 'package:flutter/material.dart';
import '../services/menu_offer_pricing.dart';
import '../utils/currency_format.dart';

String _money(num amount) => formatIqd(amount, arabic: true);

class MenuItemPrice extends StatelessWidget {
  final String branch, product;
  final num original;
  final int quantity;
  final bool basket, showOfferCondition;
  final double? menuFontSize;
  const MenuItemPrice({
    super.key,
    required this.branch,
    required this.product,
    required this.original,
    this.quantity = 1,
    this.basket = false,
    this.showOfferCondition = false,
    this.menuFontSize,
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: MenuOfferPricing.instance,
    builder: (context, _) {
      String money(num amount) =>
          menuFontSize == null
              ? _money(amount)
              : formatIqd(
                amount,
                arabic: Localizations.localeOf(context).languageCode == 'ar',
              );
      final p = MenuOfferPricing.instance.price(
        branch,
        product,
        original,
        basket: basket,
      );
      if (p == null || p.unit.netFils >= p.unit.originalFils)
        return Text(
          money(original * quantity),
          style: TextStyle(
            fontSize: menuFontSize ?? 17,
            fontWeight:
                menuFontSize == null ? FontWeight.w600 : FontWeight.w700,
            color:
                menuFontSize == null
                    ? const Color(0xFF00296B)
                    : const Color(0xFF132C45),
          ),
        );
      final price = Wrap(
        spacing: 7,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            money(p.unit.netFils / 1000 * quantity),
            style: TextStyle(
              fontSize: menuFontSize ?? 18,
              fontWeight: FontWeight.w700,
              color:
                  menuFontSize == null
                      ? const Color(0xFF087345)
                      : const Color(0xFF132C45),
            ),
          ),
          Text(
            money(original * quantity),
            style: TextStyle(
              fontSize: menuFontSize == null ? 12 : 13,
              color: Color(0xFF647184),
              decoration: TextDecoration.lineThrough,
            ),
          ),
        ],
      );
      if (!showOfferCondition) return price;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          price,
          Text(
            Localizations.localeOf(context).languageCode == 'ar'
                ? 'عند تطبيق خصم الصنف'
                : 'When the item offer applies',
            style: TextStyle(
              color: const Color(0xFF687986),
              fontSize: menuFontSize == null ? 11 : 12,
            ),
          ),
        ],
      );
    },
  );
}
