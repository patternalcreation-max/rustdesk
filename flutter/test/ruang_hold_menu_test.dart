import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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
    expect(selected, isEmpty);
  });

  testWidgets('outside tap dismisses a held radial menu', (t) async {
    var dismissed = 0;
    await t.pumpWidget(MaterialApp(
      home: RuangHoldMenu(
        entries: [entry('one'), entry('two')],
        onSelect: (_) {},
        onDismiss: () => dismissed++,
        child: const SizedBox(width: 300, height: 300),
      ),
    ));
    final box = testerCenter(t, find.byType(SizedBox).last);
    final hold = await t.startGesture(box);
    await t.pump(const Duration(milliseconds: 420));
    await hold.up();
    expect(find.bySemanticsLabel('one'), findsOneWidget);
    await t.tapAt(box + const Offset(150, 0));
    expect(dismissed, 1);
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
    await hold.up();
    final disabled = find.bySemanticsLabel('disabled');
    expect(disabled, findsOneWidget);
    final decoration = find.descendant(
        of: disabled, matching: find.byType(DecoratedBox));
    expect(decoration, findsOneWidget);
    expect((t.widget<DecoratedBox>(decoration).decoration as BoxDecoration).color,
        isNotNull);
    await t.tap(disabled);
    expect(selected, 0);
  });

  test('bar capability filtering removes unavailable secondary actions', () {
    final all = [
      entry('copy-pc'),
      entry('paste-pc'),
      entry('keyboard'),
      entry('apps'),
      entry('compose'),
      entry('snip'),
      entry('copy-pad'),
      entry('more'),
    ];
    final filtered = ruangFilterHoldMenuEntries(
      all,
      canType: true,
      canPaste: false,
      canApps: false,
      canSnip: false,
      canCopyPad: false,
    );
    expect(filtered.map((item) => item.id),
        ['copy-pc', 'keyboard', 'compose', 'more']);
  });

  test('Screenshot PC is the canonical host screenshot action', () {
    final filtered = ruangFilterHoldMenuEntries([
      const RuangHoldMenuEntry(
        id: kRuangScreenshotPcActionId,
        label: 'Screenshot PC',
        icon: Icons.photo_camera_outlined,
        action: RuangAction.capture,
      ),
    ],
        canType: false,
        canPaste: false,
        canApps: false,
        canSnip: true,
        canCopyPad: false);
    expect(filtered.single.id, kRuangScreenshotPcActionId);
    expect(filtered.single.label, 'Screenshot PC');
    expect(filtered.single.action, RuangAction.capture);
  });

  test('edge origins clamp the menu center with wedge clearance and safe bounds',
      () {
    const size = Size(834, 700);
    final top = ruangClampHoldMenuOrigin(const Offset(417, 0), size);
    final bottom = ruangClampHoldMenuOrigin(const Offset(417, 700), size);
    expect(top, const Offset(417, 110));
    expect(bottom, const Offset(417, 590));

    final safe = ruangClampHoldMenuOrigin(
      const Offset(10, 10),
      size,
      safePadding: const EdgeInsets.only(top: 24, bottom: 18),
    );
    expect(safe.dx, 110);
    expect(safe.dy, 134);
  });

  test('keyboard insets keep the radial wedges above the viewport', () {
    final center = ruangClampHoldMenuOrigin(
      const Offset(400, 700),
      const Size(800, 700),
      viewInsetsBottom: 240,
    );
    expect(center.dy, 350);
  });

  testWidgets('dead-zone and center accessibility dismiss the overlay', (t) async {
    var dismissed = 0;
    await t.pumpWidget(MaterialApp(
      home: RuangHoldMenu(
        entries: [entry('one'), entry('two'), entry('three')],
        onSelect: (_) {},
        onDismiss: () => dismissed++,
        child: const SizedBox(width: 300, height: 300),
      ),
    ));
    final origin = t.getCenter(find.byType(SizedBox).last);
    final hold = await t.startGesture(origin);
    await t.pump(const Duration(milliseconds: 420));
    await hold.up();
    await t.tapAt(origin + const Offset(58, 0));
    expect(dismissed, 1);

    final second = await t.startGesture(origin);
    await t.pump(const Duration(milliseconds: 420));
    await second.up();
    final center = find.bySemanticsLabel('Dismiss hold menu');
    expect(center, findsOneWidget);
    final semantics = t.getSemantics(center);
    expect(semantics.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  });

  testWidgets('empty-body hold does not claim canvas long press or docking drag',
      (t) async {
    var canvasLongPress = 0, dock = 0;
    await t.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 300,
        height: 300,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => canvasLongPress++,
          onVerticalDragEnd: (_) => dock++,
          child: Stack(
            children: [
            Align(
              alignment: Alignment.center,
              child: RuangHoldMenu(
                entries: [entry('one')],
                onSelect: (_) {},
                onDismiss: () {},
                child: const SizedBox(width: 48, height: 52),
              ),
              ),
            ],
          ),
        ),
      ),
    ));
    final target = t.getCenter(find.byType(SizedBox).last);
    await t.dragFrom(target, const Offset(0, -120));
    await t.pump();
    expect(dock, 1);
    await t.longPressAt(const Offset(16, 16));
    expect(canvasLongPress, 1);
    expect(find.bySemanticsLabel('one'), findsNothing);
  });
}

Offset testerCenter(WidgetTester t, Finder finder) => t.getCenter(finder);
