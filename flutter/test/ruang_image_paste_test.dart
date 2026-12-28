import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_image_paste.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late RuangLink link;
  late RuangImagePaste image;
  late List<RuangReply> requests;
  late int caps;
  late bool allowed;
  late void Function(RuangReply) handle;
  final field = RuangField({
    'state': 'editable',
    'token': '6d594bf6-5cd6-4c58-bd23-29c9490e1070',
    'field': '405493fd-d69b-463c-bd47-f45d03bf2f87',
  });
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  bool current() => true;

  void reply(RuangReply data, {int? index, bool? ok}) {
    link.accept(
      jsonEncode({
        'op': data['op'],
        'id': data['id'],
        'ok': ok ?? true,
        if (data['op'] == 'image') 'index': index ?? data['index'],
        if (data['op'] == 'imagepaste') 'pasted': data.containsKey('field'),
      }),
    );
  }

  setUp(() {
    requests = [];
    caps = 459;
    allowed = true;
    handle = reply;
    link = RuangLink(
      allowed: () => true,
      capabilities: () => caps,
      send: (raw) async {
        expect(utf8.encode(raw).length, lessThanOrEqualTo(65600));
        final packet = jsonDecode(raw);
        expect(packet['k'], 'ruang-v1');
        final data = packet['v'] as RuangReply;
        requests.add(data);
        handle(data);
      },
    );
    image = RuangImagePaste(link, allowed: () => allowed);
    addTearDown(() {
      image.dispose();
      link.dispose();
    });
  });

  test(
    '84 reviewed bytes arrive in order before one field-bound commit',
    () async {
      final buffer = Uint8List.fromList(List.generate(180001, (i) => i % 255));
      expect(image.stage(buffer), isTrue);
      expect(requests, isEmpty);
      final sending = image.send(
        current: current,
        field: field,
        recheck: (f) async => identical(f, field),
      );
      expect(image.busy, isTrue);
      expect(image.stage(png), isFalse);
      expect(await image.send(current: current), ImageDelivery.cancelled);
      expect(await sending, ImageDelivery.pasted);
      expect(image.hasImage, isFalse);
      expect(requests.map((r) => r['op']), [
        ...List.filled(5, 'image'),
        'imagepaste',
      ]);
      expect(requests.map((r) => r['upload']).toSet(), hasLength(1));
      final chunks = requests.take(5);
      expect(chunks.map((r) => r['index']), [0, 1, 2, 3, 4]);
      expect(chunks.every((r) => r['size'] == buffer.length), isTrue);
      expect(
        chunks.expand((r) => base64Decode(r['data'])),
        orderedEquals(buffer),
      );
      expect(requests.last['field'], field.field);
      expect(requests.last['token'], field.token);
      expect(await image.send(current: current), ImageDelivery.cancelled);
      expect(requests, hasLength(6));
    },
  );

  test('84 copying alone issues no field, keystroke or text', () async {
    expect(image.stage(png), isTrue);
    expect(await image.send(current: current), ImageDelivery.copied);
    expect(requests, hasLength(2));
    expect(base64Decode(requests.first['data']), png);
    expect(requests.last.keys, unorderedEquals(['upload', 'op', 'id']));
  });

  test(
    '84 Windows 81, oversize and clipboard denial fail before upload',
    () async {
      caps = 203;
      expect(image.stage(png), isFalse);
      caps = 459;
      expect(image.stage(Uint8List(RuangImagePaste.maxBytes + 1)), isFalse);
      expect(image.stage(png), isTrue);
      allowed = false;
      expect(await image.send(current: current), ImageDelivery.cancelled);
      expect(requests, isEmpty);
    },
  );

  test('84 no paste to protected, keyboard-only, or changed fields', () async {
    image.stage(png);
    for (final f in [
      RuangField({'state': 'protected'}),
      RuangField({'state': 'editable', 'keyboardOnly': true}),
      field,
    ]) {
      expect(
        await image.send(
          current: current,
          field: f,
          recheck: (target) async => false,
        ),
        ImageDelivery.refocus,
      );
    }
    expect(requests, isEmpty);
    expect(image.hasImage, isTrue);
  });

  test('84 bad chunk acknowledgement prevents any clipboard action', () async {
    image.stage(png);
    handle = (r) => reply(r, index: 4);
    expect(await image.send(current: current), ImageDelivery.interrupted);
    expect(requests.single['op'], 'image');
    expect(image.hasImage, isTrue);
  });

  for (final reason in ['cancel', 'epoch', 'permission', 'display']) {
    test('84 $reason stops the upload before commit', () async {
      image.stage(Uint8List(140000));
      var sameDisplay = true;
      handle = (r) {
        if (r['index'] == 0) {
          if (reason == 'cancel') image.clear();
          if (reason == 'epoch') link.invalidate();
          if (reason == 'permission') allowed = false;
          if (reason == 'display') sameDisplay = false;
        }
        reply(r);
      };
      expect(
        await image.send(current: () => sameDisplay),
        ImageDelivery.cancelled,
      );
      expect(requests.every((r) => r['op'] == 'image'), isTrue);
      expect(requests.length, lessThanOrEqualTo(3));
      expect(image.hasImage, isFalse);
    });
  }

  test('84 a lost final confirmation never replays a paste', () async {
    image.stage(png);
    handle = (r) => reply(r, ok: r['op'] == 'image');
    expect(
      await image.send(
        current: current,
        field: field,
        recheck: (_) async => true,
      ),
      ImageDelivery.unknown,
    );
    expect(image.hasImage, isFalse);
    expect(requests, hasLength(2));
  });

  testWidgets('84 staged crop expires without writing either clipboard', (
    t,
  ) async {
    image.stage(png);
    await t.pump(const Duration(minutes: 3));
    expect(image.hasImage, isFalse);
    expect(requests, isEmpty);
  });

  testWidgets('84 compact strip separates copy and verified paste', (t) async {
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.binding.setSurfaceSize(const Size(320, 500));
    image.stage(png);
    var copies = 0, pastes = 0;
    Widget screen(bool verified) => MaterialApp(
      home: Center(
        child: RuangImageStrip(
          image: image,
          verified: verified,
          onCopy: () => copies++,
          onPaste: () => pastes++,
        ),
      ),
    );
    await t.pumpWidget(screen(false));
    expect(find.text('Paste image'), findsNothing);
    await t.tap(find.text('Copy to PC'));
    await t.pumpWidget(screen(true));
    await t.tap(find.text('Paste image'));
    await t.pump();
    expect([copies, pastes], [1, 1]);
    await t.tap(find.byTooltip('Discard crop'));
    await t.pump();
    expect(image.hasImage, isFalse);
    expect(t.takeException(), isNull);
  });
}
