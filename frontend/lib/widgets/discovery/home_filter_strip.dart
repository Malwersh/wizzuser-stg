import 'home_responsive.dart';
import 'package:flutter/material.dart';
import '../../constants/app_colors.dart';
import '../../models/home_filters.dart';

class HomeFilterStrip extends StatelessWidget {
  final List<HomeFilter> items;
  final bool Function(HomeFilter) selected;
  final void Function(HomeFilter) onTap;
  const HomeFilterStrip({
    super.key,
    required this.items,
    required this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => SizedBox(
    height:
        HomeResponsive.size(context, 48, 58, 64) +
        (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(0, 32),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (context, i) {
        final f = items[i], active = selected(f);
        return Semantics(
          button: true,
          selected: active,
          child: Material(
            animationDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            color: active ? AppColors.secondaryDark : const Color(0xFFF1F2F4),
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => onTap(f),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: HomeResponsive.size(context, 14, 18, 21),
                ),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        f.label,
                        style: TextStyle(
                          fontSize: HomeResponsive.size(context, 12, 15, 16),
                          color: active
                              ? Colors.white
                              : AppColors.secondaryDark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (['menuPrice', 'sort'].contains(f.kind)) ...[
                        const SizedBox(width: 3),
                        Icon(
                          Icons.expand_more,
                          size: HomeResponsive.size(context, 16, 20, 22),
                          color: active
                              ? Colors.white
                              : AppColors.secondaryDark,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
