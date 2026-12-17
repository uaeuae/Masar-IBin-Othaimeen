import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:masar/data/catalog_repository.dart';
import 'package:masar/data/models/catalog.dart';
import 'package:masar/data/progress_repository.dart';
import 'package:masar/features/player/lesson_text.dart';
import 'package:masar/features/player/lesson_text_providers.dart';

import 'pump_app.dart';

/// Renders the App Store screenshots: the real app, catalogue and fonts, at
/// the exact pixel sizes App Store Connect takes. There is no Mac to run a
/// simulator on. Not named `_test`, so the normal suite skips it. Run:
///
///     flutter test test/support/store_screenshots.dart
///
/// Writes to `build/store-screenshots/`. Apple rejects PNGs with an alpha
/// channel, so flatten them to RGB before uploading.
class _DiskBundle extends CachingAssetBundle {
  // Synchronous reads: real async file I/O never completes under FakeAsync.
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
    return loader.load();
  }

  const dir = 'assets/fonts';
  await load('IBMPlexSansArabic', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      '$dir/IBMPlexSansArabic-$w.ttf',
  ]);
  await load('Amiri', ['$dir/Amiri-Regular.ttf', '$dir/Amiri-Bold.ttf']);
  await load('IBMPlexMono', [
    '$dir/IBMPlexMono-Regular.ttf',
    '$dir/IBMPlexMono-Medium.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT']!;
  await load('MaterialIcons', [
    '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  ]);
}

void main() {
  setUpAll(_loadFonts);

  const series = 'sharh-kitab-altawhid-audio';
  final catalog =
      jsonDecode(File('assets/catalog/catalog.json').readAsStringSync())
          as Map<String, dynamic>;
  List<String> lessonsOf(String slug) => [
    for (final s in catalog['series'] as List)
      if (s['slug'] == slug)
        for (final l in s['lessons'] as List) l['youtube_video_id'] as String,
  ];
  final lessons = lessonsOf(series);
  final fiqh = lessonsOf('sharh-zad-taharah-audio');

  void shot(
    String name,
    Size size,
    double ratio,
    String? route, {
    Future<void> Function(WidgetTester, PumpedApp)? then,
  }) {
    testApp(
      name,
      importCatalog: false,
      seed: (db) async {
        await CatalogRepository(
          db,
        ).importCatalog(CatalogData.fromJson(catalog));
        final progress = ProgressRepository(db);
        await progress.enroll('masar-alaqeedah');
        await progress.enroll('masar-alfiqh');
        for (final id in [...lessons.take(12), ...fiqh.take(9)]) {
          await progress.markCompleted(id);
        }
      },
      overrides: [
        lessonTextRepositoryProvider.overrideWithValue(
          LessonTextRepository(bundle: _DiskBundle()),
        ),
      ],
      (tester, app) async {
        debugDisableShadows = false;
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = ratio;
          await tester.pumpAndSettle();
          if (route != null) {
            final router = GoRouter.of(
              tester.element(find.byType(Navigator).first),
            );
            const tabs = ['/journeys', '/library'];
            tabs.contains(route)
                ? router.go(route)
                : router.push(route).ignore();
            await tester.pumpAndSettle();
          }
          if (then != null) await then(tester, app);
          expect(tester.takeException(), isNull);

          await tester.runAsync(() async {
            final image = await captureImage(
              tester.element(find.byType(Navigator).first),
            );
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File('build/store-screenshots/$name.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
        } finally {
          debugDisableShadows = true;
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }

  Future<void> play(WidgetTester tester, PumpedApp app) async {
    app.audioEngine.playingController.add(true);
    for (final s in [1229, 1230, 1231]) {
      app.audioEngine.positionsController.add(Duration(seconds: s));
      await tester.pump(const Duration(milliseconds: 600));
    }
    await tester.pumpAndSettle();
    // The mono font has no Arabic digits. iOS falls back to a system face for
    // «١×»; the test engine has no system faces and would draw an empty box.
    final speed = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.textContaining('×'),
        matching: find.byType(RichText),
      ),
    );
    final span = speed.text as TextSpan;
    speed.text = TextSpan(
      text: span.text,
      style: span.style?.copyWith(fontFamily: 'IBMPlexSansArabic'),
    );
    await tester.pump();
  }

  const ipad = Size(2752, 2064);
  final player = '/player/${lessons[3]}?series=$series';

  shot('ipad-01-home', ipad, 2, null);
  shot('ipad-02-journey', ipad, 2, '/journey/masar-alfiqh');
  shot('ipad-03-player', ipad, 2, player, then: play);
  shot('ipad-04-journeys', ipad, 2, '/journeys');
  shot('ipad-05-library', ipad, 2, '/library');
  // Not Settings: it names Android, which App Review guideline 2.3.10 does not
  // want in store metadata.
}
