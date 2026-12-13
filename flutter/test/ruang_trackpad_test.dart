import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Input extends Fake implements InputModel {
  final clicks = <MouseButtons>[];
  final wheel = <int>[];
  bool sendDown = true, sendUp = true;
  @override
  bool get isViewOnly => false;
  @override
  bool keyboardPerm = true;
  @override
  bool get keyboardInputAllowed => true;
  @override
  bool onPointDownImage(PointerDownEvent e) => sendDown;
  @override
  void onPointMoveImage(PointerMoveEvent e) {}
  @override
  void onPointUpImage(PointerUpEvent e, {VoidCallback? onPrimaryClick}) {
    if (!sendUp) return;
    clicks.add(MouseButtons.left);
    onPrimaryClick?.call();
  }

  @override
  bool shouldIgnoreTouchTap(Offset pos) => false;
  @override
  Future<void> tapDown(MouseButtons button) async {}
  @override
  Future<void> tapUp(MouseButtons button) async {
    clicks.add(button);
  }
  @override
  Future<void> tap(MouseButtons button) async {
    clicks.add(button);
  }

  @override
  Future<void> scroll(int y) async {
    wheel.add(y);
  }
}

class _Peer extends Fake implements FfiModel {
  @override
  bool get touchMode => false;
  @override
  bool get isPeerAndroid => false;
  @override
  bool get isPeerMobile => false;
}

class _Cursor extends Fake implements CursorModel {
  @override
  bool shouldBlock(double x, double y) => false;
  @override
  bool isInRemoteRect(Offset pos) => true;
  @override
  Future<bool> move(double x, double y) async => true;
}

class _View extends Fake implements CanvasModel {
  var zoom = 1.0, dx = 0.0;
  @override
  bool get locked => false;
  @override
  void updateScale(double factor, Offset point) {
    zoom *= factor;
  }

  @override
  void panX(double delta) {
    dx += delta;
  }

  @override
  void panY(double delta) {}
}

class _Session extends Fake implements FFI {
  @override
  final _Input inputModel = _Input();
  @override
  final cursorModel = _Cursor();
  @override
  final ffiModel = _Peer();
  @override
  final _View canvasModel = _View();
}

