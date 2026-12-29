import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_edge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('PC snip and on-device crop are separate deliberate actions',
      (tester) async {
    final events = <Object>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RuangEdge(
          quickTools: true,
          canType: true,
          keyboard: true,
          canCapture: true,
          canCropOnPad: true,
          favorites: const [],
          onAction: events.add,
          onChord: events.add,
        ),
      ),
    ));
    await tester.tap(find.text('Screenshot PC'));
    await tester.pump();
    expect(events, [RuangAction.capture]);
    expect(find.text('Crop on iPad'), findsNothing);
    for (final label in ['Screenshot PC (PrtSc)', 'Crop on iPad']) {
      await tester.tap(find.byTooltip('More tools'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(events, [
      RuangAction.capture,
      RuangAction.capture,
      RuangAction.cropOnPad,
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('PC shortcut stays available without a local crop frame',
      (tester) async {
    final events = <Object>[];
    for (final allowed in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RuangEdge(
            key: ValueKey(allowed),
            quickTools: true,
            canType: true,
            keyboard: false,
            canCapture: allowed,
            favorites: const [],
            onAction: events.add,
            onChord: events.add,
          ),
        ),
      ));
      await tester.tap(find.byTooltip('Screenshot PC (PrtSc)'));
      await tester.pump();
      expect(events, [if (allowed) RuangAction.capture]);
      await tester.tap(find.byTooltip('More tools'));
      await tester.pumpAndSettle();
      expect(find.text('Crop on iPad'), findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
