import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_app_bar.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const apps = [
    RuangApp(label: 'Codex 1', token: 'agent', display: 0),
    RuangApp(label: 'Chrome 1', token: 'docs', display: 0),
    RuangApp(label: 'Chrome 2', token: 'preview', display: 1),
  ];
  final actions = <String>[];
  setUp(actions.clear);

  testWidgets('85 return inserts a break and only holding Submit may send', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 304,
            child: RuangAppTab(
              dockedTop: false,
              onShow: () => actions.add('apps'),
              onNewline: () => actions.add('line'),
              onSubmit: () => actions.add('send'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('New line'));
    await tester.tap(find.text('Hold to send'));
    await tester.pump();
    expect(actions, ['line']);
    final hold = await tester.startGesture(
      tester.getCenter(find.text('Hold to send')),
    );
    await tester.pump(const Duration(milliseconds: 140));
    await hold.moveBy(const Offset(-80, 0));
    await tester.pump(const Duration(milliseconds: 600));
    await hold.up();
    expect(actions, ['line']);
    await tester.longPress(find.text('Hold to send'));
    await tester.tap(find.text('Apps'));
    await tester.pump();
    expect(actions, ['line', 'send', 'apps']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('85 the toggle and verified chat keys stay put at both sizes', (
    t,
  ) async {
    Widget build(double width, bool expanded, int field) {
      void line() => actions.add('line');
      void send() => actions.add('send');
      return MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            child: Align(
              alignment: Alignment.centerRight,
              heightFactor: 1,
              child: expanded
                  ? RuangAppBar(
                      apps: apps,
                      onSelect: (_) {},
                      onApps: () {},
                      onHide: () => actions.add('hide'),
                      onNewline: line,
                      onSubmit: send,
                      chatIdentity: field,
                      nextDisplay: 1,
                      onDock: (_) {},
                    )
                  : RuangAppTab(
                      dockedTop: false,
                      onShow: () => actions.add('show'),
                      onNewline: line,
                      onSubmit: send,
                    ),
            ),
          ),
        ),
      );
    }

    final submit = find.text('Hold to send');
    for (final width in [205.0, 304.0, 390.0, 507.0, 744.0]) {
      actions.clear();
      await t.pumpWidget(build(width, true, 1));
      final hide = find.byTooltip('Hide app bar');
      final anchor = t.getCenter(hide);
      final send = t.getCenter(submit);
      expect(t.getSize(hide).shortestSide, greaterThanOrEqualTo(44));
      await t.tap(find.text('New line'));
      await t.tap(submit);
      await t.tapAt(anchor);
      await t.pumpWidget(build(width, false, 1));
      expect(t.getCenter(find.byTooltip('Show app bar')), anchor);
      expect(t.getCenter(submit), send);
      await t.tapAt(anchor);
      expect(actions, ['line', 'hide', 'show']);
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(build(744, true, 1));
    final hold = await t.startGesture(t.getCenter(submit));
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpWidget(build(744, true, 2));
    await t.pump(const Duration(milliseconds: 550));
    await hold.up();
    expect(actions, isNot(contains('send')));
    await t.longPress(submit);
    expect(actions.last, 'send');
  });

  Widget view({
    double width = 740,
    List<RuangApp> windows = apps,
    String? pending,
    int? next,
    bool busy = false,
    bool? top,
    ValueChanged<double>? onDrag,
    ValueChanged<bool>? onInteraction,
  }) =>
      MaterialApp(
        home: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: RuangAppBar(
              apps: windows,
              activeToken: 'agent',
              pendingToken: pending,
              nextDisplay: next,
              onSwitchDisplay: () => actions.add('monitor $next'),
              busy: busy,
              onSelect: (app) => actions.add(app.token),
              onApps: () => actions.add('apps'),
              onLayout: () => actions.add('fit'),
              onKeyboard: () => actions.add('type'),
              onHide: () => actions.add('hide'),
              dockedTop: top ?? false,
              onDock: top == null
                  ? null
                  : (value) => actions.add(value ? 'top' : 'bottom'),
              onInteraction: onInteraction,
              onDrag: onDrag,
            ),
          ),
        ),
      );

  testWidgets(
    'one tap chooses the exact window, pending blocks other actions',
    (tester) async {
      await tester.pumpWidget(view());
      expect(
        tester.getSize(find.byType(RuangAppBar)).height,
        RuangAppBar.height,
      );
      expect(find.text('Codex'), findsOneWidget);
      expect(find.text('Chrome 1'), findsOneWidget);
      await tester.tap(find.text('Chrome 2'));
      expect(actions, ['preview']);

      await tester.pumpWidget(view(pending: 'preview'));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('Chrome 1'));
      await tester.tap(find.byIcon(Icons.keyboard_rounded));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpWidget(view(busy: true));
      await tester.tap(find.text('Chrome 2'));
      await tester.tap(find.byIcon(Icons.fit_screen_rounded));
      await tester.tap(find.byIcon(Icons.apps_rounded));
      expect(actions, ['preview']);
    },
  );

  testWidgets(
    '83 monitor shortcut stays pinned and locks while a window is opening',
    (tester) async {
      await tester.pumpWidget(view());
      expect(find.byIcon(Icons.desktop_windows_outlined), findsNothing);
      await tester.pumpWidget(view(width: 302, next: 1));
      final button = find.byTooltip('Switch to monitor 2');
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));
      final before = tester.getCenter(button);
      await tester.drag(find.text('Codex'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(tester.getCenter(button), before);
      await tester.tap(find.text('M2'));
      await tester.pumpWidget(view(width: 302, next: 0, windows: const []));
      await tester.tap(find.text('M1'));
      await tester.pumpWidget(view(next: 1, pending: 'docs'));
      await tester.tap(find.text('M2'));
      await tester.pumpWidget(view(next: 0, busy: true));
      await tester.tap(find.text('M1'));
      expect(actions, ['monitor 1', 'monitor 0']);
    },
  );

  testWidgets(
    'swiping reveals more windows without clicking or losing controls',
    (tester) async {
      await tester.pumpWidget(view(width: 302));
      await tester.drag(find.text('Codex'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      await tester.tap(find.text('Chrome 2'));
      await tester.tap(find.byIcon(Icons.apps_rounded));
      await tester.tap(find.byIcon(Icons.fit_screen_rounded));
      await tester.tap(find.byIcon(Icons.keyboard_rounded));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      expect(actions, ['preview', 'apps', 'fit', 'type', 'hide']);
    },
  );

  testWidgets(
    'the app list stays reachable with no windows or a small viewport',
    (tester) async {
      await tester.pumpWidget(view(width: 205, windows: const []));
      await tester.tap(find.byIcon(Icons.apps_rounded));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      expect(actions, ['apps', 'hide']);
      await tester.pumpWidget(view(width: 205));
      await tester.tap(find.text('Codex'));
      expect(actions.last, 'agent');
    },
  );

  testWidgets('85 explicit grip snaps either way, leaving window taps alone', (
    t,
  ) async {
    final drag = <double>[];
    await t.pumpWidget(view(top: false, onDrag: drag.add));
    final grip = find.byIcon(Icons.drag_indicator_rounded);
    expect(t.getSize(grip).shortestSide, greaterThanOrEqualTo(44));
    final handle = await t.startGesture(t.getCenter(grip));
    await handle.moveBy(const Offset(0, -50));
    await t.pumpWidget(view(top: false, onDrag: drag.add));
    await handle.moveBy(const Offset(0, -48));
    expect(drag.reduce((a, b) => a + b), -98);
    expect(actions, isEmpty);
    await handle.up();
    await t.pumpAndSettle();
    await t.pumpWidget(view(top: true));
    await t.tap(grip);
    await t.tap(find.text('Codex'));
    expect(actions, ['top', 'bottom', 'agent']);
  });

  testWidgets('85 freezes MRU until the last contact or fling ends', (t) async {
    final active = <bool>[];
    await t.pumpWidget(view(width: 302, onInteraction: active.add));
    final first = await t.startGesture(
      t.getCenter(find.byIcon(Icons.apps_rounded)),
    );
    final second = await t.startGesture(
      t.getCenter(find.byIcon(Icons.keyboard_arrow_down_rounded)),
    );
    await first.cancel();
    expect(active, [true]);
    await second.cancel();
    await t.pumpAndSettle();
    expect(active, [true, false]);
    active.clear();
    await t.fling(find.text('Codex'), const Offset(-50, 0), 700);
    await t.pumpAndSettle();
    expect(active, [true, false]);
    expect(actions, isEmpty);
    await t.pumpWidget(view(width: 302, windows: [apps.last, ...apps.take(2)]));
    await t.pumpAndSettle();
    expect(find.text('Chrome 2').hitTestable(), findsOneWidget);
  });

  testWidgets(
    '85 Apps restore tab keeps keyboard and passes outside taps to desktop',
    (t) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => actions.add('desktop'),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: TextField(focusNode: focus, autofocus: true),
                ),
                Positioned(
                  bottom: 6,
                  left: 8,
                  right: 8,
                  child: Center(
                    child: RuangAppTab(
                      dockedTop: false,
                      onShow: () => actions.add('restore'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final restore = find.byType(RuangAppTab);
      expect(t.getSize(restore).height, greaterThanOrEqualTo(44));
      expect(focus.hasPrimaryFocus, isTrue);
      await t.tap(restore);
      await t.pump();
      expect(focus.hasPrimaryFocus, isTrue);
      await t.tapAt(Offset(26, t.getCenter(restore).dy));
      expect(actions, ['restore', 'desktop']);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
