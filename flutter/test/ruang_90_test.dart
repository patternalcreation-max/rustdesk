import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/ruang/composer.dart';
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_hbb/mobile/ruang/surface.dart';

void main() {
  test(
      '90 covering the iPad and pausing keyboard input do not revoke a session or discard a draft',
      () {
    const open = RuangInputAccess(granted: true, blocked: false);
    const covered = RuangInputAccess(granted: true, blocked: true);
    const revoked = RuangInputAccess(granted: false, blocked: true);
    RuangRoomSnapshot snapshot(RuangInputAccess input, String geometry,
            {bool clipboard = true}) =>
        input.snapshot(
            identity: ('test', 1),
            clipboard: clipboard,
            geometry: geometry,
            caps: 971);
    final before = snapshot(open, 'wide');
    expect(open.canSend, isTrue);
    expect(covered.canSend, isFalse);
    expect(before.losesAccess(snapshot(covered, 'wide')), isFalse);
    final changed = snapshot(covered, 'tall');
    expect(before.losesAccess(changed), isFalse);
    expect(changed.losesAccess(snapshot(covered, 'tall', clipboard: false)),
        isTrue);
    expect(changed.losesAccess(snapshot(revoked, 'tall')), isTrue);
    expect(revoked.canSend, isFalse);
  });
  testWidgets(
      '90 typing in Compose postpones the local iPad curtain but clearing programmatically does not',
      (tester) async {
    int covers = 0;
    final idle = RuangIdleCover(() => covers++);
    final controller = TextEditingController();
    addTearDown(idle.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: RuangFloatingComposer(
                controller: controller,
                label: 'Compose',
                modern: true,
                terminal: false,
                onInsert: null,
                onEdit: idle.activity))));
    idle.setDelay(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 50));
    await tester.enterText(find.byType(TextField), 'Input');
    await tester.pump(const Duration(seconds: 30));
    expect(covers, 0);
    controller.clear();
    await tester.pump(const Duration(seconds: 30));
    expect(covers, 1);
  });
  test(
      '90 iPad pixel steps use actual pixel density and preserve the current focal point',
      () {
    const bounds = RuangCanvas(Size(1100, 800), Size(3840, 2160));
    const center = Offset(.45, .58);
    for (final pixel in [1, 1.5, 2]) {
      final step = bounds.pixelView(center, 2, pixel.toDouble())!;
      final actual = bounds.restore(step);
      expect(actual.scale, pixel / 2);
      final saved = bounds.save(actual.scale, actual.offset);
      expect((saved.center - center).distance, lessThan(1e-8));
    }
    final portrait = RuangCanvas(bounds.area.flipped, bounds.image);
    expect(portrait.restore(portrait.pixelView(center, 3, 1.5)!).scale, .5);
  });

  test('90 never labels a clamped zoom as exact or accepts non-finite values',
      () {
    const small = RuangCanvas(Size(1024, 768), Size(640, 480));
    const bounds = RuangCanvas(Size(1024, 768), Size(2560, 1440));
    const center = Offset(.5, .5);
    expect(small.pixelView(center, 2, 1), isNull);
    expect(bounds.pixelView(center, 0, 1), isNull);
    expect(bounds.pixelView(center, double.nan, 1), isNull);
    expect(bounds.pixelView(center, 2, 9), isNull);
    expect(bounds.pixelView(const Offset(double.infinity, 0), 2, 1), isNull);
  });
  test('90 video preference is scoped to the PC and resets independently', () {
    final shared = <String, String>{}, peer = <String, String>{};
    RuangPreferences prefs(String id) => RuangPreferences.forPeer(
        id,
        (k) => shared[k] ?? '',
        (k, v) => shared[k] = v,
        (id, k) => peer['$id/$k'] ?? '',
        (id, k, v) => peer['$id/$k'] = v);
    prefs('a').save('pace', 'eco');
    prefs('a').reset(globalOnly: true);
    expect(prefs('a').idleFps, 8);
    expect(prefs('b').idleFps, 15);
    prefs('a').reset();
    expect(prefs('a').idleFps, 15);
    prefs('a').save('pace', 'smooth');
    expect(prefs('a').idleFps, 0);
  });

  test('90 pinned-apps is a per-peer resettable preference', () {
    final shared = <String, String>{}, peer = <String, String>{};
    RuangPreferences prefs(String id) => RuangPreferences.forPeer(
        id,
        (k) => shared[k] ?? '',
        (k, v) => shared[k] = v,
        (id, k) => peer['$id/$k'] ?? '',
        (id, k, v) => peer['$id/$k'] = v);
    expect(prefs('a').get('pinned-apps'), isEmpty);
    prefs('a').save('pinned-apps', '[{"token":"a"}]');
    prefs('a').reset(globalOnly: true);
    expect(prefs('a').get('pinned-apps'), '[{"token":"a"}]');
    prefs('a').reset();
    expect(prefs('a').get('pinned-apps'), isEmpty);
  });
  test('90 old hosts and revoked sessions never receive pace commands',
      () async {
    var offered = false, authorized = true;
    final events = <Map<String, dynamic>>[];
    final link = RuangLink(
        allowed: () => authorized,
        capabilities: () => 971,
        allowPace: () => offered,
        send: (raw) async {
          events.add(jsonDecode(raw)['v']);
        });
    await link.setIdleFps(15);
    expect(events, isEmpty);
    offered = true;
    await link.setIdleFps(100);
    expect(events, isEmpty);
    final pending = link.setIdleFps(15);
    expect(events.single['idle'], 15);
    link.invalidate();
    link.accept(jsonEncode({...events.first, 'ok': true}));
    await pending;
    authorized = false;
    await link.setIdleFps(8);
    expect(events, hasLength(1));
    link.dispose();
  });
  test(
      '90 pace negotiation collapses duplicates, retries failures and resets after reconnect',
      () async {
    final events = <Map<String, dynamic>>[];
    final link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        allowPace: () => true,
        send: (raw) async {
          events.add(jsonDecode(raw)['v']);
        });
    Future<void> change(int idle, bool success) async {
      final pending = link.setIdleFps(idle);
      expect(events.last['op'], 'video_pace');
      link.accept(jsonEncode({...events.last, 'ok': success}));
      await pending;
    }

    await change(15, false);
    await change(15, true);
    await link.setIdleFps(15);
    expect(events, hasLength(2));
    await change(0, true);
    expect(events.last['idle'], 0);
    link.invalidate();
    await change(0, true);
    expect(events, hasLength(4));
    link.dispose();
  });

  testWidgets(
      '90 idle curtain starts only by choice and respects activity, pause and teardown',
      (tester) async {
    int calls = 0;
    final idle = RuangIdleCover(() => calls++);
    idle.setDelay(Duration.zero);
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 0);
    idle.setDelay(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 40));
    idle.activity();
    await tester.pump(const Duration(seconds: 30));
    expect(calls, 0);
    idle.pause(true);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 0);
    idle.pause(false);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 1);
    idle.pause(true);
    idle.pause(false);
    idle.dispose();
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 1);
  });
}
