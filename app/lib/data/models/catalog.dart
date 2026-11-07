import 'package:freezed_annotation/freezed_annotation.dart';

import 'enums.dart';

part 'catalog.freezed.dart';
part 'catalog.g.dart';

/// The compiled content snapshot the app consumes. Produced by the ingestion
/// pipeline (`publish:catalog`); a copy is bundled in the app for offline
/// first-run. Only active series and published journeys are ever exported,
/// so those carry no status field — lessons do, because removed YouTube
/// videos ship as `unavailable` rather than disappearing.
@freezed
abstract class CatalogData with _$CatalogData {
  const factory CatalogData({
    required int version,
    DateTime? generatedAt,
    @Default([]) List<CatalogScholar> scholars,
    @Default([]) List<CatalogScience> sciences,
    @Default([]) List<CatalogSeries> series,
    @Default([]) List<CatalogJourney> journeys,
  }) = _CatalogData;

  factory CatalogData.fromJson(Map<String, dynamic> json) =>
      _$CatalogDataFromJson(json);
}

/// A scholar whose lessons the app carries. Every series belongs to exactly
/// one scholar; attribution is per-scholar (each has his own rights-holding
/// foundation).
@freezed
abstract class CatalogScholar with _$CatalogScholar {
  const factory CatalogScholar({
    required String slug,
    required String nameAr,

    /// The شهرة, for places the full name does not fit. Null falls back.
    String? shortNameAr,

    /// Single letter for his roundel — curated, since it comes from the شهرة.
    @Default('؟') String initialAr,

    /// Palette key resolved by the theme: green | blue | gold.
    @Default('green') String accent,
    String? honorificAr,

    /// active | coming_soon — announced but not yet ingested.
    @Default('active') String status,
    required String foundationAr,
    String? website,
    String? youtubeUrl,
    @Default(0) int sortOrder,
  }) = _CatalogScholar;

  factory CatalogScholar.fromJson(Map<String, dynamic> json) =>
      _$CatalogScholarFromJson(json);
}

@freezed
abstract class CatalogScience with _$CatalogScience {
  const factory CatalogScience({
    required String slug,
    required String nameAr,
    String? descriptionAr,
    String? icon,
    @Default(0) int sortOrder,
  }) = _CatalogScience;

  factory CatalogScience.fromJson(Map<String, dynamic> json) =>
      _$CatalogScienceFromJson(json);
}

@freezed
abstract class CatalogSeries with _$CatalogSeries {
  const factory CatalogSeries({
    required String slug,
    required String science,
    @Default('ibn-uthaymeen') String scholar,
    required String titleAr,
    String? descriptionAr,
    String? thumbnailUrl,
    JourneyLevel? level,
    @Default(LessonMedia.video) LessonMedia media,

    /// Who wrote the matn — usually not the scholar explaining it.
    String? bookAuthorAr,

    /// Audio companions: set on the audio edition (slug of the video series
    /// it mirrors) — such series are hidden from library browse. Video series
    /// carry the reverse link in [companionSlug].
    String? companionOf,
    String? companionSlug,
    @Default([]) List<CatalogLesson> lessons,
  }) = _CatalogSeries;

  factory CatalogSeries.fromJson(Map<String, dynamic> json) =>
      _$CatalogSeriesFromJson(json);
}

@freezed
abstract class CatalogLesson with _$CatalogLesson {
  const factory CatalogLesson({
    /// External id: YouTube video id, or the site lesson uuid for audio.
    required String youtubeVideoId,
    required int position,
    required String titleAr,
    int? durationSeconds,
    DateTime? publishedAt,
    @Default(LessonStatus.active) LessonStatus status,
    @Default(LessonMedia.video) LessonMedia media,
    String? audioUrl,

    /// Null when the lesson has no read-along script bundled under
    /// `assets/texts/` — 114 of the 500 audio lessons.
    LessonTextKind? textKind,

    /// Playback correction in dB toward a common loudness, from the measured
    /// level of the source file. Null until the lesson has been measured.
    double? gainDb,
    @Default([]) List<CatalogChapter> chapters,
  }) = _CatalogLesson;

  factory CatalogLesson.fromJson(Map<String, dynamic> json) =>
      _$CatalogLessonFromJson(json);
}

/// A timestamped marker inside an audio lesson (باب/حديث + the matn passage).
@freezed
abstract class CatalogChapter with _$CatalogChapter {
  const factory CatalogChapter({
    int? startSeconds,
    required String title,
    @Default('') String body,
  }) = _CatalogChapter;

  factory CatalogChapter.fromJson(Map<String, dynamic> json) =>
      _$CatalogChapterFromJson(json);
}

@freezed
abstract class CatalogJourney with _$CatalogJourney {
  const factory CatalogJourney({
    required String slug,
    required String titleAr,
    String? descriptionAr,
    required JourneyLevel level,
    String? science,
    String? coverUrl,
    @Default(0) int sortOrder,
    @Default([]) List<CatalogStage> stages,
  }) = _CatalogJourney;

  factory CatalogJourney.fromJson(Map<String, dynamic> json) =>
      _$CatalogJourneyFromJson(json);
}

@freezed
abstract class CatalogStage with _$CatalogStage {
  const factory CatalogStage({
    required String titleAr,
    String? descriptionAr,
    @Default([]) List<CatalogStageItem> items,
  }) = _CatalogStage;

  factory CatalogStage.fromJson(Map<String, dynamic> json) =>
      _$CatalogStageFromJson(json);
}

@freezed
abstract class CatalogStageItem with _$CatalogStageItem {
  const factory CatalogStageItem({
    @Default('series') String type,
    required String series,
  }) = _CatalogStageItem;

  factory CatalogStageItem.fromJson(Map<String, dynamic> json) =>
      _$CatalogStageItemFromJson(json);
}
