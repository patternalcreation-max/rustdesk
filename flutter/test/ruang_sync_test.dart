import 'dart:ui';

import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_sync.dart';
import 'package:flutter_hbb/models/tablet_viewport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final single = monitor(1);
  late AdaptiveMonitor? screen;
  late AdaptiveDisplay display;
  late RuangSync sync;
  final views = <TabletViewport?>[];

  setUp(() {
    screen = single;
    sync = RuangSync();
    views.clear();
    display = AdaptiveDisplay(
      monitor: () => screen,
      project: views.add,
      request: (_, __) async => fail('A PC hint must never resize a monitor'),
    )..observe(const Size(1210, 834), keyboard: false);
    addTearDown(display.dispose);
  });

  test('the local view follows the PC workspace, rotation and restore', () {
    for (final hint in [11, 11, null, -13, 0]) {
      sync.update(display, hint);
    }
    expect(views.map((v) => (v?.inches, v?.portrait)), [
      (11, false),
      (13, true),
      (null, null),
    ]);
  });

  test('a manual choice on iPad takes priority over PC changes', () {
    sync.update(display, 11);
    display.select(FitMode.center, single, inches: 13);
    sync.update(display, -11);
    sync.update(display, 0);
    expect(views, hasLength(2));
    expect(views.last?.inches, 13);
    expect(views.last?.portrait, isNull);
  });

  test('waits for an authorized single monitor and a known integer hint', () {
    screen = null;
    sync.update(display, 11);
    screen = monitor(2);
    sync.update(display, 11);
    screen = single;
    for (final hint in [null, '11', 11.0, 12, 0, 11]) {
      sync.update(display, hint);
    }
    expect(views.single?.inches, 11);
  });
}

AdaptiveMonitor monitor(int count) => AdaptiveMonitor(
      index: 0,
      count: count,
      current: (width: 1920, height: 1080),
      virtual: false,
      modes: const [],
    );
