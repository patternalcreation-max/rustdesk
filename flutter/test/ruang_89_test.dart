import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';

import 'package:flutter_hbb/mobile/ruang/surface.dart';
import 'package:flutter_hbb/mobile/ruang/performance.dart';

void main() {
  test(
      '89 glass samples only BGRA and respects hysteresis, display cadence and paused frames',
      () {
    final meter = RuangFrameMeter();
    final pixels = Uint8List.fromList(List.filled(32 * 32 * 4, 255));
    expect(meter.observe(0, 32, 32, pixels), true);
    expect(meter.tone, 'light');
    pixels.fillRange(0, pixels.length, 0);
    expect(meter.observe(60000, 32, 32, pixels), false);
    expect(meter.tone, 'light');
    pixels.fillRange(0, pixels.length, 130);
    expect(meter.observe(70000, 32, 32, pixels), false);
    pixels.fillRange(0, pixels.length, 0);
    expect(meter.observe(140000, 32, 32, pixels), true);
    expect(meter.tone, 'dark');
    expect(meter.observe(210000, 1, 2, pixels), false);
  });
  test('89 per-peer workflow overrides and reset are isolated', () {
    final local = <String, String>{}, peer = <String, String>{};
    RuangPreferences prefs(String id) => RuangPreferences.forPeer(
        id,
        (k) => local[k] ?? '',
        (k, v) => local[k] = v,
        (id, k) => peer['$id-$k'] ?? '',
        (id, k, v) => peer['$id-$k'] = v);
    final a = prefs('a'), b = prefs('b');
    a.save('chat-Chrome', 'Y');
    a.save('chat-Codex', 'N');
    a.save('motion', 'eco');
    expect(a.chat('Chrome'), isTrue);
    expect(a.chat('Codex'), isFalse);
    expect(b.chat('Chrome'), isFalse);
    expect(b.chat('Codex'), isTrue);
    expect(b.get('motion'), 'auto');
    a.reset(globalOnly: true);
    expect(a.chat('Chrome'), isTrue);
    expect(a.get('motion'), 'eco');
    a.reset();
    expect(a.chat('Codex'), isTrue);
    expect(a.chat('Chrome'), isFalse);
    expect(a.chat('Terminal'), isFalse);
  });
  test(
      '89 front notification matches one reply only and drops after invalidation',
      () async {
    var paused = false;
    final sent = <Map>[];
    final link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        allowFront: () => !paused,
        send: (msg) async => sent.add(jsonDecode(msg)['v'] as Map));
    final pending = link.request('front_wait');
    await Future<void>.delayed(Duration.zero);
    expect(sent.single['op'], 'front_wait');
    final event = jsonEncode({...sent.single, 'ok': true, 'changed': true});
    link.accept(event);
    expect((await pending)?['changed'], isTrue);
    final interrupted = link.request('front_wait');
    link.invalidate();
    link.accept(event);
    expect(await interrupted, isNull);
    paused = true;
    expect(await link.request('front_wait'), isNull);
    link.dispose();
  });

  test('89 dock samples stay within the selected band and obey low power mode',
      () {
    final meter = RuangFrameMeter();
    final pixels = Uint8List(48 * 48 * 4);
    pixels.fillRange(0, 48 * 24 * 4, 255);
    expect(meter.observe(0, 48, 48, pixels), isTrue);
    expect(meter.tone, 'dark');
    expect(meter.observe(180000, 48, 48, pixels, top: true, reduced: true),
        isFalse);
    expect(meter.observe(250000, 48, 48, pixels, top: true, reduced: true),
        isTrue);
    expect(meter.tone, 'light');
    meter.reset();
    expect(meter.tone, 'auto');
  });

  test('89 front notification cannot be requested on a legacy host', () async {
    final link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        send: (s) async => fail('legacy'));
    expect(await link.request('front_wait'), isNull);
    link.dispose();
  });

  test('89 recent snips require both grants and are revoked on display change',
      () async {
    bool granted = false;
    final sent = <Map>[];
    late RuangLink link;
    link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        allowSnip: () => true,
        allowPins: () => granted,
        send: (m) async {
          final v = jsonDecode(m)['v'] as Map;
          sent.add(v);
          link.accept(jsonEncode({'id': v['id'], 'op': v['op'], 'ok': true}));
        });
    const box = {'x': 0, 'y': 2, 'w': 12, 'h': 4, 'display': 1};
    expect(await link.request('snip_pin', box), isNull);
    expect(sent, isEmpty);
    granted = true;
    expect(await link.request('snip_pin', box), isNotNull);
    expect(sent.single['op'], 'snip_pin');
    final history = RuangPins();
    final now = DateTime(2026);
    for (int i = 0; i < 10; i++) {
      final row = {
        'slot': '00000000-0000-4000-8000-00000000000$i',
        'w': 12,
        'h': 4,
        'thumb': 'bogus'
      };
      expect(history.add(1, row, now), isFalse);
      row['thumb'] = base64Encode([
        82,
        73,
        70,
        70,
        18,
        0,
        0,
        0,
        87,
        69,
        66,
        80,
        86,
        80,
        56,
        76,
        6,
        0,
        0,
        0,
        47,
        0,
        0,
        0,
        0,
        0
      ]);
      expect(history.add(1, row, now), isTrue);
    }
    expect(history.current(1, now), hasLength(8));
    expect(history.current(1, now).first.slot, endsWith('9'));
    expect(history.current(0, now), isEmpty);
    expect(history.current(1, now.add(const Duration(minutes: 3))), isEmpty);
    link.dispose();
  });
}
