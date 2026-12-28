import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_display_map.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;
import 'package:uuid/uuid.dart';

const _screens = {
  0: Rect.fromLTWH(0, 0, 2560, 1440),
  1: Rect.fromLTWH(-1440, -1121, 1440, 2560),
};

class _Cursor extends Fake implements CursorModel {
  @override
  Offset get offset => const Offset(-10000, -10000);
  @override
  bool get lastKeyboardIsVisible => false;
  @override
  Rect? get keyHelpToolsRectToAdjustCanvas => null;
  @override
  void updateDisplayOrigin(double x, double y, {updateCursorPos = true}) {}
}

class _Model extends Fake with ChangeNotifier implements FfiModel {
  @override
  final pi = PeerInfo()
    ..displays.addAll(_screens.values.map((r) => Display()
      ..x = r.left
      ..y = r.top
      ..width = r.width.toInt()
      ..height = r.height.toInt()));
  @override
  bool get isPeerWindows => true;
  @override
  bool get touchMode => true;
  @override
  final waitForFirstImage = RxBool(false);
  @override
  bool keyboard = true;
  @override
  Map<String, bool> get permissions => const {};
  @override
  bool viewOnly = false;
  @override
  Rect? get rect => pi.getDisplayRect(pi.currentDisplay);

  void select(int index) {
    pi.currentDisplay = index;
    notifyListeners();
  }
}

// The Windows test runner initializes desktop scroll controls on first frame.
// The iPad uses neither these controls nor the platform bridge behind them.
class _Canvas extends CanvasModel {
  _Canvas(super.parent);
  @override
  Future<void> updateViewStyle({refreshMousePos = true, notify = true}) async {}
  @override
  Future<void> updateScrollStyle() async {}
  @override
  Future<void> initializeEdgeScrollEdgeThickness() async {}
}

class _Session extends Fake implements FFI {
  @override
  final UuidValue sessionId = const Uuid().v4obj();
  @override
  String get id => 'test';
  @override
  bool get closed => false;
  @override
  final cursorModel = _Cursor();
  @override
  final _Model ffiModel = _Model();
  @override
  late final imageModel = ImageModel(WeakReference<FFI>(this));
  @override
  late final canvasModel = _Canvas(WeakReference<FFI>(this))
    ..mobileCanvasSize = const Size(1210, 834);
}

