import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';

void main() {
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
