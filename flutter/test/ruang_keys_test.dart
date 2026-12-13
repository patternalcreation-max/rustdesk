import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sent = <RuangKey>[];
  var allowed = true;

  Widget row({double width = 800}) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            child: RuangKeys(canSend: () => allowed, onKey: sent.add),
          ),
        ),
      );

  setUp(() {
    sent.clear();
    allowed = true;
  });

  testWidgets('each tap sends a single independent chord', (tester) async {
    await tester.pumpWidget(row());
    expect(sent, isEmpty);
    for (final label in ['Ctrl+Shift+P', 'Ctrl+P', 'Ctrl+S']) {
      await tester.tap(find.text(label));
    }
    expect(sent.map((key) => (key.name, key.ctrl, key.shift, key.alt)), [
      ('VK_P', true, true, false),
      ('VK_P', true, false, false),
      ('VK_S', true, false, false),
    ]);
  });

  testWidgets('revoking input blocks taps before the next rebuild',
      (tester) async {
    await tester.pumpWidget(row());
    allowed = false;
    await tester.tap(find.text('Ctrl+S'));
    expect(sent, isEmpty);
    await tester.pumpWidget(row());
    expect(find.text('Ctrl+S'), findsNothing);
  });

  testWidgets('narrow panes can scroll to the last keys', (tester) async {
    await tester.pumpWidget(row(width: 280));
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(-900, 0));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.text('Alt+Tab'));
    await tester.tap(find.text('Esc'));
    expect(sent.map((key) => (key.name, key.ctrl, key.shift, key.alt)), [
      ('VK_TAB', false, false, true),
      ('VK_ESCAPE', false, false, false),
    ]);
  });
}
