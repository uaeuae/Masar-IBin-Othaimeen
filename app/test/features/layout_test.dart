import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:masar/core/widgets/masar_nav_bar.dart';
import 'package:masar/core/widgets/masar_rail.dart';

import '../support/pump_app.dart';

/// Every screen, rendered at the sizes the app actually ships to.
///
/// This file exists because two overflows shipped unnoticed — the sciences grid
/// by 19pt and the sort-chip row by 30pt — and no test caught them. The default
/// test surface is 800x600, which is wider and shorter than any phone, so a row
/// that cannot fit an iPhone still fits the harness. Anything laid out for the
/// app's targets has to be asserted at the app's actual sizes.
///
/// It grew a device matrix the day a tester opened the app on an iPad and got a
/// phone-sized column in a grey box. Width classes now decide the layout, so
/// each class gets a device here — and the folding iPhone, whose inner display
/// is reported (not by Apple) near 626×890pt, lands in the medium class with an
/// iPad in portrait.
///
/// `takeException()` is the assertion: a `RenderFlex overflowed` is reported as
/// a caught exception rather than a failure, so a test that never asks for it
/// passes straight through the bug.
void main() {
  const devices = <(String, Size)>[
    // iPhone 16 Pro — the device this shipped to first.
    ('iPhone portrait', Size(402, 874)),
    // The foldable's inner display does not honour a portrait lock, so phone
    // landscape is a real layout, not a corner case.
    ('iPhone landscape', Size(874, 402)),
    // Folding iPhone, inner display (approximate; press figures).
    ('foldable inner display', Size(626, 890)),
    // iPad 11" portrait — the tester's device.
    ('iPad portrait', Size(834, 1194)),
    // iPad 13" landscape — the widest shipping target.
    ('iPad landscape', Size(1376, 1032)),
  ];

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
  }

  /// Also checks a reader who has turned text size up, which is the more
  /// common way a layout that "just fits" stops fitting.
  void useLargeText(WidgetTester tester) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> openPlayer(WidgetTester tester) async {
    final context = tester.element(find.byType(Navigator).first);
    GoRouter.of(
      context,
    ).push('/player/fx-riyd-01?series=sharh-riyad-alsalihin');
    await tester.pumpAndSettle();
  }

  for (final (device, size) in devices) {
    for (final (label, scale) in [
      ('', false),
      // Large text only where it is likely: a phone held normally.
      if (size.width < 600 && size.height > size.width)
        (' with large text', true),
    ]) {
      /// Boots home, then clears whatever the first frame reported before
      /// navigating. Without this every case inherits the home screen's own
      /// overflow and they all fail pointing at the wrong screen — which is
      /// exactly what happened the first time this file was written.
      Future<void> settleHome(WidgetTester tester) async {
        useSize(tester, size);
        if (scale) useLargeText(tester);
        await tester.pumpAndSettle();
      }

      group('$device$label:', () {
        testApp('the home tab holds together', (tester, app) async {
          await settleHome(tester);
          expect(tester.takeException(), isNull);
        });

        testApp('the library holds together', (tester, app) async {
          await settleHome(tester);
          tester.takeException();
          await tester.tap(find.text('المكتبة').last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testApp('a science list holds together', (tester, app) async {
          await settleHome(tester);
          tester.takeException();
          final context = tester.element(find.byType(Navigator).first);
          GoRouter.of(context).push('/science/aqeedah');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testApp('the journeys tab holds together', (tester, app) async {
          await settleHome(tester);
          tester.takeException();
          await tester.tap(find.text('المسارات').last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testApp('a scholar page holds together', (tester, app) async {
          await settleHome(tester);
          tester.takeException();
          final context = tester.element(find.byType(Navigator).first);
          GoRouter.of(context).push('/scholar/ibn-uthaymeen');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testApp('the audio player holds together', (tester, app) async {
          await settleHome(tester);
          tester.takeException();
          await openPlayer(tester);
          expect(tester.takeException(), isNull);
        });
      });
    }
  }

  group('iPad portrait (medium):', () {
    const size = Size(834, 1194);

    testApp('fills the screen with grouped bottom tabs, no rail', (
      tester,
      app,
    ) async {
      useSize(tester, size);
      await tester.pumpAndSettle();
      // The bar spans the window: the letterbox is gone.
      expect(tester.getSize(find.byType(MasarNavBar)).width, size.width);
      expect(find.byType(MasarRail), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testApp('the sciences grid is three across', (tester, app) async {
      useSize(tester, size);
      await tester.pumpAndSettle();
      await tester.tap(find.text('المكتبة').last);
      await tester.pumpAndSettle();
      final tiles = find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Card),
      );
      expect(tiles, findsAtLeastNWidgets(4));
      final rowTop = tester.getTopLeft(tiles.at(0)).dy;
      expect(tester.getTopLeft(tiles.at(1)).dy, rowTop);
      expect(tester.getTopLeft(tiles.at(2)).dy, rowTop);
      expect(tester.getTopLeft(tiles.at(3)).dy, isNot(rowTop));
    });
  });

  group('iPad landscape (expanded):', () {
    const size = Size(1376, 1032);

    testApp('navigates with a side rail instead of bottom tabs', (
      tester,
      app,
    ) async {
      useSize(tester, size);
      await tester.pumpAndSettle();
      expect(find.byType(MasarRail), findsOneWidget);
      expect(find.byType(MasarNavBar), findsNothing);
      // The rail is on the start edge, which in RTL is the right.
      final rail = tester.getRect(find.byType(MasarRail));
      expect(rail.right, size.width);
      expect(rail.width, kMasarRailWidth);
      // And it still switches tabs.
      await tester.tap(
        find.descendant(
          of: find.byType(MasarRail),
          matching: find.text('المكتبة'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('العلوم'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testApp('the sciences grid is four across', (tester, app) async {
      useSize(tester, size);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(MasarRail),
          matching: find.text('المكتبة'),
        ),
      );
      await tester.pumpAndSettle();
      final tiles = find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Card),
      );
      expect(tiles, findsAtLeastNWidgets(5));
      final rowTop = tester.getTopLeft(tiles.at(0)).dy;
      for (var i = 1; i < 4; i++) {
        expect(tester.getTopLeft(tiles.at(i)).dy, rowTop);
      }
      expect(tester.getTopLeft(tiles.at(4)).dy, isNot(rowTop));
    });

    testApp('the player shows controls and the read-along pane together', (
      tester,
      app,
    ) async {
      useSize(tester, size);
      await tester.pumpAndSettle();
      await openPlayer(tester);
      // Transport on one side, the pane's own «النص» / «فهرس الدرس» switch on
      // the other, both on screen at once without scrolling.
      expect(find.text('فهرس الدرس'), findsWidgets);
      expect(find.text('النص'), findsWidgets);
      expect(
        find.byIcon(Icons.pause_rounded).evaluate().isNotEmpty ||
            find.byIcon(Icons.play_arrow_rounded).evaluate().isNotEmpty,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  });

  testApp('folding open and closed re-lays out the live shell', (
    tester,
    app,
  ) async {
    // Closed: a phone.
    useSize(tester, const Size(402, 874));
    await tester.pumpAndSettle();
    expect(find.byType(MasarNavBar), findsOneWidget);
    expect(find.byType(MasarRail), findsNothing);

    // Opened all the way to a landscape iPad's width, without a restart.
    tester.view.physicalSize = const Size(1376, 1032) * 3;
    await tester.pumpAndSettle();
    expect(find.byType(MasarRail), findsOneWidget);
    expect(find.byType(MasarNavBar), findsNothing);
    expect(tester.takeException(), isNull);

    // And closed again.
    tester.view.physicalSize = const Size(402, 874) * 3;
    await tester.pumpAndSettle();
    expect(find.byType(MasarNavBar), findsOneWidget);
    expect(find.byType(MasarRail), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
