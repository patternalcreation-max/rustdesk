import 'package:flutter/material.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_mouse_controls.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {}
}

class _Input extends Fake implements InputModel {
  final down = <MouseButtons>[];
  final up = <MouseButtons>[];
  int scrolls = 0;

  @override
  Future<void> tapDown(MouseButtons button) async => down.add(button);
  @override
  Future<void> tapUp(MouseButtons button) async => up.add(button);
  @override
  Future<void> moveMouse(double x, double y) async {}
  @override
  Future<void> scroll(int y) async => scrolls++;
}

class _Model extends Fake implements FfiModel {
  @override
  bool get isPeerAndroid => false;
  @override
  bool get touchMode => false;
  @override
  late final virtualMouseMode = VirtualMouseMode(this)
    ..setShowVirtualMouse(true)
    ..setShowVirtualJoystick(true);
}

class _Ffi extends Fake implements FFI {
  @override
  final ffiModel = _Model();
  @override
  final _Input inputModel = _Input();
  @override
  late final cursorModel = CursorModel(WeakReference(this));
}

void main() {
  late ValueNotifier<bool> visible;
  late _Ffi ffi;
  setUp(() {
    visible = ValueNotifier(true);
    ffi = _Ffi();
    platformFFI.setBindingForTesting(_Binding());
  });

  Future<void> show(WidgetTester tester, {Widget? child}) async {
    await tester.pumpWidget(MaterialApp(
      home: Stack(children: [
        RuangMouseControls(
          barVisible: visible,
          child: child ?? FloatingMouseWidgets(ffi: ffi),
        ),
      ]),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('hiding releases holds and reopens without stale hit targets',
      (tester) async {
    await show(tester);
    final buttons = find.byType(FloatingLeftRightButton);
    final wheel = find.byType(FloatingWheel);
    final right = tester.getCenter(buttons.last);
    expect(ffi.cursorModel.shouldBlock(right.dx, right.dy), isTrue);
    final hold = await tester.startGesture(right);
    final middle = await tester.startGesture(tester.getCenter(wheel));
    await tester.pump(const Duration(milliseconds: 210));
    final input = ffi.inputModel;
    expect(
        input.down, unorderedEquals([MouseButtons.right, MouseButtons.wheel]));
    visible.value = false;
    await tester.pump();
    expect(buttons, findsNothing);
    expect(wheel, findsNothing);
    expect(find.byType(VirtualJoystick), findsNothing);
    expect(ffi.cursorModel.blockedRects, isEmpty);
    expect(ffi.cursorModel.shouldBlock(right.dx, right.dy), isFalse);
    expect(input.up, unorderedEquals(input.down));
    visible.value = true;
    await tester.pumpAndSettle();
    await hold.up();
    await middle.cancel();
    expect(input.up, unorderedEquals(input.down));
    expect(buttons, findsNWidgets(2));
    expect(find.byType(VirtualJoystick), findsOneWidget);
    expect(ffi.cursorModel.shouldBlock(right.dx, right.dy), isTrue);
    final scroll = await tester
        .startGesture(tester.getCenter(find.byIcon(Icons.keyboard_arrow_up)));
    visible.value = false;
    await tester.pump();
    final count = input.scrolls;
    expect(count, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 350));
    await scroll.up();
    expect(input.scrolls, count);
  });

  testWidgets('a quick tap still releases once after hiding', (tester) async {
    await show(tester);
    await tester.tap(find.byType(FloatingLeftRightButton).first);
    visible.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(ffi.inputModel.down, [MouseButtons.left]);
    expect(ffi.inputModel.up, [MouseButtons.left]);
  });

  testWidgets('hiding the touch mouse releases its pressed buttons',
      (tester) async {
    final key = GlobalKey();
    await show(tester,
        child: MouseBody(
          mouseWidgetKey: key,
          scrollWheelUpKey: GlobalKey(),
          scrollWheelDownKey: GlobalKey(),
          inputModel: ffi.inputModel,
          scale: 1,
        ));
    final origin = tester.getTopLeft(find.byKey(key));
    final fingers = [
      for (final x in [14.0, 40.0, 66.0])
        await tester.startGesture(origin + Offset(x, 28)),
    ];
    expect(ffi.inputModel.down,
        [MouseButtons.left, MouseButtons.wheel, MouseButtons.right]);
    visible.value = false;
    await tester.pump();
    expect(ffi.inputModel.up, unorderedEquals(ffi.inputModel.down));
    for (final finger in fingers) {
      await finger.up();
    }
    expect(ffi.inputModel.up, unorderedEquals(ffi.inputModel.down));
  });
}
