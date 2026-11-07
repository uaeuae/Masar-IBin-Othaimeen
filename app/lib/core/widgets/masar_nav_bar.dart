import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../layout.dart';

/// The shell's three tabs, shared by the bottom bar and the side rail so the
/// two can never disagree about what the app's sections are.
const masarTabs = [
  (
    icon: Icons.home_outlined,
    activeIcon: Icons.home_rounded,
    label: 'الرئيسية',
  ),
  (
    icon: Icons.route_outlined,
    activeIcon: Icons.route_rounded,
    label: 'المسارات',
  ),
  (
    icon: Icons.menu_book_outlined,
    activeIcon: Icons.menu_book_rounded,
    label: 'المكتبة',
  ),
];

/// Custom bottom bar per the design: translucent surface, hairline top
/// border, tinted active icon + bold 11px label, no indicator pill.
///
/// The bar spans the window, but the tabs themselves are grouped inside
/// [kGroupedTabsWidth]: on an iPad in portrait three tabs 300pt apart read as
/// a phone bar stretched, not as a tablet's.
class MasarNavBar extends StatelessWidget {
  const MasarNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final masar = masarColorsOf(context);
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: masar.navBackground,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: EdgeInsetsDirectional.only(
        top: 10,
        bottom: 10 + bottomInset,
        start: 24,
        end: 24,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kGroupedTabsWidth),
          child: Row(
            children: [
              for (final (index, item) in masarTabs.indexed)
                Expanded(
                  child: Semantics(
                    selected: index == currentIndex,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onSelect(index),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            index == currentIndex ? item.activeIcon : item.icon,
                            size: 23,
                            color: index == currentIndex
                                ? scheme.primary
                                : masar.navInactive,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.label,
                            style: TextStyle(
                              fontFamily: kUiFont,
                              fontSize: 11,
                              fontWeight: index == currentIndex
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: index == currentIndex
                                  ? scheme.primary
                                  : masar.navInactive,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
