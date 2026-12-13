import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Monitor extends Fake implements FfiModel {
  @override
  Rect rect = const Rect.fromLTWH(0, 0, 2560, 1440);
}

class _Viewer extends Fake implements FFI {
  @override
  final UuidValue sessionId = const Uuid().v4obj();
  @override
  final ffiModel = _Monitor();
  @override
  late final canvasModel = CanvasModel(WeakReference<FFI>(this));
  @override
  late final cursorModel = CursorModel(WeakReference<FFI>(this));
}

void main() {
  const ipad = Size(1210, 834);
  testWidgets('Hiding the dock fills the viewer without control permission',
      (t) async {
    final session = _Viewer();
    final c = session.canvasModel;
    final display = AdaptiveDisplay(
      monitor: () => null,
      project: c.setTabletViewport,
      request: (_, __) async => fail('Unexpected host resolution change'),
    );
    addTearDown(display.dispose);
    display.observe(const Size(1210, 756), keyboard: false);
    display.observe(ipad, keyboard: false, fullscreen: true);
    await t.pump(const Duration(milliseconds: 1));
    expect(c.size, ipad);
    expect(c.scale, closeTo(ipad.height / 1440, 1e-6));
    expect(c.y, closeTo(0, 1e-6));
    expect(c.x, closeTo((ipad.width - 2560 * c.scale) / 2, 1e-6));
  });

  testWidgets('Keyboard dismissal and rotation restore a covered viewport',
      (t) async {
    final session = _Viewer();
    final c = session.canvasModel;
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = ipad * 2;
    addTearDown(t.view.reset);
    c.setTabletViewport(const TabletViewport(ipad, fullscreen: true));
    c.applyRuangView(c.ruangCanvas!.save(c.scale, Offset(c.x, c.y)));
    c.saveMobileOffsetBeforeSoftKeyboard();
    c.isMobileCanvasChanged = false;
    t.view.viewInsets = const FakeViewPadding(bottom: 700);
    session.cursorModel.keyHelpToolsVisibilityChanged(
        const Rect.fromLTWH(0, 0, 1210, 98), true);
    c.ruangCaret = const Rect.fromLTWH(1220, 1407, 30, 21);
    c.mobileFocusCanvasCursor();
    await t.pump(const Duration(milliseconds: 150));
    expect(c.size, const Size(1210, 386));
    expect(c.y, lessThan(0));
    t.view.resetViewInsets();
    t.view.physicalSize = ipad.flipped * 2;
    c.restoreMobileOffsetAfterSoftKeyboard();
    c.setTabletViewport(TabletViewport(ipad.flipped, fullscreen: true));
    await t.pump(const Duration(milliseconds: 150));
    expect(c.getAdjustY(), 0);
    expect(c.size, ipad.flipped);
    expect(c.scale, closeTo(ipad.width / 1440, 1e-6));
    expect(c.y, closeTo(0, 1e-6));
    session.cursorModel.keyHelpToolsVisibilityChanged(null, false);
    t.view.physicalSize = ipad * 2;
    c.setTabletViewport(const TabletViewport(ipad, fullscreen: true));
    expect(c.scale, closeTo(ipad.height / 1440, 1e-6));
  });
}
