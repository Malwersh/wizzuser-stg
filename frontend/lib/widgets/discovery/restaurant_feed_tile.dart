import 'home_responsive.dart';
import 'package:flutter/material.dart';

/// Shared restaurant listing for horizontal shelves and full-width results.
class RestaurantFeedTile extends StatelessWidget {
  final String name;
  final String? rating;
  final Widget photo, metadata, delivery;
  final Widget? favorite, status, arrival;
  final bool compact;
  final bool largeMetrics;
  final double imageAspectRatio;
  final VoidCallback? onTap;

  const RestaurantFeedTile({
    super.key,
    required this.name,
    this.rating,
    required this.photo,
    this.favorite,
    required this.metadata,
    required this.delivery,
    this.arrival,
    this.status,
    this.compact = false,
    this.largeMetrics = false,
    this.imageAspectRatio = 1.55,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding:
        compact
            ? const EdgeInsets.only(top: 3, bottom: 20)
            : const EdgeInsets.fromLTRB(20, 0, 20, 28),
    child: Material(
      color: Colors.white,
      elevation: 2.5,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x4400296B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFFE3E9F1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final horizontal =
                compact && HomeResponsive.wide(context) && box.maxWidth >= 420;
            final image = AspectRatio(
              aspectRatio: horizontal ? 1.2 : imageAspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  photo,
                  if (favorite != null)
                    Positioned(top: 10, left: 10, child: favorite!),
                ],
              ),
            );
            final details = Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 12 : 16,
                11,
                compact ? 12 : 16,
                13,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: HomeResponsive.size(
                              context,
                              compact ? 16 : 20,
                              compact ? 18 : 21,
                              compact ? 20 : 23,
                            ),
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF00296B),
                          ),
                        ),
                      ),
                      if (status != null) status!,
                    ],
                  ),
                  const SizedBox(height: 4),
                  metadata,
                  const SizedBox(height: 8),
                  SizedBox(
                    height: MediaQuery.textScalerOf(
                      context,
                    ).scale(largeMetrics ? 29 : 25),
                    child: _buildMetrics(),
                  ),
                ],
              ),
            );
            if (horizontal) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 4, child: image),
                  Expanded(flex: 6, child: details),
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [image, details],
            );
          },
        ),
      ),
    ),
  );

  Widget _buildMetrics() {
    final metrics = [
      if (arrival != null) arrival!,
      delivery,
      if (rating != null)
        Semantics(
          label: 'التقييم',
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_rounded,
                  size: largeMetrics ? 20 : (compact ? 14 : 17),
                  color: const Color(0xFFE58C00),
                ),
                const SizedBox(width: 2),
                Text(
                  rating!,
                  style: TextStyle(
                    fontSize: largeMetrics ? 18 : (compact ? 14 : 16),
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF00296B),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
    return Row(
      children: [
        for (var index = 0; index < metrics.length; index++) ...[
          if (index > 0)
            const VerticalDivider(
              width: 5,
              thickness: 1,
              indent: 4,
              endIndent: 4,
              color: Color(0xFFD5DDE8),
            ),
          Expanded(child: Center(child: metrics[index])),
        ],
      ],
    );
  }
}
