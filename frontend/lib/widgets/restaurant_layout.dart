import 'package:flutter/material.dart';

/// Logical sizes shared by the restaurant surfaces (V8.1 and V9).
class RestaurantLayout {
  const RestaurantLayout(this.width);

  final double width;
  static const maxPaneWidth = 1250.0;

  static RestaurantLayout of(BuildContext context) =>
      RestaurantLayout(MediaQuery.sizeOf(context).width);

  bool get tablet => width >= 600;
  bool get wide => width >= 1024;
  double get gutter => switch (width) {
    < 360 => 13,
    < 600 => 18,
    < 1024 => 24,
    _ => 36,
  };
  double get sectionTitle => wide ? 24 : (tablet ? 22 : 20);
  double get storeTitle => wide ? 32 : (tablet ? 29 : 26);
  double get body => wide ? 17 : (tablet ? 16 : 15);
  double get secondary => wide ? 14 : (tablet ? 13 : 12);
  double get logo => wide ? 74 : (tablet ? 66 : 58);
  double get icon => wide ? 25 : (tablet ? 23 : 20);
  double get touch => tablet ? 48 : 44;
  double get toolbar => tablet ? 64 : kToolbarHeight;
  double get cover => wide ? 320 : (tablet ? 280 : 218);
  double get metricValue => wide ? 22 : (tablet ? 20 : 18);
  double get sectionGap => tablet ? 16 : 12;

  static int menuColumns(double contentWidth) => switch (contentWidth) {
    < 720 => 1,
    < 1120 => 2,
    _ => 3,
  };

  static double singleDishWidth(double contentWidth) =>
      (contentWidth * .37).clamp(320, 400).toDouble();
}

/// Centers the scroll content while keeping the same edges for every section.
class RestaurantContentFrame extends StatelessWidget {
  const RestaurantContentFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, constraints) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: RestaurantLayout.maxPaneWidth,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: RestaurantLayout(constraints.maxWidth).gutter,
              ),
              child: child,
            ),
          ),
        ),
  );
}
