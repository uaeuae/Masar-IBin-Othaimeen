import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/formatters.dart';
import '../../core/layout.dart';
import '../../core/widgets/back_circle.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/scholar_avatar.dart';
import '../../core/widgets/science_glyph.dart';
import '../../data/models/catalog.dart' show CatalogChapter;
import '../../data/models/enums.dart';
import '../../data/view_models.dart';
import '../feedback/feedback_report.dart';
import '../scholars/scholar_providers.dart';
import '../series/series_providers.dart';
import '../settings/theme_mode_provider.dart';
import '../onboarding/coach_marks.dart';
import 'lesson_text_providers.dart';
import 'lesson_text_view.dart';
import 'playback_controller.dart';

const _speeds = [1.0, 1.25, 1.5, 2.0];

/// The audio lesson player (design 1n) — foundation-hosted MP3s, always dark,
/// background playback, speed control, sleep timer, up-next, and the lesson's
/// chapter index with tap-to-seek.
class AudioPlayerScreen extends ConsumerStatefulWidget {
  const AudioPlayerScreen({
    super.key,
    required this.lessonId,
    required this.seriesSlug,
    this.startAtSeconds,
  });

  final String lessonId;
  final String seriesSlug;

  /// Arriving from a passage in «نص الكتاب»: open there rather than at the
  /// saved position. Applies to the first lesson only — stepping to the next
  /// one resumes normally.
  final int? startAtSeconds;

