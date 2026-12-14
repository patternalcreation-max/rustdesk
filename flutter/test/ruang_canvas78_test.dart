import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/common.dart' show isMobile;
import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Monitor extends Fake implements FfiModel {
  @override
  Rect rect = const Rect.fromLTWH(0, 0, 2560, 1440);
}

class _Pointer extends CursorModel {
  _Pointer(super.parent);
  @override
  Offset get offset => location ?? super.offset;
  Offset? location;
}

class _Viewer extends Fake implements FFI {
  @override
  final UuidValue sessionId = const Uuid().v4obj();
  @override
  final _Monitor ffiModel = _Monitor();
  @override
  late final canvasModel = CanvasModel(WeakReference<FFI>(this));
  @override
  late final _Pointer cursorModel = _Pointer(WeakReference<FFI>(this));
}

void main() {
  const ipad = Size(1210, 834);
  testWidgets('A prompt follows late and changing keyboard insets at app zoom',
      (t) async {
    final mobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = mobile);
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = ipad * 2;
    addTearDown(t.view.reset);
    final session = _Viewer();
    final c = session.canvasModel;
    final cursor = session.cursorModel;
    c.setTabletViewport(const TabletViewport(ipad, fullscreen: true));
    c.fitRuangWindow(const Rect.fromLTWH(500, 210, 1450, 1000));
    const prompt = Rect.fromLTWH(760, 1040, 940, 66);
    c.ruangCaret = prompt;
    final original = Offset(c.x, c.y);
    final zoom = c.scale;

    cursor.syncRuangKeyboardInsets();
    await t.pump(const Duration(milliseconds: 150));
    for (final inset in [240.0, 700.0, 798.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      cursor.syncRuangKeyboardInsets();
      await t.pump();
      expect(c.y + prompt.bottom * zoom,
          lessThanOrEqualTo(ipad.height - inset / 2));
      expect(c.y + prompt.top * zoom, greaterThanOrEqualTo(0));
      expect(c.scale, zoom);
      expect(c.x, original.dx);
    }
    t.view.resetViewInsets();
    cursor.syncRuangKeyboardInsets();
    await t.pump(const Duration(milliseconds: 150));
    expect(Offset(c.x, c.y), original);
    expect(c.scale, zoom);
  });

  testWidgets('Changing the keyboard height respects a manual pan', (t) async {
    final mobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = mobile);
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = ipad * 2;
    addTearDown(t.view.reset);
    final session = _Viewer();
    final c = session.canvasModel;
    final cursor = session.cursorModel;
    c.setTabletViewport(const TabletViewport(ipad, fullscreen: true));
    c.ruangCaret = const Rect.fromLTWH(1220, 1330, 30, 21);
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    cursor.syncRuangKeyboardInsets();
    final shifted = c.y;
    c.panY(80);
    expect(c.y, greaterThan(shifted));
    final manual = c.y;
    t.view.viewInsets = const FakeViewPadding(bottom: 740);
    cursor.syncRuangKeyboardInsets();
    await t.pump(const Duration(milliseconds: 150));
    expect(c.y, manual);
    t.view.resetViewInsets();
    cursor.syncRuangKeyboardInsets();
    await t.pump(const Duration(milliseconds: 150));
    expect(c.y, manual);
  });

  testWidgets('A document keeps the clicked line visible on a second display',
      (t) async {
    final session = _Viewer();
    const monitor = Rect.fromLTWH(-2560, -110, 2560, 1440);
    session.ffiModel.rect = monitor;
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = ipad * 2;
    addTearDown(t.view.reset);
    final c = session.canvasModel;
    c.setTabletViewport(const TabletViewport(ipad, fullscreen: true));
    c.fitRuangWindow(monitor);
    const click = Offset(890, 340);
    session.cursorModel.location = monitor.topLeft + click;
    c.beginRuangFocus();
    final start = Offset(c.x, c.y);
    session.cursorModel.location = monitor.bottomRight - const Offset(40, 40);
    c.ruangCaret = monitor;
    t.view.viewInsets = const FakeViewPadding(bottom: 700);
    expect(c.revealRuangCaret(), isTrue);
    expect(Offset(c.x, c.y), start);
    const lower = Offset(900, 1250);
    session.cursorModel.location = monitor.topLeft + lower;
    c.beginRuangFocus();
    c.ruangCaret = monitor;
    expect(c.revealRuangCaret(), isTrue);
    expect(c.x, start.dx);
    expect(c.y + lower.dy * c.scale, inInclusiveRange(0, 460));
  });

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
