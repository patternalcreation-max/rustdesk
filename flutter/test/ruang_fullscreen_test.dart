import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/models/model.dart' show CanvasModel, CursorModel, FFI;
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Cursor extends Fake implements CursorModel {
  @override
  bool get lastKeyboardIsVisible => false;
}

class _Session extends Fake implements FFI {
  @override
  final UuidValue sessionId = const Uuid().v4obj();
  @override
  final CursorModel cursorModel = _Cursor();
}

void main() {
  const ipad = Size(1210, 834);
  const desktop = Size(2560, 1440);
  testWidgets('ordinary fit excludes the visible dock and clears on exit',
      (tester) async {
    final session = _Session();
    final canvas = CanvasModel(WeakReference<FFI>(session));
    final original = canvas.getSize();
    canvas.mobileCanvasSize = const Size(1210, 756);
    expect(canvas.getSize(), const Size(1210, 756));
    canvas.mobileCanvasSize = ipad;
    expect(canvas.getSize(), ipad);
    canvas.clear();
    expect(canvas.getSize(), original);
    canvas.dispose();
  });

  const monitor = AdaptiveMonitor(
    index: 0,
    count: 1,
    current: (width: 2560, height: 1440),
    virtual: true,
    modes: [],
  );

  test(
    'hidden dock covers all four edges and lets the cursor reveal the PC',
    () {
      for (final size in [ipad, ipad.flipped, const Size(1257, 572)]) {
        for (final display in [
          desktop,
          desktop.flipped,
          const Size(1919, 1081),
        ]) {
          final view = TabletViewport(
            size,
            fullscreen: true,
          ).transform(display);
          expect(view.x, lessThanOrEqualTo(0));
          expect(view.y, lessThanOrEqualTo(0));
          expect(
            view.x + display.width * view.scale,
            greaterThanOrEqualTo(size.width - 1e-6),
          );
          expect(
            view.y + display.height * view.scale,
            greaterThanOrEqualTo(size.height - 1e-6),
          );
          expect(view.anchored, isFalse);
        }
      }
    },
  );

  test('only a fully visible centered workspace stays anchored', () {
    const fit = TabletViewport(ipad, inches: 11, fullscreen: true);
    final view = fit.transform(desktop);
    expect(view.anchored, isTrue);
    expect(view.y, closeTo(0, .01));
    expect(
      (ipad.center(Offset.zero) - Offset(view.x, view.y)) / view.scale,
      offsetMoreOrLessEquals(fit.frame(desktop).center),
    );
    final narrow = TabletViewport(
      ipad.flipped,
      inches: 11,
      portrait: false,
      fullscreen: true,
    );
    expect(narrow.transform(desktop).anchored, isFalse);
  });

  testWidgets('hide and restore are local even at the same measured size', (
    tester,
  ) async {
    final views = <TabletViewport?>[];
    final fit = AdaptiveDisplay(
      monitor: () => monitor,
      project: views.add,
      request: (_, __) async => fail('Unexpected display mode change'),
    );
    addTearDown(fit.dispose);
    fit.observe(ipad, keyboard: false);
    fit.observe(ipad, keyboard: false, fullscreen: true);
    await tester.pump(const Duration(milliseconds: 1));
    expect(views.single?.fullscreen, isTrue);
    fit.observe(const Size(1210, 380), keyboard: true, fullscreen: true);
    await tester.pump(const Duration(seconds: 1));
    expect(views.single?.size, ipad);
    fit.observe(ipad, keyboard: false);
    await tester.pump(const Duration(milliseconds: 1));
    expect(views.last, isNull);
  });

  testWidgets('hiding never sends fullscreen dimensions to a managed monitor', (
    tester,
  ) async {
    final calls = <DisplayMode>[];
    final views = <TabletViewport?>[];
    final fit = AdaptiveDisplay(
      monitor: () => monitor,
      project: views.add,
      request: (_, next) async => calls.add(next),
    );
    addTearDown(fit.dispose);
    const shown = Size(1210, 750);
    fit.observe(shown, keyboard: false);
    fit.select(FitMode.resolution, monitor);
    fit.observe(ipad, keyboard: false, fullscreen: true);
    await tester.pump(const Duration(seconds: 1));
    expect(views.last?.size, ipad);
    fit.observe(shown, keyboard: false);
    await tester.pump(const Duration(seconds: 1));
    expect(views.last?.size, shown);
    expect(views.last?.fullscreen, isFalse);
    expect(calls.single, (width: 1210, height: 750));
  });

  testWidgets('a workspace appearing or ending preserves fullscreen',
      (tester) async {
    final views = <TabletViewport?>[];
    final fit = AdaptiveDisplay(
      monitor: () => monitor,
      project: views.add,
      request: (_, __) async => fail('Unexpected display mode change'),
    );
    addTearDown(fit.dispose);
    fit.observe(ipad, keyboard: false, fullscreen: true);
    fit.select(FitMode.center, monitor);
    expect(views.last?.fullscreen, isTrue);
    expect(views.last?.inches, 11);
    fit.stop();
    expect(views.last?.fullscreen, isTrue);
    expect(views.last?.inches, isNull);
    fit.observe(const Size(1210, 750), keyboard: false);
    await tester.pump(const Duration(milliseconds: 1));
    expect(views.last, isNull);
  });
}
