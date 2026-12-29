import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/ruang/local_clipboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/mobile/ruang/performance.dart';
import 'package:flutter_hbb/mobile/ruang/surface.dart';
import 'package:flutter_hbb/mobile/ruang/capsule.dart';
import 'package:flutter_hbb/mobile/ruang/canvas.dart';
import 'package:flutter_hbb/mobile/ruang/composer.dart';
import 'package:flutter_hbb/mobile/ruang/hold_menu.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_quick_apps.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_edge.dart';

void main() {
  testWidgets('glass quality uses a five sigma blur', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: RuangGlass(
        quality: RuangGlassQuality.lowBlur,
        child: SizedBox(width: 80, height: 40),
      ),
    ));
    final filter = t.widget<BackdropFilter>(find.byType(BackdropFilter));
    expect(filter.filter.toString(), contains('5'));
  });

  testWidgets('solid quality and accessibility settings remove the backdrop filter',
      (t) async {
    Future<void> pump(MediaQueryData data, RuangGlassQuality quality,
        {String style = 'auto'}) async {
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: data,
          child: RuangGlass(
            quality: quality,
            style: style,
            child: const SizedBox(width: 80, height: 40),
          ),
        ),
      ));
      expect(find.byType(BackdropFilter), findsNothing);
    }

    await pump(const MediaQueryData(), RuangGlassQuality.solid);
    await pump(const MediaQueryData(), RuangGlassQuality.full, style: 'solid');
    await pump(const MediaQueryData(highContrast: true), RuangGlassQuality.full);
    await pump(const MediaQueryData(disableAnimations: true),
        RuangGlassQuality.full);
  });

  test('only a session or access change discards an unsent draft', () {
    RuangRoomSnapshot snapshot(String geometry, {int session = 1, bool clipboard = true}) =>
        (identity: ('A', session), geometry: geometry, allowed: true, clipboard: clipboard, caps: 971);
    final before = snapshot('1920x1080');
    expect(before.losesAccess(snapshot('1080x1920')), isFalse);
    expect(before.losesAccess(snapshot('1080x1920', session: 2)), isTrue);
    expect(before.losesAccess(snapshot('1920x1080', clipboard: false)), isTrue);
  });

  testWidgets('auto-keyboard policy covers local, repeated and blocked taps',
      (t) async {
    var requests = 0;
    var external = false;
    var autoKeyboard = true;
    var preview = false;
    var keyboardVisible = false;
    var editorMounted = true;
    var retryAllowed = true;
    final postFrame = <void Function()>[];
    final local = RuangField({
      'token': 'window',
      'field': 'editor',
      'state': 'editable',
    });
    final protected = RuangField({
      'token': 'window',
      'field': 'password',
      'state': 'protected',
    });
    Widget scene(RuangField field) => MaterialApp(
          home: Material(
            child: GestureDetector(
              key: const Key('ruang-field-tap'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (ruangShouldShowKeyboard(
                  field: field,
                  external: external,
                  autoKeyboard: autoKeyboard,
                  previewActive: preview,
                )) {
                  // A hidden iPad keyboard still receives a fresh request on a
                  // repeated local tap.
                  ruangRequestKeyboard<String>(
                    currentState: () => editorMounted ? 'editor' : null,
                    request: (_) {
                      keyboardVisible = true;
                      requests++;
                    },
                    postFrame: postFrame.add,
                    canRetry: () => retryAllowed,
                  );
                }
              },
              child: const SizedBox.expand(),
            ),
          ),
        );

    await t.pumpWidget(scene(local));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 1);
    keyboardVisible = false;
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 2);
    expect(keyboardVisible, isTrue);

    editorMounted = false;
    await t.pumpWidget(scene(local));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 2);
    expect(postFrame, hasLength(1));
    editorMounted = true;
    postFrame.removeAt(0)();
    expect(requests, 3);

    editorMounted = false;
    retryAllowed = false;
    await t.pumpWidget(scene(local));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(postFrame, hasLength(1));
    postFrame.removeAt(0)();
    expect(requests, 3);
    editorMounted = true;
    retryAllowed = true;

    external = true;
    await t.pumpWidget(scene(local));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 3);

    external = false;
    preview = true;
    await t.pumpWidget(scene(local));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 3);

    preview = false;
    autoKeyboard = false;
    await t.pumpWidget(scene(local));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 3);

    autoKeyboard = true;
    await t.pumpWidget(scene(protected));
    await t.tap(find.byKey(const Key('ruang-field-tap')));
    expect(requests, 3);
  });

  testWidgets('Stage waits for a late receipt within the link timeout', (t) async {
    var current = (width: 1920, height: 1080);
    final stage = RuangVirtualStage(
      monitor: () => AdaptiveMonitor(index:1, count:2, current:current, virtual:true, modes:const []),
      request: (_, mode) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        current = mode;
      },
    );
    final pending = stage.rotate();
    await t.pump(const Duration(seconds: 2));
    expect(await pending, isTrue);
    expect(stage.canRestore, isTrue);
  });

  test('clipboard restoration defaults on independently for each peer', () {
    final saved = <(String, String), String>{};
    RuangPreferences prefs(String id) => RuangPreferences.forPeer(
      id, (_) => 'N', (_, __) => fail('global write'),
      (id, key) => saved[(id, key)] ?? '',
      (id, key, value) => saved[(id, key)] = value,
    );
    prefs('A').save('restore-pc', 'N');
    expect(prefs('A').enabled('restore-pc'), isFalse);
    expect(prefs('B').enabled('restore-pc'), isTrue);
  });

  test('geometry before a lost Stage receipt preserves restoration only for this display and session', () async {
    const original = (width: 1920, height: 1080);
    const target = (width: 1816, height: 1252);
    var current = original;
    var index = 1, session = 1;
    var switchDisplay = false, disconnect = false;
    final stage = RuangVirtualStage(
      scope: () => session,
      monitor: () => AdaptiveMonitor(index:index, count:3, current:current, virtual:true, modes:const []),
      request: (_, mode) async {
        current = mode;
        if (switchDisplay) index++;
        if (disconnect) session++;
        throw const FormatException('receipt invalidated');
      },
    );
    expect(await stage.apply(target), isTrue);
    expect(stage.canRestore, isTrue);
    expect(await stage.restore(), isTrue);
    expect(current, original);
    switchDisplay = true;
    expect(await stage.apply(target), isFalse);
    switchDisplay = false;
    disconnect = true;
    expect(await stage.apply(original), isFalse);
    expect(stage.canRestore, isFalse);
  });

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

  testWidgets(
      '88 system editor Copy and Cut use only the local iPad channel in session',
      (t) async {
    final api = t.binding.defaultBinaryMessenger;
    final writes = <String>[];
    const local = MethodChannel('ruang/ipad');
    api.setMockMethodCallHandler(local, (m) async {
      expect(m.method, 'copyLocalText');
      writes.add(utf8.decode(m.arguments as Uint8List));
      return true;
    });
    addTearDown(() => api.setMockMethodCallHandler(local, null));
    api.setMockMethodCallHandler(SystemChannels.platform, (m) async {
      if (m.method == 'Clipboard.setData') writes.add('system');
      return null;
    });
    addTearDown(
        () => api.setMockMethodCallHandler(SystemChannels.platform, null));
    final messenger = RuangClipboardMessenger(api);
    final bridge =
        MethodChannel('flutter/platform', const JSONMethodCodec(), messenger);
    await bridge.invokeMethod<void>('Clipboard.setData', {'text': 'outside'});
    RuangClipboardMessenger.active = true;
    addTearDown(() => RuangClipboardMessenger.active = false);
    await bridge.invokeMethod<void>('Clipboard.setData', {'text': 'test iPad'});
    expect(writes, ['system', 'test iPad']);
    expect(ruangPassiveClipboard(true, ''), false);
    expect(ruangPassiveClipboard(true, 'Windows'), false);
    expect(ruangPassiveClipboard(false, 'Windows'), true);
  });

  testWidgets(
      '88 middle bezel passes taps and vertical drags, claims inward pulls',
      (t) async {
    var taps = 0, pulls = 0;
    double scroll = 0;
    await t.pumpWidget(MaterialApp(
        home: Stack(fit: StackFit.expand, children: [
      GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          onVerticalDragUpdate: (d) => scroll += d.delta.dy),
      RuangBezel(onLeft: () => pulls++, onRight: () => pulls++),
    ])));
    await t.tapAt(const Offset(8, 300));
    await t.dragFrom(const Offset(792, 300), const Offset(0, 60));
    expect(taps, 1);
    expect(scroll, greaterThan(0));
    await t.dragFrom(const Offset(8, 300), const Offset(80, 0));
    await t.dragFrom(const Offset(8, 30), const Offset(80, 0));
    expect(pulls, 1);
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

  test('88 transport rejects control characters even outside the draft editor',
      () async {
    final sent = <String>[];
    late RuangLink link;
    link = RuangLink(
        allowed: () => true,
        capabilities: () => 971,
        capabilitiesV2: () => 1,
        send: (m) async {
          sent.add(m);
          final data = jsonDecode(m)['v'] as Map;
          link.accept(jsonEncode({
            'op': data['op'],
            'id': data['id'],
            'ok': true,
            'pasted': true
          }));
        });
    for (final input in ['a\u001b', 'a\u0085', 'a\u2028', 'a\tb']) {
      final field = RuangField({
        'token': 'w',
        'field': 'f',
        'state': 'editable',
        if (input.contains('\t')) 'profile': 'terminal'
      });
      expect(await link.compose(input, field, valid: () => true), isNull);
    }
    expect(sent, isEmpty);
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
    var opened = 0, submissions = 0;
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
                        onSubmit: () => submissions++,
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
    expect(find.byIcon(Icons.undo_rounded), findsOneWidget);
    expect(find.text('Esc'), findsOneWidget);
    final live = t.widget<InkWell>(find.byKey(const Key('ruang-live')));
    expect(
        live.overlayColor?.resolve(<WidgetState>{WidgetState.pressed}),
        isNot(Colors.transparent));
    await t.tap(find.byKey(const Key('ruang-live')));
    expect(opened, 1);
    final send = find.text('Hold to send');
    await t.tap(send);
    expect(submissions, 0);
    await t.longPress(send);
    expect(submissions, 1);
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

  testWidgets('capsule exposes four stable slots and pending indicator', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: Center(
          child: RuangLivingCapsule(
            apps: const [
              RuangApp(token: 'a', label: 'Codex', display: 0),
              RuangApp(token: 'b', label: 'Browser', display: 0),
              RuangApp(token: 'c', label: 'Chat', display: 0),
              RuangApp(token: 'd', label: 'Docs', display: 0),
            ],
            active: 'a',
            pendingToken: 'c',
            keyboard: false,
            onPick: (_) {},
            onAction: (_) {},
            onChord: (_) {},
            onCompose: () {},
            onSubmit: null,
            onControls: () {},
            onCaret: (_, __, ___) {},
            onDock: (_) {},
            onTop: false,
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('ruang-slot-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('ruang-pending-c')), findsOneWidget);
    expect(find.bySemanticsLabel('Browser'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('narrow capsule scrolls chat controls and favorites without overflow',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 260));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: RuangLivingCapsule(
          apps: const [],
          active: null,
          keyboard: true,
          onPick: (_) {},
          onAction: (_) {},
          onChord: (_) {},
          onCompose: () {},
          onControls: () {},
          onCaret: (_, __, ___) {},
          onDock: (_) {},
          onNewline: () {},
          onSubmit: () {},
          onTop: false,
          favorites: RuangChord.values,
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Paste PC hold entry dispatches the Windows paste chord', (t) async {
    final chords = <RuangChord>[];
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: RuangLivingCapsule(
          apps: const [],
          active: null,
          keyboard: false,
          onPick: (_) {},
          onAction: (_) {},
          onChord: chords.add,
          onCompose: () {},
          onControls: () {},
          onCaret: (_, __, ___) {},
          onDock: (_) {},
          onTop: false,
        ),
      ),
    ));
    final empty = find.byKey(const Key('ruang-capsule-empty'));
    final hold = await t.startGesture(t.getCenter(empty));
    await t.pump(const Duration(milliseconds: 420));
    await hold.up();
    await t.tap(find.bySemanticsLabel('Paste PC'));
    expect(chords, [RuangChord.paste]);
  });

  testWidgets('unavailable pinned slots expose a removable long press', (t) async {
    var removed = -1;
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: RuangLivingCapsule(
          apps: const [],
          slots: const [
            RuangAppSlot(index: 0, pin: RuangAppPin(token: 'missing')),
          ],
          active: null,
          keyboard: false,
          onPick: (_) {},
          onPin: (_) {},
          onUnpinSlot: (index) => removed = index,
          onAction: (_) {},
          onChord: (_) {},
          onCompose: () {},
          onControls: () {},
          onCaret: (_, __, ___) {},
          onDock: (_) {},
          onTop: false,
        ),
      ),
    ));
    final slot = find.byKey(const ValueKey('ruang-slot-0'));
    expect(find.bySemanticsLabel('Pinned app 1 unavailable. Hold to remove'),
        findsOneWidget);
    await t.longPress(slot);
    expect(removed, 0);
  });

  testWidgets('capsule hold overlay spans the capsule and preserves core gestures',
      (t) async {
    var selected = <String>[];
    var pins = 0, docks = 0, canvasLongPress = 0, canvasDrag = 0;
    await t.binding.setSurfaceSize(const Size(834, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final apps = const [
      RuangApp(token: 'a', label: 'Codex', display: 0),
      RuangApp(token: 'b', label: 'Browser', display: 0),
    ];
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => canvasLongPress++,
          onVerticalDragEnd: (_) => canvasDrag++,
          child: Center(
            child: RuangLivingCapsule(
            apps: apps,
            slots: const [
              RuangAppSlot(index: 0, app: RuangApp(token: 'a', label: 'Codex', display: 0)),
              RuangAppSlot(index: 1, pin: RuangAppPin(token: 'missing')),
              RuangAppSlot(index: 2, app: RuangApp(token: 'b', label: 'Browser', display: 0)),
              RuangAppSlot(index: 3),
            ],
            active: 'a',
            pendingToken: 'b',
            keyboard: false,
            holdEntries: const [
              RuangHoldMenuEntry(
                id: 'copy-pc', label: 'Copy PC', icon: Icons.copy_rounded,
                action: RuangAction.copyToPad,
              ),
              RuangHoldMenuEntry(
                id: 'disabled', label: 'Disabled', icon: Icons.block,
                action: RuangAction.controls, enabled: false,
              ),
            ],
            onHoldAction: (entry) => selected.add(entry.id),
            onPick: (_) {},
            onAction: (_) {},
            onChord: (_) {},
            onCompose: () {},
            onControls: () {},
            onCaret: (_, __, ___) {},
            onDock: (_) => docks++,
            onPin: (_) => pins++,
            onTop: false,
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('ruang-slot-$i')), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Pinned app 2 unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('ruang-pending-b')), findsOneWidget);

    final empty = find.byKey(const Key('ruang-capsule-empty'));
    final origin = t.getCenter(empty);
    final hold = await t.startGesture(origin);
    await t.pump(const Duration(milliseconds: 420));
    await hold.up();
    expect(find.bySemanticsLabel('Copy PC'), findsOneWidget);
    expect(find.bySemanticsLabel('Disabled'), findsOneWidget);
    expect(find.byIcon(Icons.block), findsOneWidget);
    expect(t.getSize(find.bySemanticsLabel('Copy PC')), const Size(44, 44));
    await t.tap(find.bySemanticsLabel('Copy PC'));
    expect(selected, ['copy-pc']);

    await t.longPress(find.byKey(const ValueKey('ruang-app-a')));
    expect(pins, 1);
    expect(canvasLongPress, 0);
    expect(find.bySemanticsLabel('Copy PC'), findsNothing);

    await t.flingFrom(t.getCenter(empty), const Offset(0, -120), 1000);
    expect(docks + canvasDrag, 1);
    expect(canvasLongPress, 0);

    expect(t.takeException(), isNull);
  });

  testWidgets('reading pill remains safe when active app is outside visible apps',
      (t) async {
    var picks = 0;
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: Center(
          child: RuangLivingCapsule(
            apps: const [
              RuangApp(token: 'a', label: 'Codex', display: 0),
              RuangApp(token: 'b', label: 'Browser', display: 0),
            ],
            active: 'outside-visible-slots',
            keyboard: false,
            idle: const Duration(milliseconds: 1),
            onPick: (_) => picks++,
            onAction: (_) {},
            onChord: (_) {},
            onCompose: () {},
            onControls: () {},
            onCaret: (_, __, ___) {},
            onDock: (_) {},
            onTop: false,
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 2));
    await t.fling(find.byKey(const Key('ruang-pill')), const Offset(-180, 0),
        1000);
    expect(t.takeException(), isNull);
    expect(picks, 0);
  });

}
