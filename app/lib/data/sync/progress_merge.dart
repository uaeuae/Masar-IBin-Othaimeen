import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/database.dart';
import 'progress_snapshot.dart';

class MergeResult {
  const MergeResult({
    this.lessonsAdded = 0,
    this.lessonsUpdated = 0,
    this.journeysAdded = 0,
    this.journeysUpdated = 0,
    this.prefsAdopted = const {},
  });

  final int lessonsAdded;
  final int lessonsUpdated;
  final int journeysAdded;
  final int journeysUpdated;
  final Set<String> prefsAdopted;

  bool get changedAnything =>
      lessonsAdded + lessonsUpdated + journeysAdded + journeysUpdated > 0 ||
      prefsAdopted.isNotEmpty;
}

/// Folds [snapshot] into this device's progress.
///
/// The same function serves a file import and an iCloud pull, so it has to be
/// safe to run any number of times, in any order, on either phone:
///  * it never deletes;
///  * a lesson's position follows whichever side touched it last
///    (`updatedAt`), and that side's timestamps are written as they are, never
///    "now", so the next merge sees no change;
///  * a finished lesson stays finished, whichever side finished it;
///  * settings already set on this phone win. Only settings this phone has
///    never had are adopted, so importing can't flip something just changed.
Future<MergeResult> mergeSnapshot(
  AppDatabase db,
  SharedPreferences prefs,
  ProgressSnapshot snapshot,
) async {
  var lessonsAdded = 0, lessonsUpdated = 0;
  var journeysAdded = 0, journeysUpdated = 0;

  await db.transaction(() async {
    final localLessons = {
      for (final row in await db.select(db.lessonProgress).get())
        row.videoId: row,
    };
    for (final remote in snapshot.lessons) {
      final local = localLessons[remote.videoId];
      if (local == null) {
        await db
            .into(db.lessonProgress)
            .insert(
              LessonProgressCompanion.insert(
                videoId: remote.videoId,
                watchedSeconds: Value(remote.watchedSeconds),
                durationSeconds: Value(remote.durationSeconds),
                completed: Value(remote.completed),
                dismissed: Value(remote.dismissed),
                lastWatchedAt: remote.lastWatchedAt,
                updatedAt: remote.updatedAt,
              ),
            );
        lessonsAdded++;
        continue;
      }
      final remoteNewer = remote.updatedAt.isAfter(local.updatedAt);
      final merged = local.copyWith(
        watchedSeconds: remoteNewer ? remote.watchedSeconds : null,
        durationSeconds: Value(
          (remoteNewer ? remote.durationSeconds : null) ??
              local.durationSeconds ??
              remote.durationSeconds,
        ),
        dismissed: remoteNewer ? remote.dismissed : null,
        updatedAt: remoteNewer ? remote.updatedAt : null,
        completed: local.completed || remote.completed,
        lastWatchedAt: remote.lastWatchedAt.isAfter(local.lastWatchedAt)
            ? remote.lastWatchedAt
            : null,
      );
      if (merged != local) {
        await db.update(db.lessonProgress).replace(merged);
        lessonsUpdated++;
      }
    }

    final localJourneys = {
      for (final row in await db.select(db.journeyEnrollments).get())
        row.journeySlug: row,
    };
    for (final remote in snapshot.journeys) {
      final local = localJourneys[remote.journeySlug];
      if (local == null) {
        await db
            .into(db.journeyEnrollments)
            .insert(
              JourneyEnrollmentsCompanion.insert(
                journeySlug: remote.journeySlug,
                enrolledAt: remote.enrolledAt,
                lastActivityAt: remote.lastActivityAt,
                dismissed: Value(remote.dismissed),
              ),
            );
        journeysAdded++;
        continue;
      }
      // Removing a مسار doesn't stamp anything, so the side that was active
      // more recently decides whether it shows; on a tie, a removal stands.
      final dismissed = remote.lastActivityAt.isAfter(local.lastActivityAt)
          ? remote.dismissed
          : local.lastActivityAt.isAfter(remote.lastActivityAt)
          ? local.dismissed
          : local.dismissed || remote.dismissed;
      final merged = local.copyWith(
        enrolledAt: remote.enrolledAt.isBefore(local.enrolledAt)
            ? remote.enrolledAt
            : null,
        lastActivityAt: remote.lastActivityAt.isAfter(local.lastActivityAt)
            ? remote.lastActivityAt
            : null,
        dismissed: dismissed,
      );
      if (merged != local) {
        await db.update(db.journeyEnrollments).replace(merged);
        journeysUpdated++;
      }
    }
  });

  final adopted = <String>{};
  for (final MapEntry(:key, :value) in snapshot.prefs.entries) {
    if (key == 'seen_coach_marks' && value is List<String>) {
      // A hint seen on either phone has been seen.
      final local = prefs.getStringList(key) ?? const [];
      final union = {...local, ...value};
      if (union.length != local.length) {
        await prefs.setStringList(key, union.toList());
        adopted.add(key);
      }
      continue;
    }
    if (prefs.containsKey(key)) continue;
    switch (value) {
      case final String s:
        await prefs.setString(key, s);
      case final bool b:
        await prefs.setBool(key, b);
      default:
        continue;
    }
    adopted.add(key);
  }

  return MergeResult(
    lessonsAdded: lessonsAdded,
    lessonsUpdated: lessonsUpdated,
    journeysAdded: journeysAdded,
    journeysUpdated: journeysUpdated,
    prefsAdopted: adopted,
  );
}
