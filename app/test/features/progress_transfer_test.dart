import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:masar/data/progress_repository.dart';
import 'package:masar/data/providers.dart';
import 'package:masar/data/sync/progress_snapshot.dart';
import 'package:masar/data/sync/progress_transfer.dart';
import 'package:masar/features/settings/theme_mode_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/test_db.dart';

/// Moving to a phone of the other kind: the old phone saves a file, the new
/// one restores it from Settings.
void main() {
  test(
    'export writes a file the import side can read, and shares it',
    () async {
      final db = openTestDatabase();
      SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
      final prefs = await SharedPreferences.getInstance();
      await ProgressRepository(
        db,
      ).saveWatchPosition(videoId: 'v1', watchedSeconds: 42);
      final tmp = await Directory.systemTemp.createTemp('masar-export-');
      addTearDown(() => tmp.deleteSync(recursive: true));

      String? shared;
      final transfer = ProgressTransfer(
        db: db,
        prefs: prefs,
        tempDir: () async => tmp,
        clock: () => DateTime(2026, 11, 9),
        share: (path, _) async => shared = path,
      );
      await transfer.export();

      expect(shared, endsWith('masar-progress-2026-11-09.json'));
      final back = ProgressSnapshot.decode(File(shared!).readAsStringSync());
      expect(back.lessons.single.watchedSeconds, 42);
      expect(back.prefs['theme_mode'], 'dark');
    },
  );

  /// A file as the old phone would have written it.
  Future<String> fileFromOldPhone() async {
    final oldDb = openTestDatabase();
    await ProgressRepository(
      oldDb,
    ).markCompleted('old-phone-lesson', durationSeconds: 600);
    await ProgressRepository(
      oldDb,
    ).saveWatchPosition(videoId: 'half-heard', watchedSeconds: 300);
    SharedPreferences.setMockInitialValues({'autoplay_next': false});
    final oldPrefs = await SharedPreferences.getInstance();
    final snap = await ProgressSnapshot.capture(oldDb, oldPrefs);
    return snap.encode();
  }

  Future<void> openSettings(WidgetTester tester) async {
    final ctx = tester.element(find.byType(Navigator).first);
    GoRouter.of(ctx).push('/settings');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('استعادة من نسخة'), 300);
  }

  late String oldPhoneFile;
  setUpAll(() async => oldPhoneFile = await fileFromOldPhone());

  testApp(
    'restoring merges the file after the reader confirms',
    (tester, app) async {
      await openSettings(tester);
      await tester.tap(find.text('استعادة من نسخة'));
      await tester.pumpAndSettle();

      // The reader is told what is in the file before anything is written.
      expect(find.text('استعادة التقدّم؟'), findsOneWidget);
      expect(find.textContaining('الدروس: 2'), findsOneWidget);
      expect(find.textContaining('المكتملة منها 1'), findsOneWidget);
      expect(await app.db.select(app.db.lessonProgress).get(), isEmpty);

      await tester.tap(find.text('استعادة'));
      await tester.pumpAndSettle();

      expect(find.text('تمت استعادة تقدّمك'), findsOneWidget);
      final rows = await app.db.select(app.db.lessonProgress).get();
      expect(rows.map((r) => r.videoId).toSet(), {
        'old-phone-lesson',
        'half-heard',
      });
      // The adopted setting is live, not just stored.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      expect(container.read(autoplayProvider), isFalse);
    },
    overrides: [
      progressTransferProvider.overrideWith(
        (ref) => ProgressTransfer(
          db: ref.watch(databaseProvider),
          prefs: ref.watch(sharedPreferencesProvider),
          pick: () async => oldPhoneFile,
          share: (_, _) async {},
        ),
      ),
    ],
  );

  testApp(
    'cancelling the confirmation writes nothing',
    (tester, app) async {
      await openSettings(tester);
      await tester.tap(find.text('استعادة من نسخة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();

      expect(await app.db.select(app.db.lessonProgress).get(), isEmpty);
    },
    overrides: [
      progressTransferProvider.overrideWith(
        (ref) => ProgressTransfer(
          db: ref.watch(databaseProvider),
          prefs: ref.watch(sharedPreferencesProvider),
          pick: () async => oldPhoneFile,
          share: (_, _) async {},
        ),
      ),
    ],
  );

  testApp(
    'a file that is not a progress copy is refused, in plain words',
    (tester, app) async {
      await openSettings(tester);
      await tester.tap(find.text('استعادة من نسخة'));
      await tester.pumpAndSettle();

      expect(
        find.text('هذا الملف ليس نسخة تقدّم من مسار طالب العلم'),
        findsOneWidget,
      );
      expect(find.text('استعادة التقدّم؟'), findsNothing);
    },
    overrides: [
      progressTransferProvider.overrideWith(
        (ref) => ProgressTransfer(
          db: ref.watch(databaseProvider),
          prefs: ref.watch(sharedPreferencesProvider),
          pick: () async => '{"some":"other app"}',
          share: (_, _) async {},
        ),
      ),
    ],
  );
}