void main() {
  late _Session session;
  late _Input input;
  final primary = <List<MouseButtons>>[];
  var allowed = true;
  const start = Offset(200, 180);
  Future<void> show(WidgetTester tester) async {
    session = _Session();
    input = session.inputModel;
    primary.clear();
    allowed = true;
    await tester.pumpWidget(
      MaterialApp(
        home: RawTouchGestureDetectorRegion(
          ffi: session,
          trackpadAllowed: () => allowed,
          onPrimaryClick: () => primary.add(input.clicks.toList()),
          child: Container(color: Colors.grey),
        ),
      ),
    );
  }

  testWidgets('overlapping tap sends one right click on last lift', (t) async {
    await show(t);
    final a = await t.startGesture(start);
    final b = await t.startGesture(start + const Offset(70, 0));
    await b.up();
    expect(input.clicks, isEmpty);
    await a.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(input.clicks, [MouseButtons.right]);
    expect(primary, isEmpty);
    expect(input.wheel, isEmpty);
  });

  testWidgets('B2 notify focus only after a completed primary tap', (t) async {
    await show(t);
    final finger = await t.startGesture(start);
    expect(primary, isEmpty);
    await finger.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(primary, [[MouseButtons.left]]);
  });

  Future<void> showMouse(WidgetTester t) async {
    input = _Input();
    primary.clear();
    await t.pumpWidget(RawPointerMouseRegion(
      inputModel: input,
      onPrimaryClick: () => primary.add(input.clicks.toList()),
      child: Container(color: Colors.grey),
    ));
  }

  testWidgets('B2 physical primary click checks focus after forwarding up',
      (t) async {
    await showMouse(t);
    final mouse = await t.startGesture(start, kind: PointerDeviceKind.mouse);
    expect(primary, isEmpty);
    await mouse.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(primary, [[MouseButtons.left]]);
  });

  testWidgets('B2 no focus request on drag, secondary or blocked clicks',
      (t) async {
    await showMouse(t);
    for (final reason in ['drag', 'right', 'down', 'up', 'cancel', 'permission']) {
      input.sendDown = reason != 'down';
      input.sendUp = reason != 'up';
      final mouse = await t.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: reason == 'right' ? kSecondaryMouseButton : kPrimaryMouseButton,
      );
      if (reason == 'drag') {
        await mouse.moveBy(const Offset(40, 0));
        await mouse.moveTo(start);
      }
      if (reason == 'permission') input.keyboardPerm = false;
      if (reason == 'cancel') {
        await mouse.cancel();
      } else {
        await mouse.up();
      }
      await t.pump(const Duration(milliseconds: 400));
      expect(primary, isEmpty, reason: reason);
    }
  });

  testWidgets('B2 physical double click forwards both releases without focus',
      (t) async {
    await showMouse(t);
    for (var i = 0; i < 2; i++) {
      final mouse = await t.startGesture(start, kind: PointerDeviceKind.mouse);
      await mouse.up();
      await t.pump(const Duration(milliseconds: 85));
    }
    expect(input.clicks, [MouseButtons.left, MouseButtons.left]);
    await t.pump(const Duration(milliseconds: 400));
    expect(primary, isEmpty);
  });

  testWidgets('one finger double tap still opens files', (t) async {
    await show(t);
    await t.tapAt(start);
    await t.pump(const Duration(milliseconds: 85));
    await t.tapAt(start);
    await t.pump(const Duration(milliseconds: 400));
    expect(input.clicks, [MouseButtons.left, MouseButtons.left]);
    expect(primary, isEmpty);
  });

  for (final count in [2, 3]) {
    for (final hz in [60, 120]) {
      testWidgets(
        '$count fingers, $hz Hz, same distance gives same wheel ticks',
        (t) async {
          await show(t);
          final fingers = [
            for (var i = 0; i < count; i++)
              await t.startGesture(start + Offset(60.0 * i, 0)),
          ];
          for (final direction in [1, -1]) {
            for (var i = 1; i <= hz ~/ 5; i++) {
              for (final finger in fingers) {
                await finger.moveBy(
                  Offset(0, direction * 600 / hz),
                  timeStamp: Duration(microseconds: (1e6 * i / hz).round()),
                );
              }
            }
          }
          for (final finger in fingers) {
            await finger.up();
          }
          await t.pump(const Duration(milliseconds: 400));
          expect(input.wheel, [1, 1, 1, -1, -1, -1]);
          expect(input.clicks, isEmpty);
          expect(session.canvasModel.zoom, 1);
        },
      );
    }
  }

  testWidgets('pinch and horizontal pan stay local', (t) async {
    await show(t);
    for (final pinch in [true, false]) {
      final a = await t.startGesture(start);
      final b = await t.startGesture(start + const Offset(0, 90));
      await a.moveBy(pinch ? const Offset(0, -45) : const Offset(30, 0));
      await b.moveBy(pinch ? const Offset(0, 45) : const Offset(30, 0));
      await b.up();
      await a.moveBy(const Offset(0, 120));
      await a.up();
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(session.canvasModel.zoom, 2);
    expect(session.canvasModel.dx, 30);
    expect(input.wheel, isEmpty);
    expect(input.clicks, isEmpty);
  });

  testWidgets('A4 adding a finger cannot turn a pinch into wheel input',
      (t) async {
    await show(t);
    final a = await t.startGesture(start);
    final b = await t.startGesture(start + const Offset(120, 0));
    await a.moveBy(const Offset(-20, 0));
    await b.moveBy(const Offset(20, 0));
    final c = await t.startGesture(start + const Offset(160, 30));
    for (final finger in [a, b, c]) {
      await finger.moveBy(const Offset(0, 100));
    }
    for (final finger in [a, b, c]) {
      await finger.up();
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(input.wheel, isEmpty);
    expect(input.clicks, isEmpty);
  });

  testWidgets('cancel, timeout, motion and lost permission cannot click', (
    t,
  ) async {
    await show(t);
    for (final reason in ['cancel', 'timeout', 'motion', 'permission']) {
      final a = await t.startGesture(start);
      final b = await t.startGesture(start + const Offset(70, 0));
      if (reason == 'motion') await a.moveBy(const Offset(0, 16));
      if (reason == 'permission') allowed = false;
      if (reason == 'cancel') {
        await b.cancel();
      } else {
        await b.up(
          timeStamp: Duration(milliseconds: reason == 'timeout' ? 500 : 80),
        );
      }
      await a.up();
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(input.wheel, isEmpty);
    expect(input.clicks, isEmpty);
  });
}
