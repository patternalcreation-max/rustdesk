import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_hbb/desktop/widgets/ruang_desktop_home.dart';

void main() {
  late TextEditingController controller;
  late FocusNode focusNode;

  setUp(() {
    controller = TextEditingController();
    focusNode = FocusNode();
  });

  tearDown(() {
    controller.dispose();
    focusNode.dispose();
  });

  Widget shell({
    List<RuangDesktopPeer> peers = const [],
    ValueChanged<String>? onConnect,
    ValueChanged<RuangDesktopPeer>? onPeerSelected,
  }) {
    return MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: RuangDesktopHome(
        controller: controller,
        focusNode: focusNode,
        peers: peers,
        onConnect: onConnect ?? (_) {},
        onPeerSelected: onPeerSelected,
        onRefreshPeers: () {},
        onSettings: () {},
        localId: '123 456 789',
        oneTimePassword: '123456',
        buildLabel: 'Build 92',
      ),
    );
  }

  testWidgets('connect stays disabled until a target is entered',
      (tester) async {
    await tester.pumpWidget(shell());

    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('ruang-desktop-connect')),
    );
    expect(button.onPressed, isNull);

    await tester.enterText(
        find.byKey(const ValueKey('ruang-desktop-connect-field')),
        ' 987654321 ');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('ruang-desktop-connect')),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('connect submits a trimmed target from the button',
      (tester) async {
    final submitted = <String>[];
    await tester.pumpWidget(shell(onConnect: submitted.add));
    await tester.enterText(
        find.byKey(const ValueKey('ruang-desktop-connect-field')),
        ' 987654321 ');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ruang-desktop-connect')));
    expect(submitted, ['987654321']);
  });

  testWidgets('recent peer tile invokes the injected selection callback',
      (tester) async {
    final peer = const RuangDesktopPeer(
      id: 'pc-1',
      title: 'Studio PC',
      subtitle: '192.168.1.20',
      online: true,
      favorite: true,
    );
    RuangDesktopPeer? selected;
    await tester.pumpWidget(
      shell(peers: [peer], onPeerSelected: (value) => selected = value),
    );

    expect(find.text('Studio PC'), findsOneWidget);
    expect(find.text('1 saved device'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('ruang-desktop-peer-pc-1')),
    );
    await tester.tap(find.byKey(const ValueKey('ruang-desktop-peer-pc-1')));
    expect(selected, same(peer));
  });

  testWidgets('settings action stays in the injected callback boundary',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: RuangDesktopHome(
          controller: controller,
          onConnect: (_) {},
          onSettings: () => opened = true,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('ruang-desktop-settings')));
    expect(opened, isTrue);
  });

  testWidgets('empty recent state is explicit and accessible', (tester) async {
    await tester.pumpWidget(shell());

    expect(find.byKey(const ValueKey('ruang-desktop-empty-recent')),
        findsOneWidget);
    expect(find.text('No recent devices'), findsOneWidget);
    expect(find.text('Connect once and it will stay here.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('existing peer content can be mounted inside the new shell',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: RuangDesktopHome(
          controller: controller,
          onConnect: (_) {},
          recentContent: const ColoredBox(
            key: ValueKey('injected-peer-content'),
            color: Colors.transparent,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('ruang-desktop-recent-content')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('injected-peer-content')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide layout keeps connect and recent cards side by side',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());

    final connect = tester.getRect(find.text('Connect to a PC'));
    final recent = tester.getRect(find.text('Recent devices'));
    expect(connect.left, lessThan(recent.left));
    expect(connect.top, closeTo(recent.top, 24));
    expect(tester.takeException(), isNull);
  });
}
