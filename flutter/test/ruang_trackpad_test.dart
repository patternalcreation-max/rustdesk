import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_selection.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;

class _Input extends Fake implements InputModel {
  final clicks = <MouseButtons>[];
  final presses = <String>[];
  @override
  final relativeMouseMode = RxBool(false);
  @override
  Future<void> sendMouse(String type, MouseButtons button) async {
    expect(button, MouseButtons.left);
    presses.add(type);
  }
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
  bool touchMode = false;
  @override
  bool get isPeerAndroid => false;
  @override
  bool get isPeerMobile => false;
}

class _Cursor extends Fake implements CursorModel {
  Completer<bool>? moveGate;
  final positions = <Offset>[];
  Offset motion = Offset.zero;
  @override
  void trySetRemoteWindowCoords() {}
  @override
  void clearRemoteWindowCoords() {}
  @override
  Future<void> updatePan(Offset delta, Offset point, bool touchMode) async {
    motion += delta;
  }
  @override
  bool shouldBlock(double x, double y) => false;
  @override
  bool isInRemoteRect(Offset pos) => true;
  @override
  Future<bool> move(double x, double y) async {
    positions.add(Offset(x, y));
    if (moveGate != null) return moveGate!.future;
    return true;
  }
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
  final _Cursor cursorModel = _Cursor();
  @override
  final _Peer ffiModel = _Peer();
  @override
  final _View canvasModel = _View();
}

