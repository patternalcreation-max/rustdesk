import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_materials.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late RuangMaterials materials;
  late List<String> sends;
  late bool allowed;
  late BuildContext home;

  Future<void> setup(WidgetTester tester,
      {ui.Image? image, Object Function()? token, bool manual = false}) async {
    sends = [];
    allowed = true;
    materials = RuangMaterials(
      peerId: 'demo',
      canInsert: () => allowed,
      insert: (text) async {
        sends.add(text);
        return true;
      },
      frame: () => image,
      canCapture: () => true,
      canTransfer: () => false,
      manualTarget: () => manual,
      displayToken: token,
    );
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      home = context;
      return const Scaffold();
    })));
    addTearDown(materials.dispose);
  }

  testWidgets('D1 pergantian_fokus_sebelum_tempel', (tester) async {
    await setup(tester);
    var reads = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        reads++;
        return {'text': 'Uji 😃'};
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    expect(reads, 0);
    unawaited(materials.showPaste(home));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('Uji 😃'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    allowed = false;
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    expect(find.textContaining('Uji 😃'), findsWidgets);
  });

  testWidgets('D1 only five explicitly saved clips survive between panels',
      (tester) async {
    await setup(tester);
    var reads = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        reads++;
        return {'text': 'Snippet $reads'};
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    for (int i = 1; i <= 7; i++) {
      unawaited(materials.showPaste(home));
      await tester.pumpAndSettle();
      if (i < 7) {
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
    }
    await tester.tap(find.byTooltip('Saved text'));
    await tester.pumpAndSettle();
    expect(reads, 7);
    expect(find.text('Snippet 1'), findsNothing);
    expect(find.text('Snippet 7'), findsNothing);
    expect(find.byType(ListTile), findsNWidgets(5));
    materials.stop();
    await tester.pumpAndSettle();
    allowed = false;
    unawaited(materials.showPaste(home));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Saved text'), findsNothing);
    expect(reads, 7);
    expect(sends, isEmpty);
  });

  testWidgets('D2 koneksi_putus_saat_draf', (tester) async {
    await setup(tester);
    unawaited(materials.showDrafts(home));
    await tester.pumpAndSettle();
    for (var i = 1; i <= 3; i++) {
      if (i != 1) {
        await tester.tap(find.byTooltip('New draft'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), 'Draft $i 😃\nnext');
    }
    expect(materials.hasDrafts, isTrue);
    materials.stop();
    await tester.pumpAndSettle();
    expect(materials.active, isFalse);
    expect(find.byType(TextField), findsNothing);
    unawaited(materials.showDrafts(home));
    await tester.pumpAndSettle();
    for (var i = 1; i <= 3; i++) {
      await tester.tap(find.text('$i'));
      await tester.pumpAndSettle();
      expect(find.text('Draft $i 😃\nnext'), findsOneWidget);
    }
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Insert'))
            .onPressed,
        isNull);
    expect(sends, isEmpty);
  });

  testWidgets('D2 insert once without appending Enter', (tester) async {
    await setup(tester);
    unawaited(materials.showDrafts(home));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello 😃');
    await tester.pump();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    expect(sends, ['Hello 😃']);
    expect(find.text('Insert'), findsNothing);
  });

  testWidgets('D1 manual focus needs a separate confirmation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.reset);
    await setup(tester, manual: true);
    unawaited(materials.showDrafts(home));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'one line');
    await tester.pump();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Insert'));
    expect(sends, isEmpty);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    expect(sends, ['one line']);
  });

  testWidgets('D1 escaped UTF-8 limit keeps the original available to copy',
      (tester) async {
    await setup(tester);
    final text = '😃"' * 10240;
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': text};
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    unawaited(materials.showPaste(home));
    await tester.pumpAndSettle();
    expect(find.textContaining('60 KiB'), findsOneWidget);
    await tester.tap(find.text('Insert'));
    await tester.tap(find.text('Copy to iPad'));
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    expect(copied, text);
  });

  testWidgets('D2 narrow window with keyboard and intentional disconnect',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.reset);
    await setup(tester);
    unawaited(materials.showDrafts(home));
    unawaited(materials.showPaste(home));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Keep this draft');
    expect(tester.getBottomRight(find.text('Review')).dy, lessThan(320));
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    final decision = materials.confirmDiscard(home);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await decision, isFalse);
    expect(materials.hasDrafts, isTrue);
    final confirm = materials.confirmDiscard(home);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(await confirm, isTrue);
    expect(sends, isEmpty);
  });

  testWidgets('D3 pilih_200x100_dengan_dock', (tester) async {
    const picture = Rect.fromLTWH(80, 60, 400, 200);
    const box = Rect.fromLTWH(180, 110, 100, 50);
    final pixels = RuangCrop.pixels(picture, box, const Size(800, 400));
    expect(pixels, const Rect.fromLTWH(200, 100, 200, 100));
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(pixels, Paint()..color = Colors.blue);
      final recorded = recorder.endRecording();
      final frame = await recorded.toImage(800, 400);
      recorded.dispose();
      final png = await RuangCrop.png(frame, pixels);
      frame.dispose();
      final codec = await ui.instantiateImageCodec(png);
      final crop = (await codec.getNextFrame()).image;
      expect([crop.width, crop.height], [200, 100]);
      final bytes = await crop.toByteData();
      expect(bytes!.getUint8(3), 255);
      expect(bytes.getUint8(bytes.lengthInBytes - 1), 255);
      crop.dispose();
      codec.dispose();
    });
    expect(tester.takeException(), isNull);
  });

  test('D4 job_done_dari_sesi_lain', () {
    final job = RuangTransferJob('transfer', 7);
    final done = {'name': 'job_done', 'id': '7'};
    expect(job.accepts('desktop', done), isFalse);
    expect(job.accepts('transfer', {...done, 'id': '8'}), isFalse);
    expect(job.accepts('transfer', done), isTrue);
  });

  testWidgets('D4 no picker or connection when file access is denied',
      (tester) async {
    await setup(tester);
    unawaited(materials.showQuickDrop(home));
    await tester.pumpAndSettle();
    expect(find.text('File transfer is unavailable.'), findsOneWidget);
    expect(find.text('Files'), findsNothing);
    expect(materials.transferring, isFalse);
    materials.stop();
    await tester.pumpAndSettle();
    expect(materials.active, isFalse);
    expect(sends, isEmpty);
  });

  testWidgets('D3 stale display invalidates a frozen capture', (tester) async {
    var screen = 1;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.green, BlendMode.src);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(200, 100);
    picture.dispose();
    await setup(tester, image: image, token: () => screen);
    unawaited(materials.showCapture(home));
    await tester.pumpAndSettle();
    image.dispose();
    expect(find.textContaining('200 × 100'), findsOneWidget);
    screen++;
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(materials.active, isFalse);
    expect(find.text('Share'), findsNothing);
  });

  test('D4 rejects invalid Windows names and keeps ordinary files', () {
    for (final name in [
      '..',
      '../x',
      'C:secret',
      'a/b',
      'a\\b',
      'nul.txt',
      'COM1.png',
      'name.',
      'name ',
      'a\n.txt'
    ]) {
      expect(RuangTransferJob.validName(name), isFalse);
    }
    expect(RuangTransferJob.validName('Catatan 😃.zip'), isTrue);
  });
}
