import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_edge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Dismissing an overlay guards its old target only', (t) async {
    final shield = RuangLocalShield();
    addTearDown(shield.dispose);
    var visible = true;
    final taps = <Offset>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: shield,
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => taps.add(e.position),
              ),
              if (visible)
                Positioned(
                  right: 16, top: 20,
                  child: shield.watch(context, IconButton(
                    onPressed: () => visible = false,
                    icon: const Icon(Icons.close),
                  )),
                ),
              if (!visible && shield.rect != null)
                Positioned.fromRect(
                  rect: shield.rect!,
                  child: const AbsorbPointer(child: SizedBox.expand()),
                ),
            ],
          ),
        ),
      ),
    ));
    final pos = t.getCenter(find.byIcon(Icons.close));
    await t.tapAt(pos);
    await t.pump(const Duration(milliseconds: 115));
    await t.tapAt(pos);
    expect(taps, isEmpty);
    final next = pos - const Offset(65, 0);
    await t.tapAt(next);
    await t.tapAt(next);
    expect(taps, [next, next]);
    await t.pump(const Duration(milliseconds: 220));
    await t.tapAt(pos);
    expect(taps, [next, next, pos]);
  });

  testWidgets('Compact toolbar keeps PC and iPad commands distinct', (t) async {
    addTearDown(() => t.binding.setSurfaceSize(null));
    final events = <Object>[];
    for (final size in const [Size(320, 210), Size(507, 334), Size(1194, 834)]) {
      await t.binding.setSurfaceSize(size);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RuangEdge(
            quickTools: true,
            bottomReserve: 65,
            canType: true,
            canPaste: true,
            canCopyToPad: true,
            keyboard: true,
            favorites: RuangChord.parse(''),
            onAction: events.add,
            onChord: events.add,
          ),
        ),
      ));
      await t.pump();
      for (final text in ['Copy PC', 'Paste PC', 'To iPad', 'From iPad', 'Esc', 'Tab', 'Undo']) {
        await t.tap(find.text(text));
        await t.pump();
      }
      expect(events, [
        RuangChord.copy, RuangChord.paste,
        RuangAction.copyToPad, RuangAction.paste,
        RuangChord.esc, RuangChord.tab, RuangChord.undo,
      ]);
      events.clear();
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });
}
