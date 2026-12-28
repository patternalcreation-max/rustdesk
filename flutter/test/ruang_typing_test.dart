import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';

void main() {
  late RuangLink link;
  late RuangTyping typing;
  late bool allowed, hardware;
  late int caps;
  late List<RuangReply> sent;
  late List<String> effects;
  setUp(() {
    sent = [];
    effects = [];
    allowed = true;
    hardware = false;
    caps = 67;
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
      onFocus: (f, physical) => effects.add(physical ? 'physical' : f.state),
    );
  });
  tearDown(() => link.dispose());
  void answer(int i, {String field = 'A', String state = 'editable'}) =>
      link.accept(
        jsonEncode({
          'id': sent[i]['id'],
          'op': 'focus',
          'ok': true,
          'state': state,
          'field': field,
          'token': 'W',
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
      final b = typing.stillFocused(typing.bookmark);
      answer(1, field: 'B');
      answer(1);
      expect(await b, false);
      final c = typing.stillFocused(typing.current);
      answer(2);
      expect(await c, true);
    },
  );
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
