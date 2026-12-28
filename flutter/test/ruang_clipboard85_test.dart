import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_materials.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
  const selection = 'Ruang 😃\nSelected on PC';
  const ticket = '405493fd-d69b-463c-bd47-f45d03bf2f87';
  const channel = MethodChannel('ruang/ipad');
  late RuangMaterials materials;
  late RuangLink link;
  late BuildContext home;
  late bool allowed;
  late int caps, reads;
  late List<String> requests, inserted;
  late List<Object> writes;
  late List<Uint8List> staged;

  Future<void> setup(WidgetTester t,
      {bool image = false, String? problem, String text = selection}) async {
    caps = 512 | 256;
    allowed = true;
    reads = 0;
    requests = [];
    writes = [];
    staged = [];
    inserted = [];
    final bytes = image ? png : utf8.encode(text);
    link = RuangLink(
        allowed: () => true,
        capabilities: () => caps,
        send: (raw) async {
          final packet = jsonDecode(raw)['v'];
          final op = packet['op'];
          requests.add(op);
          final reply = {'op': op, 'id': packet['id'], 'ok': true};
          if (op == 'copy') {
            reply.addAll({
              'kind': image ? 'png' : 'text',
              'size': problem == 'oversize' ? 8388609 : bytes.length,
              'ticket': ticket,
            });
          } else if (op == 'readcopy' && packet['ticket'] == ticket) {
            final i = packet['index'] as int;
            final end = ((i + 1) * 12000).clamp(0, bytes.length);
            reply.addAll({
              'index': problem == 'mismatch' ? i + 1 : i,
              'data': base64Encode(bytes.sublist(i * 12000, end)),
            });
            if (problem == 'disconnect') link.invalidate();
          }
          link.accept(jsonEncode(reply));
        });
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add(call.arguments['text']);
      }
      if (call.method == 'Clipboard.getData') return {'text': 'iPad text'};
      return null;
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'copyPng') writes.add(call.arguments);
      return true;
    });
    materials = RuangMaterials(
      peerId: 'demo',
      clipboardLink: link,
      canInsert: () => allowed,
      canReadClipboard: () => allowed,
      canStageImage: () => allowed,
      stageImage: (data) {
        staged.add(data);
        return true;
      },
      readClipboardImage: (_) {
        reads++;
        return image ? png : null;
      },
      insert: (text) async {
        inserted.add(text);
        return true;
      },
      frame: () => null,
      canCapture: () => false,
      canTransfer: () => false,
    );
    addTearDown(() {
      materials.dispose();
      link.dispose();
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(channel, null);
    });
    await t.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      home = context;
      return const Scaffold();
    })));
  }

  Future<void> preview(WidgetTester t) async {
    await t.pump();
    // Test the labelled, decoded pixel widget directly. Older Flutter
    // versions can merge this label into the surrounding dialog node.
    final image = find.descendant(
      of: find.byWidgetPredicate((w) => w is Semantics &&
          w.properties.label == 'Image preview' && w.properties.image == true),
      matching: find.byWidgetPredicate((w) => w is RawImage && w.image != null),
    );
    for (var i = 0; i < 150 && image.evaluate().isEmpty; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(image, findsOneWidget,
        reason: t.widgetList<Text>(find.byType(Text)).map((w) => w.data).join(' / '));
    final frame = t.widget<RawImage>(image).image!;
    expect([frame.width, frame.height], [1, 1]);
    expect(writes, isEmpty);
    expect(staged, isEmpty);
    expect(inserted, isEmpty);
  }

  testWidgets('85 PC text is previewed before one explicit iPad write',
      (t) async {
    await setup(t);
    expect(requests, isEmpty);
    unawaited(materials.showCopy(home));
    await t.pumpAndSettle();
    expect(find.text(selection), findsOneWidget);
    expect(writes, isEmpty);
    await t.tap(find.text('Copy to iPad'));
    await t.pumpAndSettle();
    expect(writes, [selection]);
    expect(reads, 0);
    expect(inserted, isEmpty);
    expect(requests, ['copy', 'readcopy']);
    expect(find.text('Copied to iPad.'), findsOneWidget);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
  });

  testWidgets('85 ordered batches preserve UTF-8 at the chunk boundary',
      (t) async {
    final text = '${'x' * 11999}😃${'y' * 24000}';
    await setup(t, text: text);
    unawaited(materials.showCopy(home));
    await t.pumpAndSettle();
    expect(requests.where((op) => op == 'readcopy'), hasLength(4));
    await t.tap(find.text('Copy to iPad'));
    await t.pumpAndSettle();
    expect(writes, [text]);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
  });

  for (final problem in ['oversize', 'mismatch', 'disconnect', 'revoked']) {
    testWidgets('85 $problem leaves both clipboards alone', (t) async {
      await setup(t, problem: problem);
      unawaited(materials.showCopy(home));
      await t.pumpAndSettle();
      if (problem == 'revoked') {
        allowed = false;
        await t.tap(find.text('Copy to iPad'));
        await t.pumpAndSettle();
      }
      expect(find.text('Copy to iPad'), findsNothing);
      expect(writes, isEmpty);
      expect(inserted, isEmpty);
      expect(reads, 0);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
    });
  }

  testWidgets('85 older PC and denied clipboard make no requests', (t) async {
    await setup(t);
    caps = 459;
    await materials.showCopy(home);
    caps |= 512;
    allowed = false;
    await materials.showCopy(home);
    expect(requests, isEmpty);
    expect(writes, isEmpty);
  });

  testWidgets('85 PC image reaches copyPng only on confirmation', (t) async {
    await setup(t, image: true);
    unawaited(materials.showCopy(home));
    await preview(t);
    await t.tap(find.text('Copy to iPad'));
    await t.pumpAndSettle();
    expect(writes.single, orderedEquals(png));
    expect(reads, 0);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
  });

  testWidgets('85 image from iPad is only staged, pending a fresh target',
      (t) async {
    await setup(t, image: true);
    expect(reads, 0);
    unawaited(materials.showPaste(home));
    await preview(t);
    expect(reads, 1);
    await t.tap(find.text('Paste on PC…'));
    await t.pumpAndSettle();
    expect(staged.single, orderedEquals(png));
    expect(materials.active, isFalse);
    expect(requests, isEmpty);
    expect(inserted, isEmpty);
  });

  testWidgets('85 permission revoked after iPad preview prevents staging',
      (t) async {
    await setup(t, image: true);
    unawaited(materials.showPaste(home));
    await preview(t);
    allowed = false;
    await t.tap(find.text('Paste on PC…'));
    await t.pumpAndSettle();
    expect(staged, isEmpty);
    expect(requests, isEmpty);
    expect(inserted, isEmpty);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
  });

  testWidgets('85 iPad text inserts exactly once without an Enter key',
      (t) async {
    await setup(t);
    unawaited(materials.showPaste(home));
    await t.pumpAndSettle();
    expect(find.text('iPad text'), findsOneWidget);
    expect(inserted, isEmpty);
    await t.tap(find.text('Insert'));
    await t.pumpAndSettle();
    expect(inserted, ['iPad text']);
    expect(requests, isEmpty);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
  });
}
