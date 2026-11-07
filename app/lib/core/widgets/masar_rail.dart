import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import 'masar_nav_bar.dart';

/// Width of [MasarRail], for anyone who has to lay out beside it.
const double kMasarRailWidth = 92;

/// The three tabs as a side rail, for expanded windows (iPad landscape).
///
/// Same items and colours as [MasarNavBar]; only the shape changes. It sits
/// on the start edge because the shell puts it first in a `Row` and the app
/// is RTL — the edge an Arabic reader's thumb rests on, and where iPadOS puts
/// its own sidebars in a right-to-left locale. Search and Settings live at the
/// bottom: on a phone they are a tap away from Home and the Library, and a
/// rail with that much empty height can afford to make them one tap from
/// everywhere.
///
/// Not Material's `NavigationRail`: its indicator and label placement do not
/// match the design's tabs, and the design is the contract.
class MasarRail extends StatelessWidget {
  const MasarRail({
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

    return Container(
      width: kMasarRailWidth,
      decoration: BoxDecoration(
        color: masar.navBackground,
        border: BorderDirectional(
          end: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        // A phone held sideways is an expanded window only 400pt tall, and
        // the rail's natural height is more than that. Scroll in that case;
        // the spacer still pins search and settings to the bottom whenever
        // there is room, which is every tablet.
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    const SizedBox(height: 16),
                    Text('مسار', style: serif(24, scheme.primary, height: 1)),
                    const SizedBox(height: 18),
                    for (final (index, item) in masarTabs.indexed)
                      _RailItem(
                        icon: index == currentIndex
                            ? item.activeIcon
                            : item.icon,
                        label: item.label,
                        selected: index == currentIndex,
                        onTap: () => onSelect(index),
                      ),
                    const Spacer(),
                    _RailItem(
                      icon: Icons.search_rounded,
                      label: 'البحث',
                      onTap: () => context.push('/search'),
                    ),
                    _RailItem(
                      icon: Icons.settings_outlined,
                      label: 'الإعدادات',
                      onTap: () => context.push('/settings'),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final masar = masarColorsOf(context);
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : masar.navInactive;

    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 76,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 24, color: color),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: kUiFont,
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
