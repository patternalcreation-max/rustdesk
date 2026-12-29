import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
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

  test('Window ID miss falls back to the persisted token', () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'old-window', token: 'stable-token'),
    ]);
    const refreshed = RuangApp(
      token: 'stable-token',
      windowId: 'new-window',
      label: 'Chrome 1',
      display: 0,
    );
    bar.populate([refreshed], refreshed.token);
    expect(bar.slots.first.app, same(refreshed));
    bar.dispose();
  });

  test('Exact window ID wins over an earlier token collision', () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'stable', token: 'shared'),
    ]);
    const tokenMatch = RuangApp(
      token: 'shared', windowId: 'other', label: 'Chrome 1', display: 0,
    );
    const idMatch = RuangApp(
      token: 'shared', windowId: 'stable', label: 'Chrome 2', display: 0,
    );
    bar.populate([tokenMatch, idMatch], idMatch.token);
    expect(bar.slots.first.app, same(idMatch));
    bar.dispose();
  });

  test('Pin records with the same window or fallback token occupy one slot', () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'stable', token: 'a'),
      RuangAppPin(token: 'a'),
      RuangAppPin(windowId: 'other', token: 'b'),
      RuangAppPin(windowId: 'other', token: 'b-new'),
    ]);
    expect(bar.pins.map((pin) => pin.identityKey), ['stable', 'other']);
    bar.populate([a, b], 'a');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', isNull, isNull]);
    bar.dispose();
  });

  test('Mixed alias pins cannot assign one host window twice', () {
    final bar = RuangQuickApps(pins: const [
      RuangAppPin(windowId: 'stable', token: 'old'),
      RuangAppPin(token: 'new'),
    ]);
    const current = RuangApp(
      token: 'new', windowId: 'stable', label: 'Chrome 1', display: 0,
    );
    bar.populate([current], current.token);
    expect(bar.slots.map((slot) => slot.app?.token), ['new', isNull, isNull, isNull]);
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
    bar.togglePin(a);
    expect(saved.map((pin) => pin.identityKey), ['b', 'c', 'd', 'a']);
    bar.dispose();
  });

  test('active app pin toggle persists the identity used by More', () {
    var saved = <RuangAppPin>[];
    final bar = RuangQuickApps(
      onPinsChanged: (pins) => saved = pins,
    );
    bar.populate([a, b, c], 'b');
    final active = bar.activeApp;
    expect(active, same(b));
    expect(bar.isPinned(active!), isFalse);
    expect(bar.canTogglePin(active), isTrue);

    expect(bar.togglePin(active), isTrue);
    expect(saved.map((pin) => pin.identityKey), ['b']);
    expect(bar.isPinned(active), isTrue);

    expect(bar.togglePin(active), isTrue);
    expect(saved, isEmpty);
    expect(bar.isPinned(active), isFalse);
    bar.dispose();
  });

  testWidgets('More active-app pin tile toggles its dynamic state and storage',
      (tester) async {
    var saved = <RuangAppPin>[];
    final bar = RuangQuickApps(onPinsChanged: (pins) => saved = pins);
    bar.populate([a, b, c], 'b');
    await tester.pumpWidget(MaterialApp(
      home: Material(
        child: RuangActiveAppPinTile(
          quickApps: bar,
          canUse: () => true,
          label: (english, _) => english,
        ),
      ),
    ));
    expect(find.text('Pin active app'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ruang-more-active-pin')));
    await tester.pump();
    expect(saved.map((pin) => pin.identityKey), ['b']);
    expect(find.text('Unpin active app'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ruang-more-active-pin')));
    await tester.pump();
    expect(saved, isEmpty);
    expect(find.text('Pin active app'), findsOneWidget);
    bar.dispose();
  });

  test('Unchanged refreshes retain tile identity and revision guards', () {
    final bar = RuangQuickApps();
    final start = bar.revision;
    bar.populate([a, b, c], 'a');
    final held = bar.apps;
    expect(bar.revision, start + 1);
    bar.populate([a, b, c], 'a');
    expect(bar.apps[0], same(held[0]));
    expect(bar.begin(held[0]), isTrue);
    expect(bar.pendingApp, same(held[0]));
    bar.complete(held[0], false);
    expect(bar.pendingApp, isNull);
    bar.dispose();
  });

  test('Interaction keeps the held list until release after a refresh', () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'a');
    final held = bar.apps;
    bar.setInteracting(true);
    bar.populate([a, c, b], 'b');
    expect(bar.apps, same(held));
    expect(bar.begin(a), isTrue);
    bar.complete(a, true);
    bar.setInteracting(false);
    expect(bar.apps, [a, c, b]);
    bar.dispose();
    bar.setInteracting(false);
  });

  test('Interaction also freezes rendered slots until release', () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'a');
    bar.setInteracting(true);
    bar.populate([c, a, b], 'c');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', 'c', isNull]);

    bar.setInteracting(false);
    expect(bar.slots.map((slot) => slot.app?.token), ['c', 'a', 'b', isNull]);
    bar.dispose();
  });

  test('Collapse hides slots without retaining stale tap targets', () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'c');
    bar.foreground('b');
    bar.collapse();
    expect(bar.apps, isEmpty);
    expect(bar.begin(b), isFalse);
    expect(bar.matches('a', 0, RegExp('Codex')), isTrue);
    expect(bar.matches('a', 1, RegExp('Codex')), isFalse);
    bar.populate([a, b, c], 'b');
    expect(bar.apps, [a, b, c]);
    bar.clear();
    expect(bar.matches('a', 0, RegExp('Codex')), isFalse);
    bar.dispose();
  });

  test('Held tiles reject replacements with the same label', () {
    final bar = RuangQuickApps();
    const next = RuangApp(token: 'new', label: 'Chrome 1', display: 0);
    bar.populate([a, b, c], 'a');
    bar.setInteracting(true);
    const unchanged = RuangApp(token: 'a', label: 'Codex 1', display: 0);
    bar.populate([unchanged, next, c], 'new');
    expect(bar.apps, [a, b, c]);
    expect(bar.begin(b), isFalse);
    expect(bar.begin(next), isFalse);
    expect(bar.begin(a), isTrue);
    bar.setInteracting(false);
    bar.complete(a, true);
    expect(bar.apps, [a, next, c]);
    expect(bar.begin(b), isFalse);
    bar.dispose();
  });

  test('Rotating tokens preserve host order and invalidate held targets', () {
    final bar = RuangQuickApps();
    const first = RuangApp(
      token: 'c1', windowId: 'stable', label: 'Chrome 1', display: 0,
    );
    const refreshed = RuangApp(
      token: 'c2', windowId: 'stable', label: 'Chrome 1', display: 0,
      minimized: true,
    );
    bar.populate([a, first, c], first.token);
    bar.setInteracting(true);
    bar.populate([a, c, refreshed], null);
    expect(bar.begin(first), isFalse);
    expect(bar.begin(refreshed), isFalse);
    bar.setInteracting(false);
    expect(bar.apps, [a, c, refreshed]);
    expect(bar.begin(first), isFalse);
    expect(bar.begin(refreshed), isTrue);
    expect(bar.pending, 'c2');
    bar.dispose();
  });

  test('Revision guards asynchronous reads independently of touch state', () {
    final bar = RuangQuickApps();
    final start = bar.revision;
    bar.populate([a, b], 'a');
    expect(bar.revision, start + 1);
    bar.setInteracting(true);
    bar.foreground('b');
    bar.foreground('b');
    bar.setInteracting(false);
    expect(bar.revision, start + 2);
    expect(bar.begin(a), isTrue);
    expect(bar.revision, start + 3);
    bar.populate([b], 'b');
    bar.complete(b, true);
    expect(bar.revision, start + 3);
    bar.complete(a, true);
    expect(bar.revision, start + 4);
    bar.setInteracting(true);
    bar.clear();
    expect(bar.revision, start + 5);
    bar.populate([a, b], 'b');
    expect(bar.apps, [a, b]);
    bar.dispose();
  });

  test('Stale completion cannot clear a fresh selection after reconnect', () {
    final bar = RuangQuickApps();
    bar.populate([a, b], 'b');
    expect(bar.begin(a), isTrue);
    bar.populate([b], 'b');
    expect(bar.pending, 'a');
    bar.clear();
    expect(bar.apps, isEmpty);
    final fresh = RuangApp(token: 'a', label: 'Codex 1', display: 0);
    bar.populate([fresh, b], 'b');
    expect(bar.begin(fresh), isTrue);
    bar.complete(a, true);
    expect(bar.pending, 'a');
    expect(bar.active, 'b');
    bar.complete(fresh, true);
    expect(bar.active, 'a');
    expect(bar.pending, isNull);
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

  test('Missing placeholders can be removed and persisted independently', () {
    var saved = <RuangAppPin>[];
    final bar = RuangQuickApps(
      pins: const [RuangAppPin(token: 'missing'), RuangAppPin(token: 'a')],
      onPinsChanged: (pins) => saved = pins,
    );
    bar.populate([a], 'a');
    expect(bar.hasMissingPins, isTrue);
    expect(bar.unpinSlot(0), isTrue);
    expect(bar.pins, [const RuangAppPin(token: 'a')]);
    expect(saved, [const RuangAppPin(token: 'a')]);
    expect(bar.hasMissingPins, isFalse);
    bar.dispose();
  });

  test('Clear unavailable pins removes only stale stored identities', () {
    var saved = <RuangAppPin>[];
    final bar = RuangQuickApps(
      pins: const [RuangAppPin(token: 'missing'), RuangAppPin(token: 'a')],
      onPinsChanged: (pins) => saved = pins,
    );
    bar.populate([a], 'a');
    expect(bar.clearMissingPins(), isTrue);
    expect(bar.pins, [const RuangAppPin(token: 'a')]);
    expect(saved, [const RuangAppPin(token: 'a')]);
    bar.dispose();
  });

  test('Resetting pins clears the active shelf without rewriting storage', () {
    var writes = 0;
    final bar = RuangQuickApps(
      pins: const [RuangAppPin(token: 'a')],
      onPinsChanged: (_) => writes++,
    );
    bar.populate([a], 'a');
    expect(bar.clearPins(persist: false), isTrue);
    expect(bar.pins, isEmpty);
    expect(bar.slots.first.app, same(a));
    expect(writes, 0);
    bar.dispose();
  });

  test('Pending refresh stays frozen until the switch completes', () {
    final bar = RuangQuickApps();
    bar.populate([a, b], 'a');
    expect(bar.begin(a), isTrue);
    bar.populate([b, c], 'b');
    expect(bar.slots.map((slot) => slot.app?.token), ['a', 'b', isNull, isNull]);
    bar.complete(a, false);
    expect(bar.slots.map((slot) => slot.app?.token), ['b', 'c', isNull, isNull]);
    bar.dispose();
  });
}
