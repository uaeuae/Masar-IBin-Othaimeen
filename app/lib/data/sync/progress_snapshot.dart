import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../db/database.dart';

/// Thrown for a file or iCloud value that is not a progress snapshot this app
/// can read. Nothing is written when it is thrown.
class SnapshotFormatException implements Exception {
  const SnapshotFormatException(this.message);
  final String message;
  @override
  String toString() => 'SnapshotFormatException: $message';
}

class LessonProgressEntry {
  const LessonProgressEntry({
    required this.videoId,
    required this.watchedSeconds,
    required this.durationSeconds,
    required this.completed,
    required this.dismissed,
    required this.lastWatchedAt,
    required this.updatedAt,
  });

  final String videoId;
  final int watchedSeconds;
  final int? durationSeconds;
  final bool completed;
  final bool dismissed;
  final DateTime lastWatchedAt;
  final DateTime updatedAt;

  factory LessonProgressEntry.fromRow(LessonProgressData row) =>
      LessonProgressEntry(
        videoId: row.videoId,
        watchedSeconds: row.watchedSeconds,
        durationSeconds: row.durationSeconds,
        completed: row.completed,
        dismissed: row.dismissed,
        lastWatchedAt: row.lastWatchedAt,
        updatedAt: row.updatedAt,
      );

  /// Compact on purpose: iCloud's key-value store gives an app 1 MB in all,
  /// and a full library is thousands of rows.
  List<Object?> toJson() => [
    videoId,
    watchedSeconds,
    durationSeconds,
    completed ? 1 : 0,
    dismissed ? 1 : 0,
    _seconds(lastWatchedAt),
    _seconds(updatedAt),
  ];

  static LessonProgressEntry fromJson(Object? json) {
    if (json is! List || json.length < 7) {
      throw const SnapshotFormatException('bad lesson row');
    }
    return LessonProgressEntry(
      videoId: _string(json[0]),
      watchedSeconds: _int(json[1]),
      durationSeconds: json[2] == null ? null : _int(json[2]),
      completed: _int(json[3]) != 0,
      dismissed: _int(json[4]) != 0,
      lastWatchedAt: _time(json[5]),
      updatedAt: _time(json[6]),
    );
  }
}

class JourneyEntry {
  const JourneyEntry({
    required this.journeySlug,
    required this.enrolledAt,
    required this.lastActivityAt,
    required this.dismissed,
  });

  final String journeySlug;
  final DateTime enrolledAt;
  final DateTime lastActivityAt;
  final bool dismissed;

  factory JourneyEntry.fromRow(JourneyEnrollment row) => JourneyEntry(
    journeySlug: row.journeySlug,
    enrolledAt: row.enrolledAt,
    lastActivityAt: row.lastActivityAt,
    dismissed: row.dismissed,
  );

  List<Object?> toJson() => [
    journeySlug,
    _seconds(enrolledAt),
    _seconds(lastActivityAt),
    dismissed ? 1 : 0,
  ];

  static JourneyEntry fromJson(Object? json) {
    if (json is! List || json.length < 4) {
      throw const SnapshotFormatException('bad journey row');
    }
    return JourneyEntry(
      journeySlug: _string(json[0]),
      enrolledAt: _time(json[1]),
      lastActivityAt: _time(json[2]),
      dismissed: _int(json[3]) != 0,
    );
  }
}

/// Everything that should follow the reader to a new phone: where they are in
/// each lesson, what they finished, their مسارات, and their settings.
///
/// Downloads are left out on purpose. They are per-device (storage, Wi-Fi
/// choices), and the audio itself can't travel in a few kilobytes anyway.
class ProgressSnapshot {
  const ProgressSnapshot({
    required this.lessons,
    required this.journeys,
    required this.prefs,
    required this.exportedAt,
  });

  static const version = 1;
  static const _marker = 'masar-progress';

  /// Settings worth carrying over. `downloads_allow_mobile_data` and the
  /// reminder are about this phone and this SIM, so they stay behind.
  static const prefKeys = {
    'theme_mode',
    'autoplay_next',
    'show_lesson_text',
    'normalize_volume',
    'preferred_level',
    'seen_coach_marks',
  };

  final List<LessonProgressEntry> lessons;
  final List<JourneyEntry> journeys;

