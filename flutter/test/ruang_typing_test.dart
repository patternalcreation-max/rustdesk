import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';

void main() {
  late RuangLink link;
  late RuangTyping typing;
  late bool allowed, hardware;
  late int caps;
  late int now, inputEpoch, display;
  late List<RuangReply> sent;
  late List<String> effects;
  setUp(() {
    sent = [];
    effects = [];
    allowed = true;
    hardware = false;
    caps = 67;
    now = 0;
    inputEpoch = 0;
    display = 0;
    link = RuangLink(
      allowed: () => allowed,
      capabilities: () => caps,
      send: (m) async {
        sent.add(jsonDecode(m)['v']);
      },
    );
    typing = RuangTyping(
      link,
      ready: () => allowed,
      hardware: () async => hardware,
      context: () => (inputEpoch: inputEpoch, display: display),
      nowMicros: () => now,
      onFocus: (f, physical) => effects.add(physical ? 'physical' : f.state),
    );
  });
  tearDown(() => link.dispose());
  void answer(int i,
      {String field = 'A', String state = 'editable', String token = 'W'}) =>
      link.accept(
        jsonEncode({
          'id': sent[i]['id'],
          'op': 'focus',
          'ok': true,
          'state': state,
          'field': field,
          'token': token,
        }),
      );
  test('verified chat waits for app identity and dismiss keeps the target for Return recheck', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    final ready = Completer<void>();
    final pending = typing.identify(field, () => ready.future, () => true);
    expect(typing.identifying, isTrue);
    ready.complete();
    expect(await pending, isTrue);
    expect(typing.identifying, isFalse);
    final stale = typing.identify(field, () async {}, () => true);
    typing.dismiss();
    expect(await stale, isFalse);
    expect(typing.current, same(field));
    final checked = typing.stillFocused(field);
    answer(1, field:'other');
    expect(await checked, isFalse);
    expect(await typing.identify(field, () async {}, () => false), isFalse);
  });
  test(
    'B1 76 never receives a new request and stale messages are dropped',
    () async {
      caps = 0;
      await typing.click();
      expect(sent, isEmpty);
      caps = 1;
      final f = typing.click();
      link.invalidate();
      answer(0);
      await f;
      expect(effects, isEmpty);
    },
  );
  test(
    'B2 only the latest click wins, no keyboard after dismiss or revoked permission',
    () async {
      final a = typing.click(), b = typing.click();
      answer(1, state: 'readonly');
      answer(0);
      await Future.wait([a, b]);
      expect(effects, ['readonly']);
      final c = typing.click();
      typing.dismiss();
      answer(2);
      await c;
      expect(effects, ['readonly']);
      final d = typing.click();
      answer(3);
      allowed = false;
      await d;
      expect(effects, ['readonly']);
    },
  );
  test('foreground change from the current click does not drop keyboard focus',
      () async {
    final click = typing.click();
    typing.onForegroundChange();
    answer(0);
    await click;
    expect(effects, ['editable']);
  });
  test(
    'B2 external keyboard and protected field do not trigger typing',
    () async {
      hardware = true;
      final a = typing.click();
      answer(0);
      await a;
      expect(effects, ['physical']);
      hardware = false;
      final b = typing.click();
      answer(1, state: 'protected');
      await b;
      expect(typing.bookmark, isNull);
      expect(typing.current!.verified, false);
    },
  );
  test(
    'A missing hardware-keyboard channel does not suppress a verified field',
    () async {
      final local = RuangTyping(
        link,
        ready: () => true,
        hardware: () => Future<bool>.error(StateError('unavailable')),
        onFocus: (f, attached) => effects.add(attached ? 'hardware' : f.state),
      );
      final pending = local.click();
      answer(0);
      await pending;
      expect(effects, ['editable']);
    },
  );
  test(
    'B4 D1 target revalidation rejects changed field and ignores duplicate',
    () async {
      final a = typing.click();
      answer(0);
      await a;
      typing.invalidateLease();
      final b = typing.stillFocused(typing.bookmark);
      answer(1, field: 'B');
      answer(1);
      expect(await b, false);
      final c = typing.stillFocused(typing.current);
      answer(2);
      expect(await c, true);
    },
  );
  test('field token mismatch rejects local and pending lease checks', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    final otherToken = RuangField({
      'state': 'editable',
      'field': field.field,
      'token': 'other-window',
    });
    expect(await typing.stillFocused(field), isTrue);
    expect(sent, hasLength(1));
    typing.current = otherToken;
    final pending = typing.stillFocused(otherToken);
    expect(sent, hasLength(2));
    answer(1, token: 'W');
    expect(await pending, isFalse);
    final fresh = typing.stillFocused(otherToken);
    expect(sent, hasLength(3));
    answer(2, token: 'other-window');
    expect(await fresh, isTrue);
  });
  test('link epoch mismatch rejects a pending focus response', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    typing.invalidateLease();
    final pending = typing.stillFocused(field);
    expect(sent, hasLength(2));
    answer(1);
    link.invalidate();
    expect(await pending, isFalse);

    final fresh = typing.stillFocused(field);
    expect(sent, hasLength(3));
    answer(2);
    expect(await fresh, isTrue);
  });
  test('injected lease clock clamps a backward sample', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    now = 400001;
    final expired = typing.stillFocused(field);
    expect(sent, hasLength(2));
    now = 100000;
    answer(1);
    expect(await expired, isTrue);
    now = 700000;
    expect(await typing.stillFocused(field), isTrue);
    expect(sent, hasLength(2));
  });
  test('verified focus lease is exact at its 350 ms boundary', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;

    now = 349999;
    expect(await typing.stillFocused(field), isTrue);
    expect(sent, hasLength(1));

    now = 350000;
    final exact = typing.stillFocused(field);
    expect(sent, hasLength(2));
    answer(1);
    expect(await exact, isTrue);
    expect(sent, hasLength(2));

    now = 700001;
    final after = typing.stillFocused(field);
    expect(sent, hasLength(3));
    answer(2);
    expect(await after, isTrue);
  });
  test('lease context changes force a fresh focus response', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    expect(await typing.stillFocused(field), isTrue);
    expect(sent, hasLength(1));

    inputEpoch = 1;
    final navigation = typing.stillFocused(field);
    expect(sent, hasLength(2));
    answer(1);
    expect(await navigation, isTrue);

    display = 1;
    final monitor = typing.stillFocused(field);
    expect(sent, hasLength(3));
    answer(2);
    expect(await monitor, isTrue);
  });
  test('return-to-input can recheck a bookmarked field after navigation cancel',
      () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    typing.cancel();
    typing.bookmark = field;
    final check = typing.stillFocused(field);
    expect(sent, hasLength(2));
    answer(1);
    expect(await check, isTrue);
  });
  test('stale responses cannot renew a lease after click or dismiss', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;

    typing.invalidateLease();
    final afterClick = typing.stillFocused(field);
    expect(sent, hasLength(2));
    final newerClick = typing.click();
    expect(sent, hasLength(3));
    answer(1);
    answer(2);
    await Future.wait([afterClick, newerClick]);
    expect(effects, hasLength(2));

    typing.invalidateLease();
    final afterDismiss = typing.stillFocused(typing.current);
    expect(sent, hasLength(4));
    typing.dismiss();
    answer(3);
    expect(await afterDismiss, isFalse);
    expect(await typing.stillFocused(typing.current), isFalse);
  });
  test('invalidation-only races reject stale focus responses', () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;

    typing.invalidateLease();
    final check = typing.stillFocused(field);
    expect(sent, hasLength(2));
    typing.invalidateLease();
    answer(1);
    expect(await check, isFalse);

    final fresh = typing.stillFocused(field);
    expect(sent, hasLength(3));
    answer(2);
    expect(await fresh, isTrue);

    typing.invalidateLease();
    final nextClick = typing.click();
    expect(sent, hasLength(4));
    typing.invalidateLease();
    answer(3);
    await nextClick;
    expect(effects, hasLength(1));
  });
  test('explicit boundary invalidation drops only the verified lease',
      () async {
    final click = typing.click();
    answer(0);
    await click;
    final field = typing.current!;
    final boundaries = <(String, void Function())>[
      ('app activation', typing.onAppActivation),
      ('foreground change', typing.onForegroundChange),
      ('front-window change', typing.onFrontWindowChange),
      ('navigation suspension', typing.onNavigationSuspension),
      ('access block', typing.onAccessBlock),
      ('link epoch change', typing.onLinkEpochChange),
      ('display change', typing.onDisplayChange),
    ];
    for (final (label, invalidate) in boundaries) {
      invalidate();
      final check = typing.stillFocused(field);
      expect(sent.length, greaterThan(1), reason: label);
      answer(sent.length - 1);
      expect(await check, isTrue, reason: label);
    }
    expect(typing.current, same(field));
  });
  test(
    'Validated keyboard-only edits cannot authorize draft insertion',
    () async {
      final pending = typing.click();
      link.accept(
        jsonEncode({
          'id': sent.single['id'],
          'op': 'focus',
          'ok': true,
          'state': 'editable',
          'keyboardOnly': true,
          'x': 12,
          'y': 40,
          'w': 100,
          'h': 22,
        }),
      );
      await pending;
      expect(typing.current!.canShowKeyboard, isTrue);
      expect(typing.bookmark, isNull);
      expect(await typing.stillFocused(typing.current), isFalse);
      expect(sent.length, 1);
    },
  );
  testWidgets('B1 malformed and late answers cannot resurrect a request', (
    t,
  ) async {
    final f = typing.click();
    link.accept('garbage');
    link.accept('{"id":[]}');
    await t.pump(const Duration(milliseconds: 710));
    answer(0);
    await f;
    expect(effects, isEmpty);
  });
}
