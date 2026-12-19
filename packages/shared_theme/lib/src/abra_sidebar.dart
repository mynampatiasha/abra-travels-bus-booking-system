import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'abra_responsive.dart';

/// How the side menu of the admin app and the operator portal is shown.
enum AbraSidebarMode {
  /// Phones (below 600): the menu slides out from the menu button.
  drawer,

  /// Tablets and narrow laptops (600 to 1023): an icons-only rail.
  rail,

  /// Desktop and laptop (1024 and wider): the full menu with its labels.
  full;

  /// The mode for a screen [width], with the [AbraBreakpoint] classes.
  static AbraSidebarMode forWidth(double width) =>
      switch (AbraBreakpoint.fromWidth(width)) {
        AbraBreakpoint.desktop => full,
        AbraBreakpoint.tablet => rail,
        _ => drawer,
      };

  /// The mode for the nearest [MediaQuery].
  static AbraSidebarMode of(BuildContext context) =>
      forWidth(MediaQuery.sizeOf(context).width);
}

/// Sizes of the side menu, the same in both web apps (and the Fleet admin).
abstract final class AbraSidebar {
  /// The full menu: fixed, so it does not grow with the screen.
  static const double width = 250;

  /// The icons-only rail.
  static const double railWidth = 72;

  /// The widest the slide-out menu gets.
  static const double drawerMaxWidth = 300;

  /// The slide-out menu never covers more than 85% of the screen.
  static double drawerWidthFor(double screenWidth) =>
      math.min(screenWidth * 0.85, drawerMaxWidth);

  // An open group (style "A + B"): the header and its pages sit on a lighter
  // block, and the pages hang off a thin guide line.

  /// Background of an open group.
  static const Color openGroupColor = Color(0xFF163A73);

  /// Corner radius of the open-group block.
  static const double openGroupRadius = 12;

  /// Space under the last page of an open group.
  static const double openGroupBottomPadding = 6;

  /// The vertical line to the left of the pages of an open group.
  static const Color guideLineColor = Color(0xFF4A7BC8);
  static const double guideLineWidth = 2;

  /// Where the guide line sits, from the left of the block.
  static const double childIndent = 23;

  /// Space between the guide line and the pages.
  static const double childGap = 10;

  /// Text of a page inside an open group: softer and a little smaller than
  /// a top-level item. 8.2:1 on [openGroupColor].
  static const Color childTextColor = Color(0xFFD3DEEF);
  static const double childFontSize = 14;

  /// Row height (and smallest tap target) of a page inside a group.
  static const double childMinHeight = 40;

  /// Padding of a page inside a group.
  static const EdgeInsets childPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 9,
  );
}

/// A sidebar group: shaded as a block while [open], plain when closed.
/// Wraps the header and its pages.
class AbraSidebarGroupBlock extends StatelessWidget {
  const AbraSidebarGroupBlock({
    required this.open,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
    super.key,
  });

  final bool open;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    key: open ? const Key('sidebar-open-group') : null,
    duration: duration,
    padding: EdgeInsets.only(
      bottom: open ? AbraSidebar.openGroupBottomPadding : 0,
    ),
    decoration: BoxDecoration(
      color: open
          ? AbraSidebar.openGroupColor
          : AbraSidebar.openGroupColor.withAlpha(0),
      borderRadius: const BorderRadius.all(
        Radius.circular(AbraSidebar.openGroupRadius),
      ),
    ),
    child: child,
  );
}

/// The pages of an open group, hanging off the guide line.
class AbraSidebarChildList extends StatelessWidget {
  const AbraSidebarChildList({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(AbraSidebar.childIndent, 2, 8, 2),
    child: Container(
      key: const Key('sidebar-guide-line'),
      padding: const EdgeInsets.only(left: AbraSidebar.childGap),
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(
            color: AbraSidebar.guideLineColor,
            width: AbraSidebar.guideLineWidth,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

/// The kind of a menu group. Each kind has its own icon colour, the same in
/// both apps, so for example Sales looks the same in the admin app and the
/// operator portal. The colours are light tints with at least 5:1 contrast on
/// the navy menu and on its hover and open-group highlights; the menu is navy
/// in the light and the dark theme alike.
enum AbraNavKind {
  overview(Color(0xFF7DD3FC)), // sky
  partners(Color(0xFF93C5FD)), // blue: operators, company
  money(Color(0xFF4ADE80)), // green: commission, payouts, earnings
  catalogue(Color(0xFFC4B5FD)), // violet: places, routes, bus types
  operations(Color(0xFFFDBA74)), // orange: buses, crew, trips, tracking
  sales(Color(0xFFFBBF24)), // amber: bookings, payments, offers
  customers(Color(0xFFF9A8D4)), // pink
  marketing(Color(0xFFF0ABFC)), // fuchsia
  safety(Color(0xFFFCA5A5)), // red
  insights(Color(0xFF2DD4BF)), // teal
  system(Color(0xFFCBD5E1)); // slate

  const AbraNavKind(this.iconColor);

  /// Icon colour on the navy menu. A selected item shows its icon in white
  /// on the blue highlight instead.
  final Color iconColor;
}