  /// String, bool, or `List<String>` values, keyed by SharedPreferences key.
  final Map<String, Object> prefs;
  final DateTime exportedAt;

  int get completedCount => lessons.where((l) => l.completed).length;
  int get activeJourneyCount => journeys.where((j) => !j.dismissed).length;
  bool get isEmpty => lessons.isEmpty && journeys.isEmpty;

  static Future<ProgressSnapshot> capture(
    AppDatabase db,
    SharedPreferences prefs, {
    DateTime? now,
  }) async {
    final lessonRows = await db.select(db.lessonProgress).get();
    final journeyRows = await db.select(db.journeyEnrollments).get();
    final carried = <String, Object>{};
    for (final key in prefKeys) {
      final value = prefs.get(key);
      if (value is String || value is bool) {
        carried[key] = value!;
      } else if (value is List) {
        carried[key] = value.cast<String>().toList();
      }
    }
    return ProgressSnapshot(
      lessons: [for (final row in lessonRows) LessonProgressEntry.fromRow(row)],
      journeys: [for (final row in journeyRows) JourneyEntry.fromRow(row)],
      prefs: carried,
      exportedAt: now ?? DateTime.now(),
    );
  }

  Map<String, Object?> toJson() => {
    'app': _marker,
    'v': version,
    'exported_at': _seconds(exportedAt),
    'lessons': [for (final l in lessons) l.toJson()],
    'journeys': [for (final j in journeys) j.toJson()],
    'prefs': prefs,
  };

  /// Encoded JSON, trimmed to fit [maxBytes] if given.
  ///
  /// When over budget it drops the least valuable rows first: positions in
  /// lessons that were never finished, oldest first. Finished lessons and
  /// مسارات are what a reader would miss, and they are never dropped.
  String encode({int? maxBytes}) {
    var encoded = jsonEncode(toJson());
    if (maxBytes == null || utf8.encode(encoded).length <= maxBytes) {
      return encoded;
    }
    final droppable = lessons.where((l) => !l.completed).toList()
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    final kept = lessons.toList();
    while (droppable.isNotEmpty) {
      // Drop in chunks: re-encoding after every single row is quadratic.
      final chunk = (droppable.length / 10).ceil();
      kept.removeWhere((l) => droppable.take(chunk).contains(l));
      droppable.removeRange(0, chunk);
      encoded = jsonEncode(
        ProgressSnapshot(
          lessons: kept,
          journeys: journeys,
          prefs: prefs,
          exportedAt: exportedAt,
        ).toJson(),
      );
      if (utf8.encode(encoded).length <= maxBytes) break;
    }
    return encoded;
  }

  static ProgressSnapshot decode(String source) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      throw const SnapshotFormatException('not JSON');
    }
    if (json is! Map || json['app'] != _marker) {
      throw const SnapshotFormatException('not a masar progress file');
    }
    final v = json['v'];
    if (v is! int || v > version) {
      throw SnapshotFormatException('unsupported version $v');
    }
    final lessons = json['lessons'];
    final journeys = json['journeys'];
    final prefs = json['prefs'];
    if (lessons is! List || journeys is! List) {
      throw const SnapshotFormatException('missing rows');
    }
    final carried = <String, Object>{};
    if (prefs is Map) {
      for (final entry in prefs.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || !prefKeys.contains(key)) continue;
        if (value is String || value is bool) {
          carried[key] = value as Object;
        } else if (value is List && value.every((e) => e is String)) {
          carried[key] = value.cast<String>().toList();
        }
      }
    }
    return ProgressSnapshot(
      lessons: [for (final row in lessons) LessonProgressEntry.fromJson(row)],
      journeys: [for (final row in journeys) JourneyEntry.fromJson(row)],
      prefs: carried,
      exportedAt: _time(json['exported_at'] ?? 0),
    );
  }
}

// drift stores DateTime as whole unix seconds, so that is the precision kept.
int _seconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

DateTime _time(Object? v) =>
    DateTime.fromMillisecondsSinceEpoch(_int(v) * 1000);

int _int(Object? v) {
  if (v is int) return v;
  if (v is double && v == v.roundToDouble()) return v.toInt();
  throw const SnapshotFormatException('expected an integer');
}

String _string(Object? v) {
  if (v is String && v.isNotEmpty) return v;
  throw const SnapshotFormatException('expected an id');
}
