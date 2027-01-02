import 'package:flutter/material.dart';

/// Shared dimensions for the discovery home, based on its available width.
class HomeResponsive extends InheritedWidget {
  const HomeResponsive({super.key, required this.width, required super.child});

  final double width;

  static HomeResponsive? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeResponsive>();

  static bool wide(BuildContext context) => (of(context)?.width ?? 0) >= 600;

  static double size(
    BuildContext context,
    double phone,
    double tablet, [
    double? expanded,
  ]) {
    final width = of(context)?.width ?? 0;
    if (width >= 1024) return expanded ?? tablet;
    return width >= 600 ? tablet : phone;
  }

  static int columns(double available) =>
      available >= 1080
          ? 3
          : available >= 680
          ? 2
          : 1;

  @override
  bool updateShouldNotify(HomeResponsive oldWidget) => width != oldWidget.width;
}

class HomeContentFrame extends StatelessWidget {
  const HomeContentFrame({
    super.key,
    required this.child,
    this.maxWidth = 1240,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!HomeResponsive.wide(context)) return child;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

class HomeRestaurantListing extends StatelessWidget {
  const HomeRestaurantListing({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = HomeResponsive.columns(constraints.maxWidth);
      if (columns == 1) {
        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        );
      }
      return Column(
        children: [
          for (var start = 0; start < itemCount; start += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var offset = 0; offset < columns; offset++)
                  Expanded(
                    child:
                        start + offset < itemCount
                            ? itemBuilder(context, start + offset)
                            : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      );
    },
  );
}
