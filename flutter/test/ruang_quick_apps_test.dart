import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_quick_apps.dart';
import 'dart:convert';

void main() {
  const a = RuangApp(token: 'a', label: 'Codex 1', display: 0);
  const b = RuangApp(token: 'b', label: 'Chrome 1', display: 0);
  const c = RuangApp(token: 'c', label: 'Chrome 2', display: 0);
  test('Pin JSON round-trips and keeps a stable identity key', () {
    const pin = RuangAppPin(windowId: 'window-a', token: 'a');
    final decoded = RuangAppPin.fromJson(
      jsonDecode(jsonEncode(pin.toJson())) as Map<String, dynamic>,
    );
    expect(decoded, pin);
    expect(decoded.identityKey, 'window-a');
    const fallback = RuangAppPin(token: 'token-only');
    expect(RuangAppPin.fromJson(fallback.toJson()), fallback);
    expect(fallback.identityKey, 'token-only');
  });

  test('Pinned slots cap at four and preserve order through foreground updates',
      () {
    final pins = [
      const RuangAppPin(windowId: 'wa', token: 'a'),
      const RuangAppPin(windowId: 'wb', token: 'b'),
      const RuangAppPin(windowId: 'wc', token: 'c'),
      const RuangAppPin(windowId: 'wd', token: 'd'),
      const RuangAppPin(windowId: 'we', token: 'e'),
    ];
    final bar = RuangQuickApps(pins: pins);
    bar.populate([a, b, c], 'b');
    expect(bar.slots, hasLength(4));
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', 'c', isNull]);
    bar.foreground('c');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', 'c', isNull]);
    expect(bar.active, 'c');
    bar.dispose();
  });

  test('Missing pinned windows remain placeholders and reappear in their slot',
      () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'wa', token: 'a'),
      RuangAppPin(windowId: 'wb', token: 'b'),
    ]);
    bar.populate([a, b], 'a');
    bar.populate([b, c], 'b');
    expect(
        bar.slots.map((slot) => slot.app?.token), [isNull, 'b', 'c', isNull]);
    final replacement = const RuangApp(
      token: 'a-new',
      windowId: 'wa',
      label: 'Codex 1',
      display: 0,
    );
    bar.populate([replacement, b, c], 'a-new');
    expect(bar.slots.first.app, same(replacement));
    expect(
        bar.slots.map((slot) => slot.app?.token), ['a-new', 'b', 'c', isNull]);
    bar.dispose();
  });

  test('Unpinned windows fill genuinely empty slots when pins are present', () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'wa', token: 'a'),
    ]);
    bar.populate([a, b, c], 'a');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', 'c', isNull]);
    bar.populate([a, c, b], 'c');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'c', 'b', isNull]);
    bar.dispose();
  });

  test('With no pins the host order fills slots and foreground only highlights',
      () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'b');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', 'c', isNull]);
    bar.foreground('c');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', 'c', isNull]);
    expect(bar.apps, [a, b, c]);
    bar.dispose();
  });

  test('Token rotation resolves by stable window id and invalidates old target',
      () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'stable', token: 'c1'),
    ]);
    const first = RuangApp(
      token: 'c1',
      windowId: 'stable',
      label: 'Chrome 1',
      display: 0,
    );
    const refreshed = RuangApp(
      token: 'c2',
      windowId: 'stable',
      label: 'Chrome 1',
      display: 0,
    );
    bar.populate([first], first.token);
    expect(bar.begin(first), isTrue);
    bar.complete(first, false);
    bar.populate([refreshed], refreshed.token);
    expect(bar.slots.first.app, same(refreshed));
    expect(bar.begin(first), isFalse);
    expect(bar.begin(refreshed), isTrue);
    expect(bar.pendingApp, same(refreshed));
    bar.dispose();
  });

  test('Pin changes persist and toggling a fifth app cannot exceed four pins',
      () {
    var saved = <RuangAppPin>[];
    final bar = RuangQuickApps(
      pins: const [
        RuangAppPin(token: 'a'),
        RuangAppPin(token: 'b'),
        RuangAppPin(token: 'c'),
        RuangAppPin(token: 'd'),
      ],
      onPinsChanged: (pins) => saved = pins,
    );
    bar.populate([
      a,
      b,
      c,
      const RuangApp(token: 'd', label: 'Edge 1', display: 0),
      const RuangApp(token: 'e', label: 'Cursor 1', display: 0)
    ], 'a');
    bar.togglePin(const RuangApp(token: 'e', label: 'Cursor 1', display: 0));
    expect(saved, isEmpty);
    bar.togglePin(a);
    expect(saved.map((pin) => pin.identityKey), ['b', 'c', 'd']);
    expect(bar.pins.map((pin) => pin.identityKey), ['b', 'c', 'd']);
    bar.dispose();
  });

  test('Empty pin storage falls back to host order without pin persistence',
      () {
    final bar = RuangQuickApps(pins: const []);
    bar.populate([c, a, b], 'a');
    expect(bar.slots.map((slot) => slot.app?.token), ['c', 'a', 'b', isNull]);
    expect(bar.pins, isEmpty);
    bar.dispose();
  });
}
