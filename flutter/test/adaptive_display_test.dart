import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display_options.dart';
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const monitor = AdaptiveMonitor(
    index: 1,
    count: 2,
    current: (width: 2560, height: 1440),
    virtual: false,
    modes: [
      (width: 2560, height: 1440),
      (width: 1280, height: 960),
      (width: 1600, height: 1200),
      (width: 1024, height: 768),
    ],
  );

  test(
    'Ruang matches centered Windows frames and preserves pointer mapping',
    () {
      const display = Size(2560, 1440);
      for (final inches in [11, 13]) {
        for (final portrait in [true, false]) {
          final view = TabletViewport(
            portrait ? const Size(820, 1110) : const Size(1210, 743),
            inches: inches,
          );
          final width =
              inches == 11 ? (portrait ? 993 : 2089) : (portrait ? 1080 : 1920);
          final region = view.frame(display);
          expect(
            region,
            Rect.fromLTWH(
              ((2560 - width) ~/ 2).toDouble(),
              0,
              width.toDouble(),
              1440,
            ),
          );
          final t = view.transform(display);
          final center = view.size.center(Offset.zero);
          expect(
            (center - Offset(t.x, t.y)) / t.scale,
            offsetMoreOrLessEquals(region.center),
          );
          expect(
            region.width * t.scale,
            lessThanOrEqualTo(view.size.width + .01),
          );
          expect(
            region.height * t.scale,
            lessThanOrEqualTo(view.size.height + .01),
          );
        }
      }
    },
  );

  test(
    'physical monitors use only supported modes, respecting orientation',
    () {
      const viewport = Size(1280, 960);
      expect(monitor.bestFit(viewport, 100), (width: 1280, height: 960));
      expect(monitor.bestFit(viewport, 125), (width: 1024, height: 768));
      expect(monitor.bestFit(viewport, 80), (width: 1600, height: 1200));
      expect(monitor.bestFit(viewport.flipped, 100), isNull);
      expect(monitor.bestFit(Size.zero, 100), isNull);
    },
  );

  testWidgets(
    'coalesces window changes and ignores keyboard, paused and stale sessions',
    (tester) async {
      final calls = <(int, DisplayMode)>[];
      AdaptiveMonitor? screen = monitor;
      final fit = AdaptiveDisplay(
        monitor: () => screen,
        project: (_) {},
        request: (id, mode) async => calls.add((id, mode)),
      );
      void size(double w) => fit.observe(Size(w, w * .75), keyboard: false);
      size(1280);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, isEmpty);
      fit.select(FitMode.resolution, monitor);
      expect(calls.single, (1, (width: 1280, height: 960)));
      size(1600);
      await tester.pump(const Duration(milliseconds: 220));
      size(1024);
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, hasLength(1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(calls.last, (1, (width: 1024, height: 768)));
      size(1600);
      fit.observe(const Size(1600, 400), keyboard: true);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, hasLength(2));
      size(1024);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, hasLength(2));
      fit.pause(true);
      size(1600);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, hasLength(2));
      fit.pause(false);
      screen = null;
      await tester.pump(const Duration(seconds: 1));
      expect(fit.mode, FitMode.off);
      expect(calls, hasLength(2));
      fit.dispose();
    },
  );

  testWidgets(
    'virtual resolution rotates, restores only its own change, then stops',
    (tester) async {
      AdaptiveMonitor virtual(DisplayMode mode) => AdaptiveMonitor(
            index: 0,
            count: 1,
            current: mode,
            virtual: true,
            modes: const [],
          );
      final original = virtual((width: 1920, height: 1080));
      var screen = original;
      final calls = <DisplayMode>[];
      final fit = AdaptiveDisplay(
        monitor: () => screen,
        project: (_) {},
        request: (id, mode) async {
          calls.add(mode);
          screen = virtual(mode);
        },
      );
      fit.observe(const Size(1210, 776), keyboard: false);
      fit.select(FitMode.resolution, screen);
      fit.observe(const Size(834, 1152), keyboard: false);
      await tester.pump(const Duration(milliseconds: 500));
      fit.stop();
      expect(calls, [
        (width: 1210, height: 776),
        (width: 834, height: 1152),
        original.current,
      ]);
      fit.select(FitMode.resolution, screen);
      screen = virtual((width: 1024, height: 768));
      fit.stop();
      expect(calls, hasLength(4));
      fit.select(FitMode.resolution, screen);
      fit.observe(const Size(800, 900), keyboard: false);
      fit.dispose();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, hasLength(5));
    },
  );

  testWidgets('workspace choice is local and works in a narrow tablet window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final views = <TabletViewport?>[];
    final fit = AdaptiveDisplay(
      monitor: () => monitor,
      project: views.add,
      request: (_, __) async => fail('Centering must leave the monitor alone'),
    );
    fit.observe(const Size(375, 560), keyboard: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            scrollable: true,
            content: AdaptiveDisplayOptions(
              controller: fit,
              monitor: monitor,
              close: () {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.center_focus_strong));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ruang 13″'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(views.single?.inches, 13);
    fit.stop();
    expect(views.last, isNull);
    fit.dispose();
  });
}