void main() {
  late _Session session;
  late _Input input;
  final primary = <List<MouseButtons>>[];
  var allowed = true;
  const start = Offset(200, 180);
  Future<void> show(WidgetTester tester,
      {bool fast = false, bool direct = false, bool loupe = false, ValueChanged<String>? triple, RuangSelection? assist}) async {
    session = _Session();
    session.ffiModel.touchMode = direct;
    input = session.inputModel;
    primary.clear();
    allowed = true;
    await tester.pumpWidget(
      MaterialApp(
        home: RawTouchGestureDetectorRegion(
          ffi: session,
          ruangFastTaps: fast,
          ruangLoupe: loupe,
          onThreeFinger: triple,
          ruangSelection: assist,
          trackpadAllowed: () => allowed,
          onPrimaryClick: () => primary.add(input.clicks.toList()),
          child: Container(color: Colors.grey),
        ),
      ),
    );
  }

  testWidgets('88 hold enlarges then releases a precision click without a drag', (t) async {
    await show(t,fast:true,direct:true,loupe:true);
    final finger=await t.startGesture(start);
    await t.pump(const Duration(milliseconds:380));
    expect(find.byType(RawMagnifier),findsOneWidget);
    expect(input.clicks,isEmpty);
    await finger.moveBy(const Offset(30,0));
    await finger.up();
    await t.pump();
    expect(input.clicks,[MouseButtons.left]);
    expect(session.cursorModel.positions.last,const Offset(213.5,180));
    expect(find.byType(RawMagnifier),findsNothing);
    final second=await t.startGesture(start);
    await t.pump(const Duration(milliseconds:380));
    await second.up();
    await t.pump();
    expect(input.clicks.last,MouseButtons.right);
  });
  testWidgets('88 three fingers invoke a local action with no host wheel', (t) async {
    final events=<String>[];
    await show(t,fast:true,direct:true,triple:events.add);
    final fingers=[for(int i=0;i<3;i++) await t.startGesture(start+Offset(i*60.0,0))];
    for(final f in fingers) {await f.moveBy(const Offset(-75,0));}
    for(final f in fingers) {await f.up();}
    await t.pump();
    expect(events,['undo']);
    expect(input.clicks,isEmpty);
    expect(input.wheel,isEmpty);
  });

  for (final direct in [false, true]) {
    Future<TestGesture> beginDrag(WidgetTester t, RuangSelection assist) async {
      await show(t, fast: true, direct: direct, assist: assist);
      if (!direct) {
        await t.tapAt(start);
        await t.pump(const Duration(milliseconds: 75));
      }
      final drag = await t.startGesture(start);
      await drag.moveBy(const Offset(40, 0));
      await drag.moveBy(const Offset(16, 0));
      await t.pump();
      expect(input.presses, ['down']);
      expect(assist.active, isTrue);
      return drag;
    }

    testWidgets('83 regrip twice without jumps, clicks or release (direct=$direct)', (t) async {
      final assist = RuangSelection();
      final first = await beginDrag(t, assist);
      final finger = await t.startGesture(const Offset(460, 320));
      await t.pump();
      expect(find.byKey(const ValueKey('ruang-selection-held')), findsOneWidget);
      await first.moveBy(const Offset(12, 0));
      await first.up();
      await t.pump(const Duration(milliseconds: 700));
      expect(input.presses, ['down']);
      final before = session.cursorModel.motion;
      final positions = session.cursorModel.positions.length;
      await finger.moveBy(const Offset(2, 1));
      expect(session.cursorModel.motion, before);
      for (var i = 0; i < 2; i++) {
        final next = await t.startGesture(const Offset(90, 85));
        await t.pump();
        expect(session.cursorModel.motion, before + Offset(20.0 * i, 0));
        await next.moveBy(const Offset(20, 0));
        await next.up();
        await t.pump();
        expect(input.presses, ['down']);
      }
      expect(session.cursorModel.positions.length, positions);
      expect(session.cursorModel.motion, before + const Offset(40, 0));
      await finger.up();
      expect(input.presses, ['down', 'up']);
      await t.pump(const Duration(milliseconds: 400));
      expect(input.clicks.length, direct ? 0 : 1);
      expect(input.wheel, isEmpty);
      expect(primary, isEmpty);
      expect(assist.active, isFalse);
      expect(find.byKey(const ValueKey('ruang-selection-held')), findsNothing);
    });

    testWidgets('83 supporting finger leaves first, drag still works (direct=$direct)', (t) async {
      final assist = RuangSelection();
      final first = await beginDrag(t, assist);
      final finger = await t.startGesture(const Offset(400, 300));
      await finger.up();
      await t.pump();
      expect(find.byKey(const ValueKey('ruang-selection-held')), findsNothing);
      await first.moveBy(const Offset(20, 0));
      expect(input.presses, ['down']);
      await first.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(input.presses, ['down', 'up']);
      expect(input.clicks.length, direct ? 0 : 1);
    });

    testWidgets('83 second finger takes over, palm cannot latch (direct=$direct)', (t) async {
      final assist = RuangSelection();
      final first = await beginDrag(t, assist);
      final finger = await t.startGesture(const Offset(400, 300));
      final palm = await t.startGesture(const Offset(500, 200));
      await first.up();
      final before = session.cursorModel.motion;
      await finger.moveBy(const Offset(9, 0));
      await finger.moveBy(const Offset(12, 0));
      expect(session.cursorModel.motion, before + const Offset(12, 0));
      await finger.up();
      expect(input.presses, ['down','up']);
      await palm.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(input.presses, ['down','up']);
      expect(input.wheel, isEmpty);
    });

    for (final reason in ['cancel','interrupt','permission','dispose']) {
      testWidgets('83 release exactly once on $reason (direct=$direct)', (t) async {
        final assist = RuangSelection();
        final first = await beginDrag(t, assist);
        final finger = await t.startGesture(const Offset(400, 300));
        await t.pump();
        if (reason == 'cancel') {
          await finger.cancel();
        } else if (reason == 'interrupt') {
          assist.cancel();
          assist.cancel();
        } else if (reason == 'permission') {
          allowed = false;
          await finger.moveBy(const Offset(0, 15));
        } else {
          await t.pumpWidget(const SizedBox.shrink());
        }
        expect(input.presses, ['down', 'up']);
        await first.up();
        if (reason != 'cancel') await finger.up();
        await t.pump(const Duration(milliseconds: 400));
        expect(input.presses, ['down', 'up']);
        expect(assist.active, isFalse);
      });
    }

    testWidgets('88 triple tap keeps first pixel and never probes focus (direct=$direct)', (t) async {
      await show(t, fast: true, direct: direct, assist: RuangSelection());
      for (var i = 0; i < 3; i++) {
        await t.tapAt(start + Offset(i * 3.0, 0));
        await t.pump(const Duration(milliseconds: 60));
      }
      await t.pump(const Duration(milliseconds: 400));
      expect(input.clicks, List.filled(3, MouseButtons.left));
      if (direct) expect(session.cursorModel.positions.toSet(), {start});
      expect(primary, isEmpty);
    });

    testWidgets('82 immediate release and double tap (direct=$direct)', (t) async {
      await show(t, fast: true, direct: direct, assist: RuangSelection());
      await t.tapAt(start);
      await t.pump();
      expect(input.clicks, [MouseButtons.left]);
      await t.pump(const Duration(milliseconds: 85));
      await t.tapAt(start + const Offset(4, 1));
      await t.pump();
      expect(input.clicks, [MouseButtons.left, MouseButtons.left]);
      if (direct) expect(session.cursorModel.positions.toSet(), {start});
      await t.pump(const Duration(milliseconds: 400));
      expect(input.clicks, hasLength(2));
      expect(primary, isEmpty);
      await t.tapAt(start);
      await t.pump(const Duration(milliseconds: 400));
      expect(primary.single, hasLength(3));
    });
  }

  testWidgets('82 trackpad second touch can drag or hold then drag', (t) async {
    await show(t, fast: true);
    for (final hold in [false, true]) {
      await t.tapAt(start);
      await t.pump(const Duration(milliseconds: 85));
      final drag = await t.startGesture(start);
      if (hold) await t.pump(const Duration(milliseconds: 350));
      await drag.moveBy(const Offset(36, 0));
      await t.pump();
      expect(input.presses, ['down']);
      await drag.moveBy(const Offset(10, 0));
      if (hold) {
        await drag.cancel();
      } else {
        await drag.up();
      }
      await t.pump(const Duration(milliseconds: 400));
      expect(input.presses, ['down', 'up']);
      expect(input.clicks, [MouseButtons.left]);
      expect(session.cursorModel.motion.dx, greaterThan(0));
      expect(primary, isEmpty);
      input.clicks.clear();
      input.presses.clear();
      session.cursorModel.motion = Offset.zero;
    }
  });

  testWidgets('82 direct swipe drags and long press only right clicks', (t) async {
    await show(t, fast: true, direct: true);
    final drag = await t.startGesture(start);
    await drag.moveBy(const Offset(40, 0));
    await drag.moveBy(const Offset(20, 0));
    await t.pump();
    await drag.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(input.presses, ['down', 'up']);
    expect(input.clicks, isEmpty);
    await t.longPressAt(start);
    await t.pump(const Duration(milliseconds: 400));
    expect(input.clicks, [MouseButtons.right]);
    expect(primary, isEmpty);
  });

  testWidgets('82 lift during pending cursor move never leaves a button down', (t) async {
    await show(t, fast: true, direct: true);
    final gate = session.cursorModel.moveGate = Completer<bool>();
    final drag = await t.startGesture(start);
    await t.pump(const Duration(milliseconds: 125));
    await drag.moveBy(const Offset(44, 0));
    await drag.moveBy(const Offset(16, 0));
    await drag.up();
    gate.complete(true);
    await t.pump(const Duration(milliseconds: 400));
    expect(input.presses, isEmpty);
    expect(input.clicks, isEmpty);
  });

  testWidgets('82 consecutive direct drags release each button exactly once', (t) async {
    await show(t, fast: true, direct: true);
    for (var i = 0; i < 2; i++) {
      final drag = await t.startGesture(start);
      await drag.moveBy(const Offset(40, 0));
      await drag.moveBy(const Offset(20, 0));
      await t.pump();
      await drag.up();
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(input.presses, ['down', 'up', 'down', 'up']);
    expect(input.clicks, isEmpty);
    await t.pump(const Duration(milliseconds: 400));
  });

  testWidgets('82 cancelled, blocked and multi-finger taps never send left', (t) async {
    await show(t, fast: true, direct: true, assist: RuangSelection());
    final a = await t.startGesture(start);
    await a.cancel();
    final b = await t.startGesture(start);
    allowed = false;
    await b.up();
    final denied = await t.startGesture(start);
    allowed = true;
    await denied.up();
    final c = await t.startGesture(start);
    final d = await t.startGesture(start + const Offset(68, 0));
    await c.up();
    await d.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(input.clicks, [MouseButtons.right]);
    expect(primary, isEmpty);
  });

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
    await show(t, fast: true, direct: true, assist: RuangSelection());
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
