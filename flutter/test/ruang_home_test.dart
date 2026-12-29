import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_hbb/mobile/widgets/ruang_home.dart';
import 'package:flutter_hbb/common/widgets/ruang_brand.dart';

void main() {
  late TextEditingController controller;
  late FocusNode focus;
  late List<String> submitted;
  late bool settingsOpened;

  setUp(() {
    controller = TextEditingController();
    focus = FocusNode();
    submitted = [];
    settingsOpened = false;
  });

  tearDown(() {
    controller.dispose();
    focus.dispose();
  });

  Widget home({
    double scale = 1,
    bool dark = false,
    bool peersEmpty = false,
    Widget peers = const Placeholder(),
  }) {
    void submit() => submitted.add(controller.text);
    return MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RuangHome(
            settingsLabel: 'Pengaturan',
            onSettings: () => settingsOpened = true,
            child: RuangConnection(
              controller: controller,
              onConnect: submit,
              peersEmpty: peersEmpty,
              title: 'Koneksi baru',
              connectLabel: 'Sambungkan',
              field: RuangIdField(
                controller: controller,
                focusNode: focus,
                onChanged: (_) {},
                onConnect: submit,
                hint: 'ID atau alamat IP',
                clearLabel: 'Hapus',
              ),
              peersTitle: const Text('Sesi terkini'),
              peers: peers,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
      '88 branded builds show their actual build number in both layouts',
      (tester) async {
    for (final compact in [true, false]) {
      await tester.pumpWidget(MaterialApp(
          home: Center(
              child: SizedBox(
                  width: compact ? 174 : 260,
                  child: RuangBrand(compact: compact, buildNumber: '88')))));
      expect(find.text('Ruang 2.0'), findsOneWidget);
      expect(find.text('Build 88'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester
        .pumpWidget(const MaterialApp(home: RuangBrand(buildNumber: '')));
    expect(find.textContaining('Build '), findsNothing);
  });

  testWidgets(
      '88 Windows keeps space for the connection form at intermediate widths',
      (tester) async {
    for (final width in [363.0, 505.0, 686.0, 780.0]) {
      await tester.pumpWidget(MaterialApp(
          home: Center(
              child: SizedBox(
                  width: width,
                  child: const RuangDesktopCard(
                      child: SizedBox(
                          key: ValueKey('form'), width: 360, height: 178))))));
      expect(tester.getSize(find.byKey(const ValueKey('form'))).width,
          greaterThanOrEqualTo(358));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Connection keyboard follows iPadOS with a dark app theme',
      (tester) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(home(dark: true));
    await tester.showKeyboard(find.byType(TextField));
    expect(tester.testTextInput.setClientArgs?['keyboardAppearance'],
        'Brightness.light');
  });

  testWidgets('iPad shows the device library beside manual connection',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1194, 834));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(home(dark: true));
    expect(find.text('Ruang 2.0'), findsOneWidget);
    expect(find.byIcon(Icons.devices_rounded), findsOneWidget);
    expect(tester.getRect(find.text('Sesi terkini')).left,
        greaterThan(tester.getRect(find.byType(TextField)).right));
    await tester.enterText(find.byType(TextField), '123456789');
    await tester.pump();
    await tester.tap(find.text('Sambungkan'));
    expect(submitted, ['123 456 789']);
    await tester.tap(find.byTooltip('Hapus'));
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.tap(find.byTooltip('Pengaturan'));
    expect(settingsOpened, isTrue);
  });

  testWidgets('empty library shows a compact setup card and connect action',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1194, 834));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(home(peersEmpty: true));

    expect(find.byKey(const ValueKey('ruang-empty-card')), findsOneWidget);
    expect(find.text('Belum ada sesi tersimpan'), findsOneWidget);
    expect(find.text('Masukkan ID atau alamat IP di atas untuk memulai.'),
        findsOneWidget);
    expect(find.text('Sesi terkini'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);

    final library =
        tester.getRect(find.byKey(const ValueKey('ruang-empty-card')));
    expect(library.height, lessThan(340));
    await tester.enterText(find.byType(TextField), '123456789');
    await tester.pump();
    await tester.tap(find.text('Sambungkan'));
    expect(submitted, ['123 456 789']);
  });

  testWidgets('empty library remains reachable with large text in portrait',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 346));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(home(scale: 2, peersEmpty: true));

    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ruang-empty-card')),
      72,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Belum ada sesi tersimpan').hitTestable(), findsOneWidget);
    expect(find.text('Masukkan ID atau alamat IP di atas untuk memulai.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty library collapses on a narrow landscape surface',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(700, 420));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(home(peersEmpty: true));

    expect(find.byKey(const ValueKey('ruang-empty-card')), findsOneWidget);
    expect(
        tester.getSize(find.byKey(const ValueKey('ruang-empty-card'))).height,
        lessThan(340));
    expect(find.byType(FilledButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty library keeps a fixed-header empty peer body bounded',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1194, 834));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const peerLoader = Column(
      key: ValueKey('peer-loader-stub'),
      children: [
        SizedBox(height: 32),
        Expanded(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.sentiment_very_dissatisfied_rounded, size: 40),
                SizedBox(height: 10),
                Text('No recent devices'),
              ],
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(home(peersEmpty: true, peers: peerLoader));

    expect(find.byKey(const ValueKey('ruang-empty-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('peer-loader-stub')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty library clips a multi-line peer body in the 128px slot',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1194, 834));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final peerPage = Column(
      key: ValueKey('peer-page-multiline'),
      children: [
        SizedBox(height: 32),
        Expanded(
          child: ClipRect(
            child: SingleChildScrollView(
              physics: ClampingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 84),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sentiment_very_dissatisfied_rounded, size: 40),
                      SizedBox(height: 10),
                      Text(
                        'Tidak ada perangkat terbaru.\n'
                        'Sambungkan perangkat untuk mulai.\n'
                        'Coba lagi setelah perangkat tersedia.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(home(peersEmpty: true, peers: peerPage));

    expect(find.byKey(const ValueKey('ruang-empty-card')), findsOneWidget);
    expect(find.textContaining('Tidak ada perangkat terbaru.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty library keeps peer tabs usable for discovery loading',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1194, 834));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var discoveryLoaded = false;
    final peerPageStub = Column(
      key: const ValueKey('peer-page-stub'),
      children: [
        SizedBox(
          height: 32,
          child: TextButton(
            onPressed: () => discoveryLoaded = true,
            child: const Text('Discovered'),
          ),
        ),
        const Expanded(child: Placeholder()),
      ],
    );
    await tester.pumpWidget(home(peersEmpty: true, peers: peerPageStub));

    expect(find.text('Discovered'), findsOneWidget);
    await tester.tap(find.text('Discovered'));
    expect(discoveryLoaded, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Split View supports large text, scrolling and keyboard submission',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 346));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(home(scale: 2));
    await tester.enterText(find.byType(TextField), '192.0.2.1:21118');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();
    expect(submitted, ['192.0.2.1:21118']);
    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(find.text('Sesi terkini'), 72,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('Sesi terkini').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