  @override
  ConsumerState<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends ConsumerState<AudioPlayerScreen> {
  // Playback itself lives in [PlaybackController], which outlives this screen —
  // that is what lets a lesson keep going while the reader browses. Everything
  // here is a view onto it; the only local state is the drag in progress, which
  // belongs to this widget's gesture and nothing else.
  double? _dragFraction;

  PlaybackController get _playback =>
      ref.read(playbackControllerProvider.notifier);
  PlaybackState get _state => ref.read(playbackControllerProvider);

  String get _currentId => _state.lessonId ?? widget.lessonId;
  Duration get _position => _state.position;
  bool get _isPlaying => _state.playing;
  bool get _hasSavedOnce => _state.savedOnce;
  double get _speed => _state.speed;
  int? get _sleepMinutes => _state.sleepMinutes;
  bool get _playingOffline => _state.offline;

  static const _coachSequence = 'player';
  final _textPanelKey = GlobalKey();
  final _seekKey = GlobalKey();
  bool _coachScheduled = false;

  @override
  void initState() {
    super.initState();
    // Autoplay and «التالي» need the series order, which this screen has and
    // the controller does not.
    ref
        .read(playbackControllerProvider.notifier)
        .neighbourLookup = (id, offset) =>
        _neighborOf(id, offset);
    // The series detail may not be loaded yet on a cold deep-link; wait for
    // the first value before starting.
    Future.microtask(() async {
      await ref.read(seriesDetailProvider(widget.seriesSlug).future);
      if (mounted) await _startLesson(widget.lessonId, initial: true);
    });
  }

  // No dispose of playback here on purpose: leaving this screen must not stop
  // the lesson. The controller owns the engine and is torn down with the app.

  SeriesDetail? get _series =>
      ref.read(seriesDetailProvider(widget.seriesSlug)).value;

  LessonWithProgress? _lessonById(String id) {
    final lessons = _series?.lessons;
    if (lessons == null) return null;
    for (final lesson in lessons) {
      if (lesson.videoId == id) return lesson;
    }
    return null;
  }

  LessonWithProgress? _neighbor(int offset) => _neighborOf(_currentId, offset);

  Future<void> _startLesson(String id, {bool initial = false}) async {
    final lesson = _lessonById(id);
    if (lesson == null) return;
    await _playback.play(
      lesson,
      seriesSlug: widget.seriesSlug,
      seriesTitle: _series?.series.titleAr ?? '',
      startAtSeconds: initial ? widget.startAtSeconds : null,
    );
    if (mounted) setState(() {});
  }

  /// Neighbour by series order, for the transport buttons and for the
  /// controller's autoplay.
  LessonWithProgress? _neighborOf(String id, int offset) {
    final lessons = _series?.lessons;
    if (lessons == null) return null;
    final index = lessons.indexWhere((l) => l.videoId == id);
    if (index == -1) return null;
    var target = index + offset;
    while (target >= 0 && target < lessons.length) {
      final candidate = lessons[target];
      if (candidate.status == LessonStatus.active &&
          candidate.audioUrl != null) {
        return candidate;
      }
      target += offset > 0 ? 1 : -1;
    }
    return null;
  }

  /// Points out the read-along panel and the ±10s nudge, once, the first time
  /// a lesson is opened. Deferred a frame: the marks measure real widgets.
  void _maybeShowCoachMarks() {
    if (_coachScheduled) return;
    if (ref.read(seenCoachMarksProvider).contains(_coachSequence)) return;
    _coachScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showCoachMarks(context, [
        CoachMark(
          key: _textPanelKey,
          title: 'اقرأ مع الصوت',
          body:
              'نص الدرس يظهر هنا، والجملة المسموعة مظللة. المس أي جملة للانتقال إليها.',
        ),
        CoachMark(
          key: _seekKey,
          title: 'تقديم وإرجاع ١٠ ثوانٍ',
          body: 'لإعادة عبارة فاتتك، أو تخطي وقفة.',
        ),
      ]);
      if (mounted) {
        ref.read(seenCoachMarksProvider.notifier).markSeen(_coachSequence);
      }
    });
  }

  Future<void> _skipBy(int seconds, Duration? total) =>
      _playback.skipBy(seconds);

  /// Opens a report already carrying this lesson, its series, its scholar and
  /// the moment being listened to — the reader only has to say what is wrong.
  void _reportLesson(LessonWithProgress lesson) {
    final scholar = _series == null
        ? null
        : ref.read(scholarProvider(_series!.series.scholarSlug));
    context.push(
      Uri(
        path: '/feedback',
        queryParameters: {
          'kind': ReportKind.wrongInfo.name,
          'lesson': lesson.videoId,
          'title': 'الدرس ${arabicDigits(lesson.position)} — ${lesson.titleAr}',
          if (_series != null) 'series': _series!.series.titleAr,
          if (scholar != null) 'scholar': scholar.nameAr,
          'at': '${_position.inSeconds}',
        },
      ).toString(),
    );
  }

  Future<void> _seekToFraction(double fraction, Duration total) async {
    final target = Duration(
      milliseconds: (total.inMilliseconds * fraction).round(),
    );
    setState(() => _dragFraction = null);
    await _playback.seekTo(target);
  }

  void _cycleSpeed() {
    final index = _speeds.indexOf(_speed);
    _playback.setSpeed(_speeds[(index + 1) % _speeds.length]);
  }

  String get _speedLabel {
    final text = _speed == _speed.roundToDouble()
        ? _speed.toStringAsFixed(0)
        : _speed.toString().replaceAll('.', '٫');
    return '${arabicDigits(text)}×';
  }

  void _pickSleepTimer() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'مؤقت النوم',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            for (final minutes in [null, 15, 30, 60])
              ListTile(
                title: Text(
                  minutes == null
                      ? 'بدون مؤقت'
                      : 'إيقاف بعد ${arabicDigits(minutes)} دقيقة',
                ),
                trailing: _sleepMinutes == minutes
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setSleepTimer(minutes);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _setSleepTimer(int? minutes) => _playback.setSleepTimer(minutes);

  /// The read-along panel, sized to take the artwork's place without pushing
  /// the transport controls off small screens.
  Widget _buildTextPanel(BuildContext context, LessonWithProgress lesson) {
    final scheme = Theme.of(context).colorScheme;
    final height = (MediaQuery.sizeOf(context).height * 0.4).clamp(
      240.0,
      400.0,
    );
    final textAsync = ref.watch(lessonTextProvider(lesson.videoId));

    return SizedBox(
      key: _textPanelKey,
      height: height,
      child: textAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(
          child: Text(
            'تعذّر تحميل نص الدرس.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
        data: (text) {
          if (text == null) {
            return _NoTextForLesson(scheme: scheme);
          }
          return LessonTextView(
            text: text,
            position: _position,
            height: height,
            onSeek: _playback.seekTo,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Like the video player, the design specifies this screen dark, always.
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(builder: (context) => _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masar = masarColorsOf(context);

    final playback = ref.watch(playbackControllerProvider);
    final showText = ref.watch(showLessonTextProvider);
    final detailAsync = ref.watch(seriesDetailProvider(widget.seriesSlug));
    final detail = detailAsync.value;
    final current = _lessonById(_currentId);
    final next = _neighbor(1);
    final previous = _neighbor(-1);

    // Prefer what the player reported over what the catalog claims — the file
    // is the authority on its own length.
    final total =
        playback.total ??
        (current?.durationSeconds == null
            ? null
            : Duration(seconds: current!.durationSeconds!));

    if (detail != null &&
        current != null &&
        (current.status != LessonStatus.active || current.audioUrl == null)) {
      return Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(padding: EdgeInsets.all(20), child: BackCircle()),
              const Expanded(
                child: EmptyState(
                  icon: Icons.link_off_rounded,
                  title: 'هذا الدرس غير متاح حاليًا',
                  message: 'الملف الصوتي غير متوفر في مصدره الرسمي.',
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (current != null) _maybeShowCoachMarks();
    // Read in build on purpose: a foldable opening or an iPad rotating must
    // re-split this screen without a restart.
    final expanded = isExpanded(context);
    final artSize = isAtLeastMedium(context) ? 280.0 : 240.0;
    final seriesTitle = detail?.series.titleAr ?? '';
    final scholar = detail == null
        ? null
        : ref.watch(scholarProvider(detail.series.scholarSlug));

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          // Design 1n: linear-gradient(180deg, #142019 0%, #0F1613 60%).
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.6],
            colors: [Color(0xFF142019), Color(0xFF0F1613)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: _withReadAlongPane(
            context,
            expanded: expanded,
            current: current,
            showText: showText,
            controls: ListView(
              padding: pageInsets(context, top: 12, bottom: 24, horizontal: 28),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const BackCircle(),
                    // Flexible: this line is the only thing here that can give
                    // way, and the row gained a button.
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_playingOffline) ...[
                            Icon(
                              Icons.download_done_rounded,
                              size: 13,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              _playingOffline
                                  ? 'تشغيل من التنزيلات'
                                  : 'تشغيل صوتي · يعمل في الخلفية',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: _playingOffline
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Here rather than only in Settings: a wrong title or a
                        // mis-attributed lesson is noticed while listening to it,
                        // and a report that names the lesson is worth far more
                        // than one that says «هناك خطأ».
                        _RoundIconButton(
                          icon: Icons.flag_outlined,
                          onTap: current == null
                              ? null
                              : () => _reportLesson(current),
                        ),
                        const SizedBox(width: 8),
                        _RoundIconButton(
                          icon: _sleepMinutes == null
                              ? Icons.bedtime_outlined
                              : Icons.bedtime,
                          highlighted: _sleepMinutes != null,
                          onTap: _pickSleepTimer,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // ── Artwork card, or the read-along text in its place ────
                // On an expanded window the text has a pane of its own beside
                // these controls, so the artwork always shows here.
                if (!expanded &&
                    showText &&
                    current != null &&
                    current.media == LessonMedia.audio)
                  _buildTextPanel(context, current)
                else
                  Center(
                    child: Container(
                      width: artSize,
                      height: artSize,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: [masar.heroGreen, const Color(0xFF17492F)],
                        ),
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x73000000),
                            blurRadius: 50,
                            offset: Offset(0, 20),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 92,
                            height: 92,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: masar.gold.withValues(alpha: 0.55),
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              ScienceGlyph.initialOf(seriesTitle),
                              style: serif(34, masar.onHero, height: 1),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            seriesTitle,
                            style: serif(
                              18,
                              masar.onHero.withValues(alpha: 0.85),
                              height: 1.3,
                            ),
                          ),
                          // Whose درس this is. Inside the artwork card rather
                          // than the title block: the card is a fixed 240px, so
                          // the attribution costs no scroll height on a screen
                          // whose controls are already close to the fold.
                          if (scholar != null) ...[
                            const SizedBox(height: 10),
                            ScholarLine(
                              scholar: scholar,
                              avatarSize: 18,
                              onHero: true,
                              withHonorific: false,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 24),

                // ── Title ────────────────────────────────────────────────
                if (current != null) ...[
                  Text(
                    'الدرس ${arabicDigits(current.position)} — ${current.titleAr}',
                    textAlign: TextAlign.center,
                    style: serif(24, scheme.onSurface, height: 1.4),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    seriesTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
                const SizedBox(height: 20),

                // ── Seek bar ─────────────────────────────────────────────
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Builder(
                    builder: (context) {
                      final seekable = total != null && total > Duration.zero;
                      final fraction = !seekable
                          ? 0.0
                          : (_position.inMilliseconds / total.inMilliseconds)
                                .clamp(0.0, 1.0);
                      final shownFraction = _dragFraction ?? fraction;
                      final shownPosition = !seekable
                          ? _position
                          : Duration(
                              milliseconds:
                                  (total.inMilliseconds * shownFraction)
                                      .round(),
                            );
                      return Column(
                        children: [
                          SliderTheme(
                            data: SliderThemeData(
                              trackHeight: 4,
                              activeTrackColor: scheme.primary,
                              inactiveTrackColor:
                                  scheme.surfaceContainerHighest,
                              thumbColor: scheme.primary,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                                elevation: 0,
                                pressedElevation: 0,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 14,
                              ),
                            ),
                            child: Slider(
                              value: shownFraction,
                              onChanged: !seekable
                                  ? null
                                  : (v) => setState(() => _dragFraction = v),
                              onChangeEnd: !seekable
                                  ? null
                                  : (v) => _seekToFraction(v, total),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  clockLabelLtr(shownPosition),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontFamily: kMonoFont,
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  total == null
                                      ? '--:--'
                                      : clockLabelLtr(total),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontFamily: kMonoFont,
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_hasSavedOnce) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'حُفظ موضع التوقف تلقائيًا',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),

                // ── Controls: speed / prev-play-next / chapters ──────────
                Padding(
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: _cycleSpeed,
                        child: Text(
                          _speedLabel,
                          style: TextStyle(
                            fontFamily: kMonoFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      // Five controls plus the edge labels is a lot for a narrow
                      // phone, so this scales down rather than overflowing.
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          // Transport runs left-to-right even in Arabic, matching
                          // the seek bar directly above it, which is already
                          // pinned LTR: back on the left, forward on the right.
                          // The timeline is the thing being controlled, and it
                          // does not flip with the reading direction.
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Row(
                              children: [
                                _SkipButton(
                                  forward: false,
                                  enabled: previous != null,
                                  onTap: previous == null
                                      ? null
                                      : () => _startLesson(previous.videoId),
                                ),
                                const SizedBox(width: 6),
                                _SeekButton(
                                  forward: false,
                                  onTap: () => _skipBy(-10, total),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: _playback.toggle,
                                  child: Container(
                                    width: 68,
                                    height: 68,
                                    decoration: BoxDecoration(
                                      color: scheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      _isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 32,
                                      color: scheme.onPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _SeekButton(
                                  key: _seekKey,
                                  forward: true,
                                  onTap: () => _skipBy(10, total),
                                ),
                                const SizedBox(width: 6),
                                _SkipButton(
                                  forward: true,
                                  enabled: next != null,
                                  onTap: next == null
                                      ? null
                                      : () => _startLesson(next.videoId),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Always present on an audio lesson, even when no script
                      // exists — a control that silently disappears on 114 of the
                      // 500 lessons reads as a broken app rather than as an
                      // absence of text.
                      if (expanded)
                        // The pane beside the controls carries its own
                        // «النص» / «فهرس الدرس» switch; keep the row balanced.
                        const SizedBox(width: 19)
                      else if (current?.media == LessonMedia.audio)
                        _TextToggle(
                          on: showText,
                          available: current?.textKind != null,
                          onTap: () => ref
                              .read(showLessonTextProvider.notifier)
                              .set(!showText),
                        )
                      else
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 19,
                          color: scheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ── Up next ──────────────────────────────────────────────
                if (next != null)
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(AppRadius.banner),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _startLesson(next.videoId),
                            child: Text(
                              'التالي: الدرس ${arabicDigits(next.position)} — ${next.titleAr}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ),
                        if (next.durationSeconds != null) ...[
                          const SizedBox(width: 10),
                          Text(
                            clockLabelLtr(
                              Duration(seconds: next.durationSeconds!),
                            ),
                            textDirection: TextDirection.ltr,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFamily: kMonoFont,
                              fontSize: 11,
                              color: masar.textFaint,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                // ── Chapter index (tap to seek) ──────────────────────────
                // Lives in the read-along pane on an expanded window.
                if (!expanded &&
                    current != null &&
                    current.chapters.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'فهرس الدرس',
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(AppRadius.banner),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (index, chapter)
                            in current.chapters.indexed) ...[
                          _ChapterRow(
                            chapter: chapter,
                            showDivider: index != current.chapters.length - 1,
                            onTap: chapter.startSeconds == null
                                ? null
                                : () => _playback.seekTo(
                                    Duration(seconds: chapter.startSeconds!),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// On an expanded window (iPad landscape) the controls keep a fixed-width
  /// column on the start side and the read-along text — the reason this app
  /// exists — gets the rest of the width at full height, with the chapter
  /// index behind a switch. Everywhere else the controls are the whole screen.
  Widget _withReadAlongPane(
    BuildContext context, {
    required bool expanded,
    required LessonWithProgress? current,
    required bool showText,
    required Widget controls,
  }) {
    if (!expanded || current == null) return controls;
    final scheme = Theme.of(context).colorScheme;
    final gutter = pageGutterOf(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 420pt of controls plus the gutters the list pads itself with.
        SizedBox(width: 420 + 2 * gutter, child: controls),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: scheme.outlineVariant),
              ),
            ),
            padding: EdgeInsetsDirectional.fromSTEB(40, 16, gutter, 24),
            child: _ReadAlongPane(
              key: _textPanelKey,
              lesson: current,
              position: _position,
              showText: showText && current.media == LessonMedia.audio,
              textAvailable: current.textKind != null,
              onToggleText: current.media == LessonMedia.audio
                  ? () =>
                        ref.read(showLessonTextProvider.notifier).set(!showText)
                  : null,
              onSeek: _playback.seekTo,
            ),
          ),
        ),
      ],
    );
  }
}

/// The second pane of the expanded player: «النص» (the read-along script,
/// following the audio) or «فهرس الدرس» (tap-to-seek chapters), chosen by the
/// same `show_lesson_text` preference the phone's toggle writes.
class _ReadAlongPane extends ConsumerWidget {
  const _ReadAlongPane({
    super.key,
    required this.lesson,
    required this.position,
    required this.showText,
    required this.textAvailable,
    required this.onToggleText,
    required this.onSeek,
  });

  final LessonWithProgress lesson;
  final Duration position;
  final bool showText;
  final bool textAvailable;
  final VoidCallback? onToggleText;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasChapters = lesson.chapters.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _PaneTab(
              label: 'النص',
              selected: showText,
              onTap: showText || onToggleText == null ? null : onToggleText,
            ),
            const SizedBox(width: 8),
            _PaneTab(
              label: 'فهرس الدرس',
              selected: !showText,
              onTap: !showText || onToggleText == null ? null : onToggleText,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: showText
              ? _buildText(context, ref, scheme)
              : hasChapters
              ? _buildChapters(context, theme, scheme)
              : Center(
                  child: Text(
                    'لا فهرس لهذا الدرس',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildText(BuildContext context, WidgetRef ref, ColorScheme scheme) {
    if (!textAvailable) return _NoTextForLesson(scheme: scheme);
    final textAsync = ref.watch(lessonTextProvider(lesson.videoId));
    return textAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Center(
        child: Text(
          'تعذّر تحميل نص الدرس.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      ),
      data: (text) {
        if (text == null) return _NoTextForLesson(scheme: scheme);
        // LessonTextView sizes itself from an explicit height; here that is
        // whatever the pane has left, which is most of the window.
        return LayoutBuilder(
          builder: (context, constraints) => LessonTextView(
            text: text,
            position: position,
            height: constraints.maxHeight,
            onSeek: onSeek,
          ),
        );
      },
    );
  }

  Widget _buildChapters(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    return SingleChildScrollView(
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.banner),
          border: Border.all(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (index, chapter) in lesson.chapters.indexed)
              _ChapterRow(
                chapter: chapter,
                showDivider: index != lesson.chapters.length - 1,
                onTap: chapter.startSeconds == null
                    ? null
                    : () => onSeek(Duration(seconds: chapter.startSeconds!)),
              ),
          ],
        ),
      ),
    );
  }
}

class _PaneTab extends StatelessWidget {
  const _PaneTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final masar = masarColorsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? masar.gold.withValues(alpha: 0.16)
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.chip),
            border: Border.all(
              color: selected
                  ? masar.gold.withValues(alpha: 0.4)
                  : scheme.outlineVariant,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: kUiFont,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? masar.gold : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;

  /// Null disables the button — the report action has nothing to report until
  /// the lesson has loaded.
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 16,
          color: onTap == null
              ? scheme.onSurfaceVariant.withAlpha(0x66)
              : highlighted
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// ±10 s nudge. The glyphs carry the numeral, so unlike the lesson-skip buttons
/// these must NOT be mirrored in RTL — time direction isn't reading direction,
/// and a flipped "10" reads as nonsense.
class _SeekButton extends StatelessWidget {
  const _SeekButton({super.key, required this.forward, required this.onTap});

  final bool forward;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: onTap,
      tooltip: forward ? 'تقديم ١٠ ثوانٍ' : 'إرجاع ١٠ ثوانٍ',
      icon: Icon(
        forward ? Icons.forward_10_rounded : Icons.replay_10_rounded,
        size: 28,
        color: scheme.onSurface,
      ),
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.forward, required this.enabled, this.onTap});

  final bool forward;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(
          // The transport row is pinned LTR, so these are the natural glyphs:
          // no mirroring, and they point the way they move.
          forward ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
          size: 26,
          color: scheme.onSurface,
        ),
      ),
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.showDivider,
    this.onTap,
  });

  final CatalogChapter chapter;
  final bool showDivider;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masar = masarColorsOf(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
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
            vertical: 11,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (chapter.startSeconds != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12, top: 2),
                  child: Text(
                    clockLabelLtr(Duration(seconds: chapter.startSeconds!)),
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: kMonoFont,
                      fontSize: 11,
                      color: scheme.primary,
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  chapter.title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.6,
                    color: onTap == null ? masar.textMuted : scheme.onSurface,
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

/// Shown in the text panel when a lesson has no script. Says why, and that the
/// audio is unaffected — the absence is the foundation's, not a failure here.
class _NoTextForLesson extends StatelessWidget {
  const _NoTextForLesson({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.subject_outlined,
              size: 28,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 10),
            Text(
              'لا يوجد نص لهذا الدرس',
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurface, fontSize: 14),
            ),
            const SizedBox(height: 6),
            Text(
              'لم يُنشر تفريغ نصي له في مصدره. الصوت يعمل كالمعتاد.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 12,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The «النص» control. Muted rather than missing when a lesson has no script:
/// the reader should learn this lesson has no text, not wonder where the
/// button went.
class _TextToggle extends StatelessWidget {
  const _TextToggle({
    required this.on,
    required this.available,
    required this.onTap,
  });

  final bool on;
  final bool available;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masar = masarColorsOf(context);
    final color = !available
        ? masar.textFaint
        : on
        ? scheme.primary
        : scheme.onSurfaceVariant;

    return Tooltip(
      message: available ? 'نص الدرس' : 'لا يوجد نص لهذا الدرس',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Row(
          children: [
            Icon(
              available ? Icons.subject_rounded : Icons.subject_outlined,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 5),
            Text(
              'النص',
              style: theme.textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: on && available ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
