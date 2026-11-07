import 'package:flutter/widgets.dart';

/// Material 3 window-width classes, and nothing device-specific.
///
/// The app once letterboxed anything wider than a phone into a 480pt column,
/// which on an iPad read as "built for phones". Width classes replace that:
/// a foldable's inner display, an iPad in portrait and a Split View pane are
/// all the same *medium* case, and an iPad in landscape is *expanded*. Every
/// decision here is read in `build()` from [MediaQuery], never cached, so a
/// fold, a rotation or a Stage Manager drag re-lays out the live screen.
enum WidthClass {
  /// Under 600pt: phones. The layout that shipped first, unchanged.
  compact,

  /// 600–839pt: the folding iPhone opened, iPad portrait, Split View.
  medium,

  /// 840pt and up: iPad landscape, desktop windows.
  expanded,
}

/// Where the medium class begins.
const double kMediumBreakpoint = 600;

/// Where the expanded class begins.
const double kExpandedBreakpoint = 840;

/// Widest a page's content may grow on an expanded window; beyond this the
/// gutters grow instead, so lines of Arabic stay a readable length.
const double kMaxContentWidth = 1240;

/// Tabs on a medium window are grouped under the content instead of being
/// spread across the full width of an iPad.
const double kGroupedTabsWidth = 760;

WidthClass widthClassOf(BuildContext context) =>
    widthClassFor(MediaQuery.sizeOf(context).width);

WidthClass widthClassFor(double width) {
  if (width < kMediumBreakpoint) return WidthClass.compact;
  if (width < kExpandedBreakpoint) return WidthClass.medium;
  return WidthClass.expanded;
}

bool isExpanded(BuildContext context) =>
    widthClassOf(context) == WidthClass.expanded;

bool isAtLeastMedium(BuildContext context) =>
    widthClassOf(context) != WidthClass.compact;

/// The horizontal gutter for a page: 20 on phones, 32 on medium, 40 on
/// expanded — and on expanded, whatever more it takes to centre the content
/// inside [kMaxContentWidth].
double pageGutterOf(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return switch (widthClassFor(width)) {
    WidthClass.compact => 20,
    WidthClass.medium => 32,
    WidthClass.expanded => _max(40, (width - kMaxContentWidth) / 2),
  };
}

/// Page padding for a screen's outer `ListView`.
///
/// Used as *list padding* rather than as a box around the list on purpose:
/// pull-to-refresh, overscroll and scroll gestures keep working across the
/// whole window, and a horizontal gutter never becomes dead space.
EdgeInsets pageInsets(
  BuildContext context, {
  double top = 0,
  double bottom = 0,
  double? horizontal,
}) {
  final gutter = horizontal == null
      ? pageGutterOf(context)
      : _max(horizontal, pageGutterOf(context));
  return EdgeInsets.fromLTRB(gutter, top, gutter, bottom);
}

double _max(double a, double b) => a > b ? a : b;