void main() {
  const canvas = RuangCanvas(Size(1210, 834), Size(2560, 1440));

  test('An adapted portrait window fills an iPad even above 1.5x', () {
    final session = _Session();
    final canvas = session.canvasModel..mobileCanvasSize = const Size(834, 1210);
    const r = Rect.fromLTWH(1080, 50, 400, 580);
    canvas.fitRuangWindow(r);
    expect(canvas.scale * r.width, closeTo(834, 1));
    expect(canvas.scale * r.height, closeTo(1210, 1));
    expect(canvas.x + r.left * canvas.scale, closeTo(0, 1));
    canvas.clearRuangView();
    expect(canvas.ruangCanvas!.boundScale(4), 3.0);
  });

  test('A3 pan_900_minus2000_skala1', () {
    expect(canvas.settle(1, const Offset(900, -2000)), const Offset(0, -606));
    final centered = canvas.settle(canvas.fit, const Offset(50, 100));
    expect(centered.dx, 0);
    expect(centered.dy, closeTo((834 - 1440 * canvas.fit) / 2, 1e-6));
    expect(const RuangCanvas(Size.zero, Size(1440, 2560)).valid, isFalse);
  });

  test('A3 preserves relative zoom and center across rotations', () {
    final saved = canvas.save(1.4, const Offset(-1090, -633));
    final next = RuangCanvas(canvas.area.flipped, canvas.image);
    final moved = next.restore(saved);
    final back = canvas.restore(next.save(moved.scale, moved.offset));
    expect(back.scale, closeTo(1.4, 1e-6));
    expect(back.offset, offsetMoreOrLessEquals(const Offset(-1090, -633)));
  });

  test('C1 pilih_100_minus500 and exclusive desktop edges', () {
    final map = RuangDisplayMap(_screens, const Size(800, 600));
    expect(map.bounds.size, const Size(4000, 2561));
    int? select(Offset point) => map.mapPoint(map.origin + point * map.scale);
    expect(select(const Offset(-720, 159)), 1);
    expect(select(const Offset(1280, 720)), 0);
    expect(select(Offset.zero), 0);
    expect(select(const Offset(100, -500)), isNull);
    expect(select(const Offset(-1, 1439)), isNull);
  });

  test('C2 cross only from a fresh drag at the shared edge', () {
    RuangMotion pan(double x) => RuangMotion(
          pinch: false,
          scale: 1,
          offset: Offset(x, 0),
          area: canvas.area,
          image: canvas.image,
        );
    final mid = pan(-65)..add(1, const Offset(140, 0));
    expect(mid.next(_screens, 0), isNull);
    final edge = pan(0)..add(1, const Offset(55, 0));
    expect(edge.next(_screens, 0), isNull);
    edge.add(1, const Offset(1, 0));
    expect(edge.next(_screens, 0), 1);
    edge.add(1, const Offset(-30, 0));
    expect(edge.next(_screens, 0), isNull);
  });

  late _Session session;
  late RuangNavigation nav;
  Future<void> show(WidgetTester t) async {
    session = _Session();
    CurrentDisplayState.init(session.id);
    PrivacyModeState.init(session.id);
    addTearDown(() {
      CurrentDisplayState.delete(session.id);
      PrivacyModeState.delete(session.id);
    });
    nav = RuangNavigation(session, onSuspend: () {});
    addTearDown(nav.dispose);
    await t.pumpWidget(MaterialApp(
        home: Stack(children: [
      Positioned.fill(
          child: RuangOverview(
        navigation: nav,
        loadApps: () async => [
          const RuangApp(token: 'expired', label: 'Chrome 1', display: 1),
        ],
        activateApp: (_, {int? display}) async => null,
      )),
    ])));
  }

  testWidgets('C1 pinch past fit on release only and cancel by reversing',
      (t) async {
    await show(t);
    nav.fit();
    nav.begin(true);
    nav.transform(.85, const Offset(500, 300), Offset.zero);
    expect(nav.blocked, isFalse);
    nav.transform(1 / .85, const Offset(500, 300), Offset.zero);
    nav.end(false);
    expect(nav.blocked, isFalse);
    nav.begin(true);
    nav.transform(.8, const Offset(500, 300), Offset.zero);
    nav.end(false);
    await t.pump();
    expect(find.text('Monitor 1'), findsOneWidget);
    expect(find.text('Monitor 2'), findsOneWidget);
    await t.tapAt(const Offset(620, 160));
    await t.pump();
    expect(nav.blocked, isTrue);
    expect(session.ffiModel.pi.currentDisplay, 0);
    await t.tap(find.text('Monitor 1'));
    await t.pump();
    expect(nav.blocked, isFalse);
  });

  testWidgets('Fullscreen pinch stops at Fill, Fit is an explicit choice',
      (t) async {
    await show(t);
    final c = session.canvasModel;
    for (final area in [canvas.area, canvas.area.flipped]) {
      final viewport = TabletViewport(area, fullscreen: true);
      c.setTabletViewport(viewport);
      final bounds = RuangCanvas(area, canvas.image);
      void covers() {
        expect(c.x, lessThanOrEqualTo(0));
        expect(c.y, lessThanOrEqualTo(0));
        expect(c.x + canvas.image.width * c.scale,
            greaterThanOrEqualTo(area.width - 1e-6));
        expect(c.y + canvas.image.height * c.scale,
            greaterThanOrEqualTo(area.height - 1e-6));
      }

      covers();
      nav.begin(true);
      nav.transform(.94, area.center(Offset.zero), Offset.zero);
      nav.end(false);
      expect(c.scale, closeTo(bounds.fill, 1e-6));
      for (final delta in [5000.0, -5000.0]) {
        nav.begin(false);
        nav.transform(1, Offset.zero, Offset(delta, delta));
        nav.end(true);
        covers();
      }
      nav.begin(true);
      nav.transform(.85, area.center(Offset.zero), Offset.zero);
      nav.end(false);
      await t.pump();
      expect(find.text('Fit'), findsOneWidget);
      await t.tap(find.text('Fit'));
      await t.pump();
      expect(c.scale, closeTo(bounds.fit, 1e-6));
      expect(c.y,
          closeTo((area.height - canvas.image.height * c.scale) / 2, 1e-6));
      nav.openMap();
      await t.pump();
      await t.tap(find.text('Fill'));
      await t.pump();
      covers();
    }
    session.ffiModel.pi.displays[1].height = 2520;
    session.ffiModel.select(1);
    expect(c.scale, closeTo(canvas.area.height / 1440, 1e-6));
    nav.clear();
  });

  testWidgets('C2 frame_lama_saat_B_dipilih', (t) async {
    await show(t);
    expect(nav.nextDisplay, 1);
    session.ffiModel.select(1);
    expect(nav.nextDisplay, isNull);
    final model = session.imageModel;
    await model.decodeAndUpdate(0, Uint8List(4));
    await t.pump(const Duration(seconds: 2));
    expect(find.text('Wait'), findsOneWidget);
    expect(nav.blocked, isTrue);
    final ticket = model.ruangTarget;
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(8, 8);
    picture.dispose();
    addTearDown(model.disposeImage);
    await model.update(image, ruangFrame: ticket);
    final paint = model.ruangPaint(RawImage(image: image));
    await t.pumpWidget(Offstage(child: paint));
    expect(nav.blocked, isTrue);
    await t.pumpWidget(paint);
    expect(nav.blocked, isFalse);
    expect(nav.nextDisplay, 0);
  });

  testWidgets('83 shortcut requires control and a live second monitor',
      (t) async {
    await show(t);
    final model = session.ffiModel;
    expect(nav.nextDisplay, 1);
    model.keyboard = false;
    expect(nav.nextDisplay, isNull);
    model.keyboard = true;
    model.viewOnly = true;
    expect(nav.nextDisplay, isNull);
    model.viewOnly = false;
    nav.openMap();
    expect(nav.nextDisplay, isNull);
    nav.close();
    expect(nav.nextDisplay, 1);
    model.pi.displays.removeLast();
    expect(nav.nextDisplay, isNull);
  });

  testWidgets('83 M3 shortcut leads to M2, then M1', (t) async {
    await show(t);
    session.ffiModel.pi.displays.add(Display()
      ..x = 2560
      ..width = 1280
      ..height = 720);
    session.ffiModel.select(2);
    session.imageModel.ruangTarget!.present();
    expect(nav.nextDisplay, 1);
    session.ffiModel.select(1);
    session.imageModel.ruangTarget!.present();
    expect(nav.nextDisplay, 0);
  });

  testWidgets('C3 token_kedaluwarsa and second pinch', (t) async {
    await show(t);
    nav.openMap();
    await t.pump();
    final a = await t.startGesture(const Offset(220, 280));
    final b = await t.startGesture(const Offset(480, 280));
    await a.moveBy(const Offset(52, 0));
    await b.moveBy(const Offset(-52, 0));
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(find.text('Chrome 1'), findsOneWidget);
    await t.tap(find.text('Chrome 1'));
    await t.pumpAndSettle();
    expect(session.ffiModel.pi.currentDisplay, 0);
    expect(find.text('Reload'), findsOneWidget);
    expect(nav.blocked, isTrue);
  });

  testWidgets('C2 privacy mode hides blocked display and app choices',
      (t) async {
    await show(t);
    PrivacyModeState.find(session.id).value = 'restricted';
    expect(nav.nextDisplay, isNull);
    nav.openMap();
    await t.pump();
    expect(find.text('Monitor 1'), findsOneWidget);
    expect(find.text('Monitor 2'), findsNothing);
    nav.switchTo(1);
    expect(nav.pending, isFalse);
    nav.openApps();
    await t.pumpAndSettle();
    expect(find.text('Chrome 1'), findsNothing);
  });

  testWidgets('E1 same display reconnect still requires a fresh paint',
      (t) async {
    await show(t);
    session.ffiModel.waitForFirstImage.value = true;
    nav.clear();
    session.ffiModel.waitForFirstImage.value = false;
    expect(nav.pending, isTrue);
    await t.pump();
    expect(find.text('Opening monitor 1…'), findsOneWidget);
    nav.clear();
  });

  testWidgets('C4 intip_B_dari_A without shared image', (t) async {
    await show(t);
    nav.openMap();
    await t.pump();
    final pointer = await t.startGesture(t.getCenter(find.text('Monitor 2')));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Not viewed yet'), findsNWidgets(2));
    expect(session.ffiModel.pi.currentDisplay, 0);
    await pointer.up();
    await t.pump();
    expect(find.text('Not viewed yet'), findsOneWidget);
    expect(session.ffiModel.pi.currentDisplay, 0);
  });

  testWidgets('F3 precision slows small movement without attraction',
      (t) async {
    await show(t);
    final usual = nav.cursorGain(45);
    nav.precisionAssist = true;
    expect(nav.cursorGain(45), lessThan(usual));
    expect(nav.cursorGain(400), 1);
    nav.precisionAssist = false;
    expect(nav.cursorGain(2500), closeTo(2.2, .001));
    expect(nav.cursorGain(0), closeTo(.2, .001));
    expect(nav.blocked, isFalse);
  });
}
