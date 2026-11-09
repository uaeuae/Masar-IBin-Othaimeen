import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../data/providers.dart';
import '../../data/sync/carried_prefs.dart';
import '../../data/sync/progress_snapshot.dart';

/// «نقل التقدّم»: save progress to a file, or restore it from one. The way
/// to move between an iPhone and an Android phone, where no OS backup reaches.
class ProgressTransferSection extends ConsumerWidget {
  const ProgressTransferSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masar = masarColorsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'نقل التقدّم إلى جهاز آخر',
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.group),
            border: Border.all(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Builder(
                // Its own context: the iPad share popover anchors to this row.
                builder: (rowContext) => _ActionRow(
                  icon: Icons.ios_share_rounded,
                  title: 'حفظ نسخة من تقدّمي',
                  subtitle: 'ملف صغير تحفظه في «الملفات» أو ترسله لنفسك',
                  onTap: () => _export(rowContext, ref),
                ),
              ),
              _ActionRow(
                icon: Icons.restore_rounded,
                title: 'استعادة من نسخة',
                subtitle: 'يُضاف إلى تقدّمك هنا ولا يحذف منه شيئًا',
                onTap: () => _import(context, ref),
                showDivider: false,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          switch (ref.watch(icloudStatusProvider).value) {
            true =>
              'يُزامَن تقدّمك تلقائيًا عبر iCloud مع أجهزتك الأخرى. '
                  'استخدم الملف للانتقال إلى جوال أندرويد.',
            false =>
              'سجّل الدخول إلى iCloud في إعدادات الجوال ليُزامَن تقدّمك '
                  'تلقائيًا مع أجهزتك الأخرى.',
            null =>
              'النسخ الاحتياطي للجوال ينقل تقدّمك تلقائيًا عند الانتقال إلى '
                  'جوال من النوع نفسه. استخدم الملف للانتقال بين آيفون وأندرويد.',
          },
          style: theme.textTheme.labelSmall?.copyWith(
            color: masar.textMuted,
            height: 1.7,
          ),
        ),
      ],
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      await ref.read(progressTransferProvider).export(origin: origin);
    } catch (error) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذّر حفظ النسخة، حاول مرة أخرى')),
      );
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final transfer = ref.read(progressTransferProvider);

    final ProgressSnapshot? snapshot;
    try {
      snapshot = await transfer.pick();
    } on SnapshotFormatException {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('هذا الملف ليس نسخة تقدّم من مسار طالب العلم'),
        ),
      );
      return;
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذّر فتح الملف')));
      return;
    }
    if (snapshot == null || !context.mounted) return;
    if (snapshot.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('هذه النسخة لا تحوي أي تقدّم')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('استعادة التقدّم؟'),
        content: Text(_summary(snapshot!)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final result = await transfer.apply(snapshot);
      if (result.prefsAdopted.isNotEmpty) {
        invalidateCarriedPrefs(ref.invalidate);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.changedAnything
                ? 'تمت استعادة تقدّمك'
                : 'تقدّمك هنا محدَّث، لم يتغيّر شيء',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذّرت الاستعادة، لم يتغيّر شيء')),
      );
    }
  }

  /// Counts as «label: n» lines, which reads correctly for every number
  /// without Arabic's dual and plural agreement rules.
  static String _summary(ProgressSnapshot s) {
    return [
      'الدروس: ${s.lessons.length}'
          '${s.completedCount > 0 ? ' (المكتملة منها ${s.completedCount})' : ''}',
      if (s.activeJourneyCount > 0) 'المسارات: ${s.activeJourneyCount}',
      '',
      'تُدمج مع تقدّمك على هذا الجهاز: يؤخذ الأحدث في كل درس، ولا يُحذف شيء.',
    ].join('\n');
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.showDivider = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final masar = masarColorsOf(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: showDivider
            ? BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: theme.dividerTheme.color!),
                ),
              )
            : null,
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: masar.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
