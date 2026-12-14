import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/pages/remote_page.dart' show ruangDisplayFor;
import 'package:flutter_hbb/mobile/widgets/ruang_edge.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_keyboard_input.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_hbb/models/model.dart' show ruangRevealOffset;

void main() {
  testWidgets('Remote keyboard follows iPadOS independently of the app theme', (
    t,
  ) async {
    final platform = t.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.dark;
    final editor = GlobalKey<EditableTextState>();
    final focus = FocusNode();
    final controller = TextEditingController();
    final values = <String>[];
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.light,
        home: Stack(
          children: [
            RuangKeyboardInput(
              editor: editor,
              controller: controller,
              focus: focus,
              onChanged: values.add,
            ),
          ],
        ),
      ),
    );

    final state = editor.currentState!;
    state.requestKeyboard();
    await t.pump();
    expect(t.testTextInput.setClientArgs?['keyboardAppearance'], 'Brightness.dark');
    t.testTextInput.enterText('draft');
    await t.pump();
    platform.platformBrightnessTestValue = Brightness.light;
    await t.pumpAndSettle();
    expect(editor.currentState, same(state));
    expect(state.widget.keyboardAppearance, Brightness.light);
    expect(focus.hasPrimaryFocus, isTrue);
    expect(controller.text, 'draft');
    expect(values, ['draft']);

    focus.unfocus();
    await t.pump();
    state.requestKeyboard();
    await t.pump();
    expect(t.testTextInput.setClientArgs?['keyboardAppearance'], 'Brightness.light');
  });

  testWidgets('A second request reopens an attached but hidden iPad keyboard', (
    t,
  ) async {
    final editor = GlobalKey<EditableTextState>();
    final focus = FocusNode();
    final controller = TextEditingController();
    final values = <String>[];
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              RuangKeyboardInput(
                editor: editor,
                controller: controller,
                focus: focus,
                onChanged: values.add,
              ),
              RuangEdge(
                onAction: (action) {
                  if (action == RuangAction.keyboard)
                    editor.currentState!.requestKeyboard();
                },
                onChord: (_) {},
                canType: true,
                keyboard: false,
                favorites: RuangChord.parse(''),
              ),
            ],
          ),
        ),
      ),
    );
    expect(t.testTextInput.isVisible, isFalse);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byIcon(Icons.keyboard_outlined));
      await t.pump();
      expect(t.testTextInput.hasAnyClients, isTrue);
      expect(t.testTextInput.isVisible, isTrue);
      t.testTextInput.enterText('code $i');
      await t.pump();
      t.testTextInput.hide();
      await t.pump();
      expect(t.testTextInput.isVisible, isFalse);
    }
    expect(values, ['code 0', 'code 1']);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Keyboard is a single tap from a collapsed fullscreen edge', (
    t,
  ) async {
    final actions = <RuangAction>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RuangEdge(
            onAction: actions.add,
            onChord: (_) {},
            canType: true,
            keyboard: false,
            favorites: RuangChord.parse(''),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.keyboard_outlined), findsOneWidget);
    await t.tap(find.byIcon(Icons.keyboard_outlined));
    await t.pump();
    expect(actions, [RuangAction.keyboard]);
    expect(find.text('Esc'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('E1 restore hardware focus after closing a local overlay', (
    t,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var resumes = 0, clicks = 0;
    Widget surface(bool blocked) => MaterialApp(
      home: RuangInputGate(
        blocked: blocked,
        onResume: () {
          expect(focus.canRequestFocus, isTrue);
          resumes++;
          focus.requestFocus();
        },
        child: Focus(
          focusNode: focus,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => clicks++,
          ),
        ),
      ),
    );
    await t.pumpWidget(surface(false));
    focus.requestFocus();
    await t.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    await t.pumpWidget(surface(true));
    await t.pump();
    expect(focus.hasFocus, isFalse);
    await t.tapAt(const Offset(44, 44));
    expect(clicks, 0);
    await t.pumpWidget(surface(false));
    await t.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    await t.pumpWidget(surface(false));
    await t.tapAt(const Offset(44, 44));
    expect(clicks, 1);
    expect(resumes, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });
  test('A2 defaults, stable order and six unique favorites', () {
    expect(RuangChord.parse('').map((e) => e.title), [
      'Esc',
      'Tab',
      'Shift ↵',
      'Ctrl V',
      'Ctrl Z',
      'Alt Tab',
    ]);
    expect(RuangChord.parse('save,save,palette,bogus,file'), [
      RuangChord.save,
      RuangChord.palette,
      RuangChord.file,
    ]);
    expect(
      RuangChord.parse(RuangChord.values.map((e) => e.name).join(',')).length,
      6,
    );
    expect(RuangChord.newline.shift, isTrue);
    expect(RuangChord.switchApp.alt, isTrue);
  });
  testWidgets(
    'A1 A2 handle and shortcuts never click or resize the remote surface',
    (t) async {
      final events = <Object>[];
      final remote = GlobalKey();
      final handle = find.byIcon(Icons.chevron_left);
      for (final size in [
        const Size(1210, 834),
        const Size(834, 1210),
        const Size(380, 182),
      ]) {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    key: remote,
                    onTap: () => events.add('pc'),
                    behavior: HitTestBehavior.opaque,
                  ),
                  RuangEdge(
                    key: ValueKey(size),
                    onAction: events.add,
                    onChord: events.add,
                    canType: true,
                    keyboard: false,
                    favorites: RuangChord.parse(''),
                    hasApps: true,
                    canReturn: true,
                    pair: true,
                    onPosition: events.add,
                  ),
                ],
              ),
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await t.tap(handle);
          await t.pump();
          expect(t.getSize(find.byKey(remote)), size);
          await t.tap(find.byIcon(Icons.close_rounded));
          await t.pump();
        }
        expect(events, isEmpty);
        await t.longPress(handle);
        await t.pump();
        expect(events.removeLast(), RuangAction.keyboard);
        await t.tap(handle);
        await t.pump();
        if (size.width > 800) {
          await t.tap(find.byIcon(Icons.push_pin_outlined));
          await t.pump();
          await t.tap(find.text('Esc'));
          await t.pump();
          expect(events.removeLast(), RuangChord.esc);
          expect(find.text('Esc'), findsOneWidget);
        }
        await t.tap(find.byIcon(Icons.more_horiz_rounded));
        await t.pump();
        expect(find.byIcon(Icons.logout_rounded), findsOneWidget);
        await t.tap(find.byIcon(Icons.close_rounded));
        await t.pump();
        await t.drag(handle, Offset(-size.width * .75, -32));
        await t.pump();
        expect(events.removeLast().toString(), startsWith('L,'));
        await t.tapAt(size.center(Offset.zero));
        await t.pump();
        expect(events.removeLast(), 'pc');
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('A1 read-only can still exit with no keyboard shortcut', (
    t,
  ) async {
    final events = <Object>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RuangEdge(
            onAction: events.add,
            onChord: events.add,
            canType: false,
            keyboard: false,
            favorites: RuangChord.parse(''),
          ),
        ),
      ),
    );
    await t.tap(find.byIcon(Icons.chevron_left));
    await t.pump();
    await t.tap(find.text('Esc'));
    await t.pump();
    expect(events, isEmpty);
    await t.tap(find.byIcon(Icons.more_horiz_rounded));
    await t.pump();
    await t.tap(find.byIcon(Icons.logout_rounded));
    await t.pump();
    expect(events, [RuangAction.disconnect]);
    await t.pumpWidget(const SizedBox.shrink());
  });
  test(
    'B3 the active line is visible without changing an already visible offset',
    () {
      const monitor = Rect.fromLTWH(-1440, -1121, 1440, 2560);
      const area = Size(700, 430);
      const offset = Offset(-120, -200);
      const visible = Rect.fromLTWH(-1200, -820, 2, 20);
      expect(ruangRevealOffset(area, monitor, visible, 1, offset), offset);
      const hidden = Rect.fromLTWH(-1200, -121, 2, 20);
      final pos = ruangRevealOffset(area, monitor, hidden, 1, offset);
      expect(pos, const Offset(-120, -602));
      expect(ruangRevealOffset(area, monitor, hidden, 1, pos), pos);
    },
  );
  test('C3 use the largest overlap, skip the holes in a staggered desktop', () {
    const screens = [
      Rect.fromLTWH(0, 0, 2560, 1440),
      Rect.fromLTWH(-1440, -1121, 1440, 2560),
    ];
    expect(
      ruangDisplayFor(const Rect.fromLTWH(100, -500, 400, 200), screens),
      isNull,
    );
    expect(ruangDisplayFor(const Rect.fromLTWH(-700, 0, 800, 450), screens), 1);
    expect(ruangDisplayFor(const Rect.fromLTWH(-10, 0, 800, 450), screens), 0);
  });
  test(
    'D1 insertion stays opt-in, bounded and never retries after disconnect',
    () async {
      final sent = <String>[];
      var caps = 67;
      final link = RuangLink(
        allowed: () => true,
        capabilities: () => caps,
        send: (m) async {
          sent.add(m);
        },
      );
      addTearDown(link.dispose);
      expect(await link.request('insert', {'text': 'a'}), isNull);
      caps = 75;
      expect(await link.request('insert', {'text': 'é' * 35000}), isNull);
      expect(sent, isEmpty);
      final pending = link.request('insert', {
        'text': 'é' * 1000,
        'field': 'F',
        'token': 'W',
      });
      final v = jsonDecode(sent.single)['v'];
      link.invalidate();
      link.accept(jsonEncode({'id': v['id'], 'op': 'insert', 'ok': true}));
      expect(await pending, isNull);
      expect(sent, hasLength(1));
    },
  );
}
