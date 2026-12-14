import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_app_fit.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const area = Size(1210, 834);
  const win = {'x': -2310, 'y': 0, 'w': 2020, 'h': 1392};
  const active = {'token': 'a', ...win, 'adapted': false};
  late int caps;
  late RuangLink link;
  late RuangAppFit fit;
  final sent = <RuangReply>[];
  final shown = <Rect>[];

  void respond(RuangReply body) {
    final request = sent.last;
    link.accept(
      jsonEncode({
        'id': request['id'],
        'op': request['op'],
        'ok': true,
        ...body,
      }),
    );
  }

  setUp(() {
    caps = 203;
    sent.clear();
    shown.clear();
    link = RuangLink(
      allowed: () => true,
      capabilities: () => caps,
      send: (raw) async => sent.add(jsonDecode(raw)['v'] as RuangReply),
    );
    fit = RuangAppFit(
      link,
      ready: () => true,
      visible: (r) => r.left < 0,
      present: shown.add,
      onFailure: () => fail('unexpected failed fit'),
    )..observe(area);
  });

  testWidgets('Desktop and hosts before 79 never receive new commands', (
    t,
  ) async {
    expect(await fit.fit('a'), isNull);
    caps = 75;
    fit.setMode(RuangFitMode.automatic);
    await t.pump(const Duration(seconds: 2));
    expect(await fit.fit('a'), isNull);
    expect(sent, isEmpty);
    fit.dispose();
    link.dispose();
  });

  testWidgets(
    'Automatic resizes only an eligible foreground, keeps manual zoom and handles rotation',
    (t) async {
      fit.setMode(RuangFitMode.automatic);
      Future<void> poll(RuangReply info) async {
        await t.pump(const Duration(milliseconds: 1100));
        expect(sent.last['op'], 'foreground');
        respond(info);
        await t.pump();
      }

      await poll({...active, 'x': 50});
      await poll({...active, 'overridden': true});
      expect(sent.where((r) => r['op'] == 'adapt'), isEmpty);
      await poll(active);
      expect(sent.last, containsPair('op', 'adapt'));
      expect(sent.last['activeOnly'], true);
      expect(sent.last['width'], 1210);
      expect(sent.last['height'], 834);
      expect(fit.busy, true);
      respond(win);
      await t.pump();
      expect(shown.single, const Rect.fromLTWH(-2310, 0, 2020, 1392));
      expect(fit.busy, false);
      final sized = {...active, 'adapted': true, 'width': 1210, 'height': 834};
      await poll(sized);
      expect(sent.last['op'], 'foreground');
      expect(shown, hasLength(1));
      fit.observe(area.flipped);
      await poll(sized);
      expect(sent.last['width'], 834);
      expect(sent.last['height'], 1210);
      fit.pause(true);
      respond({...win, 'w': 959});
      await t.pump();
      expect(shown, hasLength(1));
      fit.dispose();
      link.dispose();
    },
  );

  testWidgets(
    'Manual selection serializes fitting and rejects a late reply on reconnect',
    (t) async {
      fit.setMode(RuangFitMode.adaptive);
      final first = fit.fit('a');
      expect(await fit.fit('b'), isNull);
      expect(sent.single['token'], 'a');
      expect(sent.single.containsKey('activeOnly'), false);
      link.invalidate();
      respond(win);
      expect(await first, isNull);
      expect(shown, isEmpty);
      await t.pump(const Duration(seconds: 2));
      expect(sent, hasLength(1));
      fit.dispose();
      link.dispose();
    },
  );

  testWidgets(
    'The mode picker offers a usable fallback when permission is missing',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<String>(
                  context: context,
                  builder: (_) => const RuangFitPicker(
                    mode: RuangFitMode.desktop,
                    allowed: false,
                  ),
                ),
                child: const Text('show'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('show'));
      await t.pumpAndSettle();
      final items = t.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect(items.map((x) => x.enabled), [true, false, false]);
      await t.tap(find.text('Desktop'));
      await t.pumpAndSettle();
      expect(find.byType(RuangFitPicker), findsNothing);
    },
  );
}
