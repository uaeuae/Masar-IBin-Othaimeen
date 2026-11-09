import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:masar/data/db/database.dart';
import 'package:masar/data/progress_repository.dart';
import 'package:masar/data/sync/progress_merge.dart';
import 'package:masar/data/sync/progress_snapshot.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_db.dart';

/// Two phones, each with its own database and settings. The merge rules are
/// checked from the point of view that matters: what the reader sees on the
/// phone that received the progress.
void main() {
  final t0 = DateTime.utc(2026, 11, 1, 8);
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

  late AppDatabase oldDb, newDb;
  late SharedPreferences prefs;

  ProgressRepository repoAt(AppDatabase db, DateTime when) =>
      ProgressRepository(db, clock: () => when);

  Future<LessonProgressData?> row(AppDatabase db, String id) =>
      repoAt(db, t0).getProgress(id);

  setUp(() async {
    oldDb = openTestDatabase();
    newDb = openTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<ProgressSnapshot> captureOld([
    Map<String, Object> oldPrefs = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(oldPrefs);
    final p = await SharedPreferences.getInstance();
    final snap = await ProgressSnapshot.capture(oldDb, p, now: at(100));
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    return snap;
  }

  test('a fresh phone receives every position, completion and مسار', () async {
    await repoAt(oldDb, at(1)).saveWatchPosition(
      videoId: 'a',
      watchedSeconds: 600,
      durationSeconds: 3600,
    );
    await repoAt(oldDb, at(2)).markCompleted('b', durationSeconds: 1200);
    await repoAt(oldDb, at(3)).enroll('aqeedah');

    final snap = await captureOld({
      'theme_mode': 'dark',
      'autoplay_next': false,
    });
    final result = await mergeSnapshot(newDb, prefs, snap);

    expect(result.lessonsAdded, 2);
    expect(result.journeysAdded, 1);
    expect((await row(newDb, 'a'))!.watchedSeconds, 600);
    expect((await row(newDb, 'b'))!.completed, isTrue);
    expect(prefs.getString('theme_mode'), 'dark');
    expect(prefs.getBool('autoplay_next'), isFalse);
  });

  test('survives a round trip through the encoded file', () async {
    await repoAt(
      oldDb,
      at(1),
    ).saveWatchPosition(videoId: 'a', watchedSeconds: 61);
    await repoAt(oldDb, at(2)).enroll('fiqh');
    final snap = await captureOld({
      'seen_coach_marks': ['home'],
    });

    final decoded = ProgressSnapshot.decode(snap.encode());

    expect(decoded.lessons.single.videoId, 'a');
    expect(decoded.lessons.single.watchedSeconds, 61);
    expect(decoded.lessons.single.updatedAt, snap.lessons.single.updatedAt);
    expect(decoded.journeys.single.journeySlug, 'fiqh');
    expect(decoded.prefs['seen_coach_marks'], ['home']);
  });

  test(
    'the later listen wins the position, whichever phone it was on',
    () async {
      await repoAt(
        oldDb,
        at(10),
      ).saveWatchPosition(videoId: 'a', watchedSeconds: 900);
      await repoAt(
        newDb,
        at(5),
      ).saveWatchPosition(videoId: 'a', watchedSeconds: 100);
      await mergeSnapshot(newDb, prefs, await captureOld());
      expect((await row(newDb, 'a'))!.watchedSeconds, 900);

      // And the other way round: this phone's newer position is kept.
      await repoAt(
        newDb,
        at(20),
      ).saveWatchPosition(videoId: 'a', watchedSeconds: 1500);
      await mergeSnapshot(newDb, prefs, await captureOld());
      expect((await row(newDb, 'a'))!.watchedSeconds, 1500);
    },
  );

  test(
    'a finished lesson stays finished even under a newer position',
    () async {
      await repoAt(oldDb, at(1)).markCompleted('a', durationSeconds: 1200);
      await repoAt(
        newDb,
        at(9),
      ).saveWatchPosition(videoId: 'a', watchedSeconds: 30);

      await mergeSnapshot(newDb, prefs, await captureOld());

      final merged = (await row(newDb, 'a'))!;
      expect(merged.completed, isTrue);
      expect(merged.watchedSeconds, 30);
    },
  );

  test(
    'keeps the remote timestamps, so merging again changes nothing',
    () async {
      await repoAt(
        oldDb,
        at(7),
      ).saveWatchPosition(videoId: 'a', watchedSeconds: 70);
      await repoAt(oldDb, at(8)).enroll('hadith');
      final snap = await captureOld({'theme_mode': 'light'});

      final first = await mergeSnapshot(newDb, prefs, snap);
      expect(first.changedAnything, isTrue);
      expect(
        (await row(newDb, 'a'))!.updatedAt.isAtSameMomentAs(at(7)),
        isTrue,
      );

      final second = await mergeSnapshot(newDb, prefs, snap);
      expect(second.changedAnything, isFalse);
    },
  );

  test('never deletes what only this phone has', () async {
    await repoAt(
      newDb,
      at(1),
    ).saveWatchPosition(videoId: 'only-here', watchedSeconds: 5);
    await repoAt(newDb, at(1)).enroll('only-here');

    await mergeSnapshot(newDb, prefs, await captureOld());

    expect(await row(newDb, 'only-here'), isNotNull);
    expect(await newDb.select(newDb.journeyEnrollments).get(), hasLength(1));
  });

  test("this phone's settings win; only missing ones are adopted", () async {
    final snap = await captureOld({
      'theme_mode': 'dark',
      'show_lesson_text': false,
      'seen_coach_marks': ['player'],
    });
    await prefs.setString('theme_mode', 'light');
    await prefs.setStringList('seen_coach_marks', ['home']);

    final result = await mergeSnapshot(newDb, prefs, snap);

    expect(prefs.getString('theme_mode'), 'light');
    expect(prefs.getBool('show_lesson_text'), isFalse);
    expect(prefs.getStringList('seen_coach_marks')!.toSet(), {
      'home',
      'player',
    });
    expect(result.prefsAdopted, {'show_lesson_text', 'seen_coach_marks'});
  });

  test('device-only settings are not carried', () async {
    final snap = await captureOld({
      'downloads_allow_mobile_data': true,
      'daily_reminder': true,
    });
    expect(snap.prefs, isEmpty);
  });

  test(
    'a removed مسار stays removed unless the other phone used it since',
    () async {
      await repoAt(oldDb, at(1)).enroll('j');
      await repoAt(newDb, at(1)).enroll('j');
      await repoAt(newDb, at(1)).leaveJourney('j');

      await mergeSnapshot(newDb, prefs, await captureOld());
      expect(
        (await newDb.select(newDb.journeyEnrollments).getSingle()).dismissed,
        isTrue,
      );

      await repoAt(oldDb, at(30)).touchEnrollment('j');
      await mergeSnapshot(newDb, prefs, await captureOld());
      expect(
        (await newDb.select(newDb.journeyEnrollments).getSingle()).dismissed,
        isFalse,
      );
    },
  );

  group('decode rejects', () {
    for (final (name, source) in [
      ('non-JSON', 'not json'),
      ('another app\'s JSON', '{"lessons":[]}'),
      (
        'a newer version',
        '{"app":"masar-progress","v":99,"lessons":[],"journeys":[]}',
      ),
      (
        'a malformed row',
        '{"app":"masar-progress","v":1,"lessons":[["a"]],"journeys":[]}',
      ),
    ]) {
      test(name, () {
        expect(
          () => ProgressSnapshot.decode(source),
          throwsA(isA<SnapshotFormatException>()),
        );
      });
    }
  });

  test(
    'over budget, it drops old unfinished positions and keeps finished ones',
    () async {
      for (var i = 0; i < 300; i++) {
        await repoAt(oldDb, at(i)).saveWatchPosition(
          videoId: 'lesson-${i.toString().padLeft(4, '0')}',
          watchedSeconds: i,
        );
      }
      await repoAt(oldDb, at(0)).markCompleted('done-early');
      final snap = await captureOld();
      final full = utf8.encode(snap.encode()).length;

      final trimmed = ProgressSnapshot.decode(snap.encode(maxBytes: full ~/ 2));

      expect(
        utf8.encode(snap.encode(maxBytes: full ~/ 2)).length,
        lessThanOrEqualTo(full ~/ 2),
      );
      final ids = trimmed.lessons.map((l) => l.videoId).toSet();
      expect(ids, contains('done-early'));
      expect(ids, contains('lesson-0299'));
      expect(ids, isNot(contains('lesson-0000')));
    },
  );
}
