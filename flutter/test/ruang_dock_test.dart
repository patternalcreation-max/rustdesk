import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_dock.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_keys.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_pointer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('panel takes keyboard focus from the desktop until Escape', (
    tester,
  ) async {
    final desktop = FocusNode();
    addTearDown(desktop.dispose);
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, open, __) => Stack(
            children: [
              FocusScope(
                child: Focus(
                  autofocus: true,
                  focusNode: desktop,
                  child: const SizedBox.expand(),
                ),
              ),
              if (open)
                RuangPanel(
                  onCancel: () => visible.value = false,
                  child: const Text('Panel'),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(desktop.hasPrimaryFocus, isTrue);
    visible.value = true;
    await tester.pumpAndSettle();
    expect(desktop.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsNothing);
    expect(desktop.hasPrimaryFocus, isTrue);
  });

  testWidgets('Code keeps the canvas height and rechecks input on tap', (
    tester,
  ) async {
    bool coding = false, allowed = true;
    final sent = <RuangKey>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: StatefulBuilder(
            builder: (_, update) => RuangDock(
              host: 'Studio',
              touch: false,
              coding: coding,
              canSend: () => allowed,
              onKey: sent.add,
              onCoding: () => update(() => coding = !coding),
              onClose: () {},
              onMore: () {},
              onChat: () {},
              onFit: () {},
              onKeyboard: () {},
              onPointer: () {},
              onDisplay: () {},
              onHide: () {},
            ),
          ),
        ),
      ),
    );
    final height = tester.getSize(find.byType(RuangDock)).height;
    await tester.tap(find.byIcon(Icons.code_rounded));
    await tester.pump();
    expect(tester.getSize(find.byType(RuangDock)).height, height);
    await tester.tap(find.text('Ctrl+S'));
    allowed = false;
    await tester.tap(find.text('Ctrl+S'));
    expect(sent, [RuangKey.save]);
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.code_rounded), findsNothing);
    expect(find.text('Ctrl+S'), findsNothing);
  });

  testWidgets('small windows keep hide accessible and allow swiping to more', (
    tester,
  ) async {
    var hidden = false, more = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 310,
            child: RuangDock(
              host: 'Studio',
              touch: false,
              coding: false,
              canSend: () => true,
              onKey: (_) {},
              onCoding: () {},
              onClose: () {},
              onChat: () {},
              onMore: () => more = true,
              onHide: () => hidden = true,
              onFit: () {},
              onPointer: () {},
              onKeyboard: () {},
              onDisplay: () {},
            ),
          ),
        ),
      ),
    );
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-320, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    expect(more && hidden, isTrue);
  });

  testWidgets('gesture panel exposes Glide only in mouse mode', (tester) async {
    var touch = false, glide = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (_, refresh) => RuangPanel(
            onCancel: () {},
            child: RuangPointer(
              touch: touch,
              onTouch: (value) => refresh(() => touch = value),
              glide: glide,
              onGlide: (value) => refresh(() => glide = value),
              virtualMouse: true,
              onVirtualMouse: () {},
              joystick: true,
              onJoystick: () {},
              relative: false,
              onRelative: (_) {},
              scale: 1,
              onScale: (_) {},
              close: () {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Glide'));
    await tester.pump();
    expect(glide, isFalse);
    await tester.tap(find.byIcon(Icons.touch_app_outlined));
    await tester.pump();
    expect(find.text('Glide'), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
    await tester.tap(find.byIcon(Icons.mouse_outlined));
    await tester.pump();
    expect(find.text('Glide'), findsOneWidget);
    expect(glide, isFalse);
  });
}
