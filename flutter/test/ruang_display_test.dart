import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const monitor = AdaptiveMonitor(
    index: 0,
    count: 1,
    current: (width: 2560, height: 1440),
    virtual: false,
    modes: [
      (width: 2560, height: 1440),
      (width: 1280, height: 960),
      (width: 1024, height: 768),
    ],
  );

  final requests = <DisplayMode>[];
  late AdaptiveDisplay controller;
  var closed = false;
  setUp(() {
    requests.clear();
    closed = false;
    controller = AdaptiveDisplay(
      monitor: () => monitor,
      project: (_) {},
      request: (_, mode) async => requests.add(mode),
    )..observe(const Size(1280, 960), keyboard: false);
  });
  tearDown(() => controller.dispose());

  Widget dialog() => MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS, useMaterial3: false),
        home: Dialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: AdaptiveDisplayOptions(
            controller: controller,
            monitor: monitor,
            ios: true,
            close: () => closed = true,
          ),
        ),
      );

  testWidgets('iPad previews centered Windows pixels before applying',
      (tester) async {
    await tester.pumpWidget(dialog());
    await tester.tap(find.text('Ruang workspace'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2089 × 1440'), findsOneWidget);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    controller.observe(const Size(960, 1280), keyboard: false);
    await tester.binding.setSurfaceSize(const Size(834, 1200));
    await tester.pumpAndSettle();
    expect(find.textContaining('993 × 1440'), findsOneWidget);
    await tester.tap(find.text('13″'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Portrait'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1080 × 1440'), findsOneWidget);
    expect(controller.mode, FitMode.off);
    await tester.tap(find.text('Apply'));
    expect(closed, isTrue);
    expect(controller.mode, FitMode.center);
    expect(controller.inches, 13);
    expect(controller.portrait, isTrue);
    expect(requests, isEmpty);
  });

  testWidgets('narrow window previews adaptive resolution and can cancel',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 460));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(dialog());
    Future<void> tap(String text) async {
      final item = find.text(text);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Adaptive resolution');
    await tap('125%');
    expect(find.textContaining('1024 × 768'), findsOneWidget);
    await tap('Cancel');
    expect(closed, isTrue);
    expect(controller.mode, FitMode.off);
    expect(requests, isEmpty);
  });
}
