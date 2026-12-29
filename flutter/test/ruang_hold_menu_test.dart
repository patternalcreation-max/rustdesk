import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/ruang/hold_menu.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_edge.dart';

void main() {
  RuangHoldMenuEntry entry(String id, {bool enabled = true}) =>
      RuangHoldMenuEntry(
        id: id,
        label: id,
        icon: Icons.circle,
        enabled: enabled,
        action: RuangAction.controls,
      );

  testWidgets('hold opens at 420ms and movement beyond 16px cancels',
      (t) async {
    var selected = 0;
    await t.pumpWidget(MaterialApp(
      home: RuangHoldMenu(
        entries: [entry('one')],
        onSelect: (_) => selected++,
        onDismiss: () {},
        child: const SizedBox(width: 300, height: 300),
      ),
    ));
    final center = testerCenter(t, find.byType(SizedBox).last);
    final gesture = await t.startGesture(center);
    await t.pump(const Duration(milliseconds: 419));
    expect(find.bySemanticsLabel('one'), findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    expect(find.bySemanticsLabel('one'), findsOneWidget);
    await gesture.up();
    await t.pump();
    await t.tapAt(center);

    final cancelled = await t.startGesture(center);
    await cancelled.moveBy(const Offset(17, 0));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('one'), findsNothing);
    await cancelled.up();
    expect(selected, 0);
  });

  testWidgets('wedge tap selects and center or outside dismisses', (t) async {
    final selected = <String>[];
    var dismissed = 0;
    await t.pumpWidget(MaterialApp(
      home: Center(
        child: RuangHoldMenu(
          entries: [entry('one'), entry('two'), entry('three')],
          onSelect: (value) => selected.add(value.id),
          onDismiss: () => dismissed++,
          child: const SizedBox(width: 300, height: 300),
        ),
      ),
    ));
    final box = testerCenter(t, find.byType(SizedBox).last);
    final hold = await t.startGesture(box);
    await t.pump(const Duration(milliseconds: 420));
    expect(find.bySemanticsLabel('one'), findsOneWidget);
    await hold.up();
    await t.tapAt(box);
    expect(dismissed, 1);
    final hold2 = await t.startGesture(box);
    await t.pump(const Duration(milliseconds: 420));
    await hold2.moveTo(box + const Offset(150, 0));
    await hold2.up();
    expect(dismissed, 2);
    final hold3 = await t.startGesture(box);
    await t.pump(const Duration(milliseconds: 420));
    await hold3.up();
    await t.tap(find.bySemanticsLabel('one'));
    expect(selected, ['one']);
  });

  testWidgets('disabled entries expose explicit semantics and do not dispatch',
      (t) async {
    var selected = 0;
    await t.pumpWidget(MaterialApp(
      home: RuangHoldMenu(
        entries: [entry('disabled', enabled: false)],
        onSelect: (_) => selected++,
        onDismiss: () {},
        child: const SizedBox(width: 300, height: 300),
      ),
    ));
    final center = testerCenter(t, find.byType(SizedBox).last);
    final hold = await t.startGesture(center);
    await t.pump(const Duration(milliseconds: 420));
    expect(find.bySemanticsLabel('disabled'), findsOneWidget);
    await hold.moveTo(center + const Offset(0, -88));
    await hold.up();
    expect(selected, 0);
  });
}

Offset testerCenter(WidgetTester t, Finder finder) => t.getCenter(finder);
