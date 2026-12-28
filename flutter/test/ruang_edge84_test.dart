import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_edge.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_keyboard_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final events = <Object>[];
  setUp(events.clear);

  Widget edge({bool capture = true, double reserve = 0}) => RuangEdge(
    quickTools: true,
    bottomReserve: reserve,
    canType: true,
    canCapture: capture,
    keyboard: false,
    favorites: RuangChord.parse(''),
    onChord: events.add,
    onAction: events.add,
    onPosition: events.add,
  );

  Widget screen({bool capture = true, double reserve = 0, Widget? editor}) =>
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => events.add('remote tap'),
                onPanStart: (_) => events.add('remote drag'),
              ),
              if (editor != null) editor,
              edge(capture: capture, reserve: reserve),
            ],
          ),
        ),
      );

  testWidgets('84 shortcuts retain keyboard focus and send exactly one action', (t) async {
    final editor = GlobalKey<EditableTextState>();
    final focus = FocusNode();
    final controller = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await t.pumpWidget(screen(
      editor: RuangKeyboardInput(
        editor: editor,
        focus: focus,
        controller: controller,
        onChanged: (_) {},
      ),
    ));
    editor.currentState!.requestKeyboard();
    await t.pump();
    for (final label in ['Esc', 'Tab', 'Copy', 'Paste PC', 'Undo']) {
      await t.tap(find.text(label));
      await t.pump();
      expect(focus.hasPrimaryFocus, isTrue);
      expect(t.testTextInput.isVisible, isTrue);
    }
    await t.tap(find.byIcon(Icons.photo_camera_outlined));
    await t.pump();
    expect(events, [
      RuangChord.esc, RuangChord.tab, RuangChord.copy,
      RuangChord.paste, RuangChord.undo, RuangAction.capture,
    ]);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('84 layout adapts without covering the reserved app bar', (t) async {
    addTearDown(() => t.binding.setSurfaceSize(null));
    for (final height in [834.0, 338.0, 226.0]) {
      await t.binding.setSurfaceSize(Size(380, height));
      await t.pumpWidget(screen(reserve: 65, capture: false));
      await t.pump();
      final esc = t.getCenter(find.text('Esc'));
      final tab = t.getCenter(find.text('Tab'));
      expect(esc.dx == tab.dx, height == 834);
      for (final item in t.widgetList<Tooltip>(find.byType(Tooltip))) {
        final rect = t.getRect(find.byWidget(item));
        expect(t.getSize(find.byWidget(item)).shortestSide, greaterThanOrEqualTo(44));
        expect(rect.bottom, lessThanOrEqualTo(height - 65));
      }
      await t.tap(find.byIcon(Icons.photo_camera_outlined));
      await t.tap(find.text('Tab'));
      await t.pump();
      expect(events, [RuangChord.tab]);
      events.clear();
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('84 grip changes sides and collapses without sending PC input', (t) async {
    await t.pumpWidget(screen());
    final grip = find.byIcon(Icons.drag_handle_rounded);
    await t.drag(grip, const Offset(-560, 0));
    await t.pump();
    expect(t.getCenter(grip).dx, lessThan(80));
    expect(events.single, startsWith('L,'));
    await t.tap(grip);
    await t.pump();
    expect(find.text('Esc'), findsNothing);
    await t.tap(find.byIcon(Icons.chevron_right));
    await t.pump();
    expect(find.text('Esc'), findsOneWidget);
    expect(events, hasLength(1));
    await t.tapAt(const Offset(370, 270));
    expect(events.last, 'remote tap');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('84 More keeps reverse Tab, select all and saved favorites available', (t) async {
    await t.pumpWidget(screen());
    final more = find.byIcon(Icons.more_horiz_rounded);
    for (final key in [RuangChord.backTab, RuangChord.selectAll]) {
      await t.tap(more);
      await t.pump();
      await t.tap(find.text(key.title));
      await t.pump();
      expect(events.removeLast(), key);
    }
    await t.tap(more);
    await t.pump();
    await t.tap(find.byIcon(Icons.chevron_left_rounded));
    await t.pump();
    await t.tap(find.text('Alt Tab'));
    await t.pump();
    expect(events, [RuangChord.switchApp]);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
