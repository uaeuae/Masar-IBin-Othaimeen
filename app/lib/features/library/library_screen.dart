import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/formatters.dart';
import '../../core/layout.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/masar_refresh.dart';
import '../../core/widgets/scholar_avatar.dart';
import '../../core/widgets/science_glyph.dart';
import '../../core/widgets/skeleton.dart';
import '../../data/view_models.dart';
import 'library_providers.dart';
import 'scholar_filter.dart';

/// المكتبة — the "browse everything" escape hatch, per the design:
/// sciences grid with Amiri glyphs + counts, offline note banner.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masar = masarColorsOf(context);
    final sciencesAsync = ref.watch(filteredSciencesProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: MasarRefresh(
          child: sciencesAsync.when(
            loading: () => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: pageInsets(context, top: 20, bottom: 20),
              children: const [Skeleton(height: 300, width: double.infinity)],
            ),
            error: (error, stack) => const RefreshableMessage(
              child: EmptyState(
                icon: Icons.error_outline_rounded,
                title: 'تعذر تحميل المكتبة',
                message: 'اسحب للأسفل للمحاولة مجددًا.',
              ),
            ),
            data: (sciences) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: pageInsets(context, top: 16, bottom: 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'المكتبة',
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    // A landscape iPad has room for the search field itself;
                    // the circle is the phone's way of fitting it in.
                    if (isExpanded(context))
                      const _SearchField()
                    else
                      Semantics(
                        button: true,
                        label: 'البحث',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => context.push('/search'),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: masar.chipBg,
                              shape: BoxShape.circle,
                              border: Border.all(color: masar.chipBorder),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: masar.chipText,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'تصفّح السلاسل بحسب الشيخ أو العلم — دون التقيد بمسار',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 18),
                const ScholarFilterChips(),
                const _ScholarsRow(),
                Text('العلوم', style: theme.textTheme.titleLarge),
                const SizedBox(height: 10),
                GridView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  // A fixed aspect ratio sized the tile from its *width*, so on a
                  // 402pt phone it gave the contents 93.6pt to hold ~112pt and
                  // overflowed by 19. Height is what the contents actually need,
                  // so it is set directly — and it scales with the reader's text
                  // size, which an aspect ratio cannot do.
                  //
                  // Columns follow the window class rather than a max tile
                  // width: two on a phone, three on a foldable or an iPad in
                  // portrait, four on an iPad in landscape — the counts the
                  // tablet mockup was approved with.
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: switch (widthClassOf(context)) {
                      WidthClass.compact => 2,
                      WidthClass.medium => 3,
                      WidthClass.expanded => 4,
                    },
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent:
                        (isExpanded(context) ? 164 : 150) *
                        MediaQuery.textScalerOf(
                          context,
                        ).scale(1).clamp(1.0, 1.6),
                  ),
                  children: [
                    for (final science in sciences)
                      Card(
                        child: InkWell(
                          onTap: science.seriesCount == 0
                              ? null
                              : () => context.push('/science/${science.slug}'),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 18,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ScienceGlyph(
                                  nameAr: science.nameAr,
                                  sortOrder: science.sortOrder,
                                  size: 44,
                                ),
                                const Spacer(),
                                Text(
                                  science.nameAr,
                                  // One line, like the count below it. Science
                                  // names are short, but at a large text size
                                  // «أصول الفقه» wraps and adds a whole line the
                                  // tile has no room for — and a tile height
                                  // scaled from the text size cannot predict a
                                  // wrap.
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  science.seriesCount == 0
                                      ? 'قريبًا'
                                      : [
                                          seriesCountLabel(science.seriesCount),
                                          // Only worth saying once it varies —
                                          // «شيخ واحد» on every tile is noise.
                                          if (science.scholarCount > 1)
                                            scholarCountLabel(
                                              science.scholarCount,
                                            ),
                                          lessonCountLabel(science.lessonCount),
                                        ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),

                // ── Phase 2–3 sections, shipped as previews ─────────────
                Text('أقسام قادمة', style: theme.textTheme.titleLarge),
                const SizedBox(height: 10),
                // Three cards in a row on a landscape iPad; a stacked list
                // 1,200pt wide is three very long hairlines.
                if (isExpanded(context))
                  const _ComingSoonCards()
                else
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (index, entry) in _comingSoon.indexed)
                          InkWell(
                            onTap: () => context.push(entry.$3),
                            child: Container(
                              padding: const EdgeInsetsDirectional.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                border: index == 2
                                    ? null
                                    : Border(
                                        bottom: BorderSide(
                                          color: scheme.outlineVariant
                                              .withAlpha(0x80),
                                        ),
                                      ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    entry.$1,
                                    size: 20,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      entry.$2,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                  Text(
                                    'قريبًا',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w400,
                                        ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadius.banner),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.download_done_rounded,
                        size: 17,
                        color: masar.chipText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'الفهرس كامل متاح دون اتصال — التشغيل يتطلب اتصالًا بالإنترنت',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: masar.chipText,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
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

/// Phase 2–3 sections, shipped as previews: icon, label, route.
const _comingSoon = [
  (Icons.question_answer_outlined, 'الفتاوى', '/fatawa'),
  (Icons.menu_book_outlined, 'المتون', '/soon/matn'),
  (Icons.bookmark_border_rounded, 'ملاحظاتي', '/soon/notes'),
];

/// The header's search entry on an expanded window: a field-shaped button
/// that opens the search screen, which owns the real text field and its
/// focus handling.
class _SearchField extends StatelessWidget {
  const _SearchField();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final masar = masarColorsOf(context);

    return Semantics(
      button: true,
      label: 'البحث',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        onTap: () => context.push('/search'),
        child: Container(
          width: 380,
          height: 42,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: masar.chipBg,
            borderRadius: BorderRadius.circular(AppRadius.chip),
            border: Border.all(color: masar.chipBorder),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 20, color: masar.chipText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ابحث عن سلسلة أو درس أو شيخ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: masar.chipText,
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

/// «أقسام قادمة» as three cards across, for an expanded window.
class _ComingSoonCards extends StatelessWidget {
  const _ComingSoonCards();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Row(
      children: [
        for (final (index, entry) in _comingSoon.indexed) ...[
          if (index > 0) const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onTap: () => context.push(entry.$3),
              child: Container(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 16,
                  vertical: 18,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(entry.$1, size: 20, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        entry.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      'قريبًا',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// «المشايخ» — the library's second dimension, per design 3a.
///
/// It is what stops the library reading as one scholar's shelf: browsing *by
/// scholar* is only a meaningful axis if there is more than one, so an
/// announced-but-not-yet-ingested scholar earns his card here, badged.
class _ScholarsRow extends ConsumerWidget {
  const _ScholarsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final filter = ref.watch(activeScholarFilterProvider);
    final all = ref.watch(scholarsProvider).value ?? const <ScholarInfo>[];
    // Filtered, the row narrows to the one card — it stays because it is still
    // the way through to his profile, and a lone card reads as a header.
    final scholars = filter == null
        ? all
        : [
            for (final s in all)
              if (s.slug == filter) s,
          ];
    if (scholars.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('المشايخ', style: theme.textTheme.titleLarge),
        const SizedBox(height: 10),
        // Phones share the width between the cards. Anything wider gives each
        // card a fixed width instead: two sheikhs stretched across an iPad
        // read as banners, not as a shelf of people.
        if (isAtLeastMedium(context))
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final scholar in scholars)
                SizedBox(width: 200, child: _ScholarCard(scholar: scholar)),
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final scholar in scholars) ...[
                Expanded(child: _ScholarCard(scholar: scholar)),
                if (scholar != scholars.last) const SizedBox(width: 10),
              ],
            ],
          ),
        const SizedBox(height: 20),
      ],
    );
  }
}

class _ScholarCard extends StatelessWidget {
  const _ScholarCard({required this.scholar});

  final ScholarInfo scholar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masar = masarColorsOf(context);
    final soon = scholar.status.isComingSoon;

    return Card(
      child: InkWell(
        onTap: () => context.push('/scholar/${scholar.slug}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          child: Column(
            children: [
              // Muted rather than hidden: he is announced, not available.
              Opacity(
                opacity: soon ? 0.55 : 1,
                child: ScholarAvatar.of(scholar, size: 52),
              ),
              const SizedBox(height: 8),
              Text(
                scholar.nameAr,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                soon ? 'قريبًا' : seriesCountLabel(scholar.seriesCount),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: soon ? masar.goldTintFg : scheme.onSurfaceVariant,
                  fontWeight: soon ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
