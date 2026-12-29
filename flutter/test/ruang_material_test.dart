import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_materials.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('88 physical crop maps the frame to its signed monitor and rejects gaps',
      () {
    const monitor = Rect.fromLTWH(-1920, -100, 1920, 1080);
    const size = Size(960, 540);
    expect(
        RuangCrop.physical(
            monitor, const Rect.fromLTWH(10, 10, 200, 140), size),
        const Rect.fromLTWH(-1900, -80, 400, 280));
    expect(
        RuangCrop.physical(monitor, const Rect.fromLTWH(-1, 1, 120, 80), size),
        isNull);
    expect(RuangCrop.physical(monitor, Rect.zero, size), isNull);
  });
  late RuangMaterials materials;
  late List<String> sends;
  late bool allowed;
  late BuildContext home;

  Future<void> setup(
    WidgetTester tester, {
    ui.Image? image,
    Object Function()? token,
    bool manual = false,
    VoidCallback? onEdit,
    bool Function(Uint8List)? stageImage,
  }) async {
    sends = [];
    allowed = true;
    materials = RuangMaterials(
      peerId: 'demo',
      onEdit: onEdit,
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
      stageImage: stageImage,
      canStageImage: stageImage == null ? null : () => allowed,
    );
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      home = context;
      return const Scaffold();
    })));
    addTearDown(materials.dispose);
  }

  testWidgets('90 editing counts as activity and a cancelled reconnect retains drafts', (tester) async {
    var edits = 0;
    await setup(tester, onEdit: () => edits++);
    unawaited(materials.showDrafts(home));
    await tester.pumpAndSettle();
    expect(edits, 0);
    await tester.enterText(find.byType(TextField), 'Still typing');
    expect(edits, 1);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    final decision = materials.confirmDiscard(home, composer: true, reconnect: true);
    await tester.pumpAndSettle();
    expect(find.text('Reconnect'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await decision, isFalse);
    expect(materials.hasDrafts, isTrue);
    final retry = materials.confirmDiscard(home, composer: true, reconnect: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(await retry, isTrue);
    expect(sends, isEmpty);
  });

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
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('ruang/ipad');
    final text = '😃"' * 10240;
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': text};
      expect(call.method, isNot('Clipboard.setData'));
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    unawaited(materials.showPaste(home));
    await tester.pumpAndSettle();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'copyLocalText');
      copied = utf8.decode(call.arguments as Uint8List);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(find.textContaining('60 KiB'), findsOneWidget);
    await tester.tap(find.text('Insert'));
    await tester.tap(find.text('Copy to iPad'));
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    debugDefaultTargetPlatformOverride = null;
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

  Future<List<Uint8List>> previewCrop(WidgetTester tester) async {
    final staged = <Uint8List>[];
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawColor(Colors.red, BlendMode.src)
      ..drawRect(const Rect.fromLTWH(100, 50, 200, 100),
          Paint()..color = const Color(0xff00ff00));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(400, 200);
    picture.dispose();
    await setup(tester, image: image, stageImage: (png) {
      staged.add(png);
      return true;
    });
    unawaited(materials.showCapture(home));
    await tester.pumpAndSettle();
    image.dispose();
    expect(find.textContaining('400 × 200'), findsOneWidget);
    expect(find.text('Paste on PC…'), findsNothing);

    final viewport = tester.getRect(find.byWidgetPredicate((w) =>
        w is Listener && w.onPointerMove != null && w.child is CustomPaint));
    final fitted =
        applyBoxFit(BoxFit.contain, const Size(400, 200), viewport.size)
            .destination;
    final half = Offset(fitted.width / 2, fitted.height / 2);
    await tester.dragFrom(viewport.center - half / 2, half);
    await tester.pump();
    expect(find.textContaining('200 × 100'), findsOneWidget);
    await tester.tap(find.text('Preview'));
    // Native rasterization and PNG encoding progress outside the fake clock.
    final preview = find.textContaining('Preview PNG');
    for (var i = 0; i < 200 && preview.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(preview, findsOneWidget);
    expect(find.text('Paste on PC…'), findsOneWidget);
    expect(staged, isEmpty);
    return staged;
  }

  testWidgets(
      '88 markup keeps pixels private until confirmed and flattens the selected cover',
      (tester) async {
    final staged = await previewCrop(tester);
    await tester.tap(find.text('Mark up'));
    await tester.pumpAndSettle();
    expect(find.text('Paste on PC…'), findsNothing);
    await tester.tap(find.byTooltip('Solid cover'));
    await tester.pump();
    final box = tester.getRect(find.byKey(const ValueKey('ruang-snip-ink')));
    await tester.dragFrom(
        box.center - const Offset(42, 32), const Offset(84, 64));
    await tester.pump();
    expect(staged, isEmpty);
    await tester.tap(find.byTooltip('Undo mark'));
    await tester.pump();
    await tester.tap(find.byTooltip('Redo mark'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    for (var n = 0;
        n < 200 && find.text('Paste on PC…').evaluate().isEmpty;
        n++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(staged, isEmpty);
    await tester.tap(find.text('Paste on PC…'));
    await tester.pumpAndSettle();
    expect(staged, hasLength(1));
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(staged.single);
      final crop = (await codec.getNextFrame()).image;
      try {
        expect([crop.width, crop.height], [200, 100]);
        final pixels = (await crop.toByteData())!;
        expect(pixels.getUint32(0), 0x00ff00ff);
        expect(pixels.getUint32(4 * (50 * 200 + 100)), 0x000000ff);
      } finally {
        crop.dispose();
        codec.dispose();
      }
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('88 cancelling markup preserves the original crop',
      (tester) async {
    final staged = await previewCrop(tester);
    await tester.tap(find.text('Mark up'));
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byKey(const ValueKey('ruang-snip-ink')));
    await tester.dragFrom(
        box.center - const Offset(60, 0), const Offset(120, 0));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste on PC…'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(staged.single);
      final crop = (await codec.getNextFrame()).image;
      try {
        final pixels = (await crop.toByteData())!;
        expect(pixels.getUint32(4 * (50 * 200 + 100)), 0x00ff00ff);
      } finally {
        crop.dispose();
        codec.dispose();
      }
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('D3 Paste on PC stages only the previewed crop and closes',
      (tester) async {
    final staged = await previewCrop(tester);
    await tester.tap(find.text('Paste on PC…'));
    await tester.pumpAndSettle();
    expect(materials.active, isFalse);
    expect(find.byType(Dialog), findsNothing);
    expect(sends, isEmpty);
    expect(staged, hasLength(1));
    expect(staged.single.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(staged.single);
      final crop = (await codec.getNextFrame()).image;
      try {
        expect([crop.width, crop.height], [200, 100]);
        final bytes = await crop.toByteData();
        expect(bytes!.getUint32(0), 0x00ff00ff);
        expect(bytes.getUint32(bytes.lengthInBytes - 4), 0x00ff00ff);
      } finally {
        crop.dispose();
        codec.dispose();
      }
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('D3 Paste on PC rechecks permission after preview',
      (tester) async {
    final staged = await previewCrop(tester);
    allowed = false;
    await tester.tap(find.text('Paste on PC…'));
    await tester.pumpAndSettle();
    expect(staged, isEmpty);
    expect(sends, isEmpty);
    expect(find.text('Check PC clipboard permission.'), findsOneWidget);
    expect(find.text('Paste on PC…'), findsNothing);
    materials.stop();
    await tester.pumpAndSettle();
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
