import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_selection.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;
import 'package:uuid/uuid.dart';

class _Sink extends Fake implements RustdeskImpl {
  final deltas = <int>[];
  @override
  Future<void> sessionSendMouse(
      {required UuidValue sessionId, required String msg, dynamic hint}) async {
    final event = jsonDecode(msg);
    expect(event['type'], 'trackpad');
    deltas.add(int.parse(event['y']));
  }
}

class _Cursor extends Fake implements CursorModel {
  final moves = <Offset>[];
  @override
  Future<bool> move(double x, double y) async {
    moves.add(Offset(x, y));
    return true;
  }
  @override
  bool shouldBlock(double x, double y) => false;
  @override
  bool isInRemoteRect(Offset position) => true;
}

class _Model extends Fake with ChangeNotifier implements FfiModel {
  @override
  final pi = PeerInfo();
  @override
  bool get isPeerAndroid => false;
  @override
  bool get isPeerWindows => true;
  @override
  bool get isPeerMobile => false;
  @override
  bool get touchMode => true;
  @override
  bool get keyboard => true;
  @override
  bool get viewOnly => false;
  @override
  final waitForFirstImage = RxBool(false);
}

class _Session extends Fake implements FFI {
  @override
  final UuidValue sessionId = const Uuid().v4obj();
  @override
  late final imageModel = ImageModel(WeakReference<FFI>(this));
  @override
  late final canvasModel = CanvasModel(WeakReference<FFI>(this));
  @override
  late final inputModel = InputModel(WeakReference<FFI>(this));
  @override
  ConnType get connType => ConnType.defaultConn;
  @override
  final _Cursor cursorModel = _Cursor();
  @override
  final ffiModel = _Model();
  @override
  String get id => 'scroll';
  @override
  bool get closed => false;
}

void main() {
  late _Sink sink;
  setUp(() {
    sink = _Sink();
    platformFFI.setBindingForTesting(sink);
  });

  for (final points in [2, 3]) {
    testWidgets('Ruang 82: $points fingers send small signed deltas per frame',
        (t) async {
      final session = _Session();
      final deltas = sink.deltas;
      var allowed = true;
      await t.pumpWidget(MaterialApp(
        home: RawTouchGestureDetectorRegion(
          ffi: session,
          ruangFastTaps: true,
          ruangSelection: RuangSelection(),
          trackpadAllowed: () => allowed,
          ruangSmoothScroll: true,
          child: Container(color: Colors.white),
        ),
      ));
      final fingers = [
        for (var i = 0; i < points; i++)
          await t.startGesture(Offset(100.0 + 60 * i, 100)),
      ];
      Future<void> move(double dy) async {
        for (final finger in fingers) {
          await finger.moveBy(Offset(0, dy));
        }
      }

      await move(12);
      await move(2);
      await t.pump();
      expect(deltas, [42]);
      for (var i = 0; i < 8; i++) {
        await move(.25);
        await t.pump();
      }
      await move(24);
      await t.pump();
      expect(deltas.reduce((a, b) => a + b), 120);
      await move(-5);
      await t.pump();
      expect(deltas.last, -15);
      final before = deltas.length;
      await move(-10);
      if (points == 2) {
        allowed = false;
      } else {
        await fingers.removeLast().cancel();
      }
      await t.pump();
      for (final finger in fingers) {
        await finger.cancel();
      }
      await t.pump(const Duration(milliseconds: 400));
      expect(deltas.length, before);
    });
  }

  testWidgets('82 short parallel swipe targets its pane once without a secondary click', (t) async {
    final session = _Session();
    await t.pumpWidget(MaterialApp(
      home: RawTouchGestureDetectorRegion(
        ffi: session,
        ruangFastTaps: true,
        ruangSelection: RuangSelection(),
        trackpadAllowed: () => true,
        ruangSmoothScroll: true,
        child: Container(color: Colors.white),
      ),
    ));
    final a = await t.startGesture(const Offset(200, 200));
    final b = await t.startGesture(const Offset(260, 200));
    for (final dy in [6.0, 2.0]) {
      await a.moveBy(Offset(0, dy));
      await b.moveBy(Offset(0, dy));
      await t.pump();
    }
    await a.up();
    await b.up();
    await t.pump();
    expect(sink.deltas, [18, 6]);
    expect(session.cursorModel.moves, [const Offset(230, 200)]);
  });

  testWidgets('82 app interruption drops a queued wheel frame', (t) async {
    final session = _Session();
    CurrentDisplayState.init(session.id);
    PrivacyModeState.init(session.id);
    addTearDown(() {
      CurrentDisplayState.delete(session.id);
      PrivacyModeState.delete(session.id);
    });
    final nav = RuangNavigation(session, onSuspend: () {});
    addTearDown(nav.dispose);
    await t.pumpWidget(MaterialApp(
      home: RawTouchGestureDetectorRegion(
        ffi: session,
        ruangNavigation: nav,
        ruangFastTaps: true,
        trackpadAllowed: () => true,
        ruangSmoothScroll: true,
        child: Container(color: Colors.white),
      ),
    ));
    final a = await t.startGesture(const Offset(200, 200));
    final b = await t.startGesture(const Offset(260, 200));
    await a.moveBy(const Offset(0, 12));
    await b.moveBy(const Offset(0, 12));
    nav.interruptInput();
    await t.pump();
    await a.up();
    await b.up();
    await t.pump();
    expect(sink.deltas, isEmpty);
  });

  testWidgets('Ruang 82: optional continuous momentum stops on new touch',
      (t) async {
    final session = _Session();
    CurrentDisplayState.init(session.id);
    PrivacyModeState.init(session.id);
    addTearDown(() {
      CurrentDisplayState.delete(session.id);
      PrivacyModeState.delete(session.id);
    });
    final nav = RuangNavigation(session, onSuspend: () {});
    addTearDown(nav.dispose);
    final deltas = sink.deltas;
    nav.smoothWheelEnd(1200);
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    expect(deltas, isEmpty);
    nav.scrollMomentum = true;
    nav.smoothWheelEnd(-1200);
    await t.pump();
    for (var n = 0; n < 3; n++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(deltas.length, greaterThanOrEqualTo(3));
    expect(deltas, everyElement(inExclusiveRange(-120, 0)));
    expect(deltas.last.abs(), lessThan(deltas.first.abs()));
    final before = deltas.length;
    await t.tapAt(const Offset(10, 10));
    await t.pump(const Duration(milliseconds: 16));
    expect(deltas.length, before);
    nav.smoothWheelEnd(1700);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(deltas.length, before, reason: 'Do not catch up after a stall');
    nav.smoothWheelEnd(1200);
    await t.pump();
    await t.pump(const Duration(milliseconds: 51));
    expect(deltas.length, greaterThan(before),reason:'A short hitch must not cancel motion');
    for (final hz in [60, 120]) {
      nav.wheelLimit = 5;
      deltas.clear();
      nav.smoothWheelEnd(3600);
      await t.pump();
      for (var i = 0; i < hz ~/ 4; i++) {
        await t.pump(Duration(microseconds: (1000000 / hz).round()));
      }
      expect(deltas.reduce((a, b) => a + b), 600);
      deltas.clear();
      nav.wheelLimit=15;
      nav.smoothWheelEnd(15000);
      await t.pump();
      for (var i = 0; i < hz ~/ 4; i++) {
        await t.pump(Duration(microseconds: (1000000 / hz).round()));
      }
      expect(deltas.reduce((a,b)=>a+b),1800);
    }
  });
}
