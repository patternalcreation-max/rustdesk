import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/mobile/ruang/surface.dart';
import 'package:flutter_hbb/mobile/ruang/capsule.dart';
import 'package:flutter_hbb/mobile/ruang/composer.dart';

void main() {
  test('88 local defaults, safe reset and no activation without capability',
      () {
    final saved = <String, String>{
      'idle': '-1',
      'glass': 'unsafe',
      'taptic': 'N'
    };
    final prefs =
        RuangPreferences((k) => saved[k] ?? '', (k, v) => saved[k] = v);
    expect(prefs.idle, const Duration(milliseconds: 3500));
    expect(prefs.glass, 'auto');
    expect(prefs.enabled('taptic'), isFalse);
    prefs.reset();
    expect(prefs.enabled('taptic'), isTrue);
    expect(prefs.enabled('hud'), isFalse);
  });
  test('88 native snips are denied without a granular host grant', () async {
    final link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        send: (_) async => fail('unexpected send'));
    expect(
        await link.request(
            'snip_capture', {'display': 0, 'x': 1, 'y': 1, 'w': 100, 'h': 100}),
        isNull);
  });
  test(
      '88 manual rotation requires a reported virtual target and verified restoration',
      () async {
    const original = (width: 1920, height: 1080);
    const next = (width: 1816, height: 1252);
    var virtual = false;
    var current = original;
    final requests = <DisplayMode>[];
    final session = RuangVirtualStage(
        monitor: () => AdaptiveMonitor(
            index: 2,
            count: 3,
            current: current,
            virtual: virtual,
            modes: const []),
        request: (i, mode) async {
          expect(i, 2);
          requests.add(mode);
          current = mode;
        });
    expect(await session.apply(next), isFalse);
    expect(requests, isEmpty);
    virtual = true;
    expect(await session.apply(next), isTrue);
    expect(await session.rotate(), isTrue);
    expect(current, (width: 1252, height: 1816));
    expect(await session.restore(), isTrue);
    expect(current, original);
    expect(await session.apply(next), isTrue);
    current = (width: 1280, height: 960);
    expect(await session.restore(), isFalse);
    expect(current, (width: 1280, height: 960));
  });

  test('88 Stage fits rightmost monitor, swaps pixels without changing DPI',
      () {
    final plan = RuangStage.forTablet(const Size(834, 1210), retina: true);
    expect(plan.landscape, const Size(2420, 1668));
    expect(plan.portrait, const Size(1668, 2420));
    expect(plan.scale, 200);
    expect(
        plan.origin([
          const Rect.fromLTWH(-960, -200, 960, 550),
          const Rect.fromLTWH(0, 0, 1920, 1080)
        ]),
        const Offset(1920, 0));
    expect(RuangStage.forTablet(const Size(1032, 1376)).landscape,
        const Size(2064, 1548));
    expect(RuangStage.forTablet(const Size(744, 1133)).scale, 175);
  });

  test('88 no host capability cannot deliver, terminal has no multiline',
      () async {
    final link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        send: (_) async => fail('old host'));
    final field = RuangField({'token': 'w', 'field': 'f', 'state': 'editable'});
    expect(await link.compose('hello', field, valid: () => true), isNull);
    expect(
        RuangDraft.allowed('ls\npwd', modern: true, terminal: true), isFalse);
    expect(RuangDraft.allowed('a\nb', modern: false), isFalse);
    expect(RuangDraft.allowed('a\nb', modern: true), isTrue);
    expect(RuangDraft.allowed('x' * 524289, modern: true), isFalse);
  });

  test('88 Unicode compose sequences chunks before final paste', () async {
    final messages = <Map>[];
    late RuangLink link;
    link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        capabilitiesV2: () => 1,
        send: (s) async {
          final m = jsonDecode(s)['v'] as Map;
          messages.add(m);
          link.accept(jsonEncode({
            'op': m['op'],
            'id': m['id'],
            'index': m['index'],
            'ok': true,
            'pasted': true,
            'restored': true
          }));
        });
    final text = '🎨\n' * 25000;
    final field = RuangField({'token': 'w', 'field': 'f', 'state': 'editable'});
    final reply = await link.compose(text, field, valid: () => true);
    expect(reply?['pasted'], isTrue);
    expect(messages.last['op'], 'compose_deliver');
    expect(messages.last['field'], 'f');
    expect(messages.last['restore'], true);
    expect(
        utf8.decode([
          for (final m in messages.take(messages.length - 1))
            ...base64Decode(m['data'])
        ]),
        text);
    expect(messages.last.containsKey('text'), false);
    messages.clear();
    expect(
        await link.compose(text, field, valid: () => messages.isEmpty), isNull);
    expect(messages.single['op'], 'compose_chunk');
    link.dispose();
  });

  testWidgets(
      '88 capsule collapses, exposes controls and handles narrow keyboard',
      (t) async {
    var opened = 0;
    Widget scene(bool keyboard) => MaterialApp(
            home: Material(
                child: Center(
                    child: RuangLivingCapsule(
                        apps: const [
              RuangApp(token: 'a', label: 'Codex', display: 0)
            ],
                        active: 'a',
                        keyboard: keyboard,
                        onPick: (_) {},
                        onAction: (_) {},
                        onChord: (_) {},
                        onCompose: () {},
                        onControls: () {
                          opened++;
                        },
                        onCaret: (_, __, ___) {},
                        onDock: (_) {},
                        onTop: false,
                        idle: const Duration(milliseconds: 3500)))));
    await t.binding.setSurfaceSize(const Size(834, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(scene(false));
    await t.tap(find.byKey(const Key('ruang-live')));
    expect(opened, 1);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ruang-pill')), findsOneWidget);
    await t.tap(find.byKey(const Key('ruang-pill')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ruang-compose')), findsOneWidget);
    await t.binding.setSurfaceSize(const Size(320, 260));
    await t.pumpWidget(scene(true));
    await t.pumpAndSettle();
    expect(find.byType(RuangTypingAccessoryBar), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
