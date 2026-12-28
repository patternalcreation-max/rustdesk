import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_pasteboard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('ruang/ipad');

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('reads PNG bytes from Runner, with a separate no-image response',
      () async {
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    Uint8List? response = png;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readClipboardPng');
      return response;
    });
    expect(await readRuangClipboardPng(png.length), png);
    await expectLater(
        readRuangClipboardPng(png.length - 1), throwsFormatException);
    response = null;
    expect(await readRuangClipboardPng(png.length), isNull);
  });

  test('access denied cannot be mistaken for a text-only clipboard', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'clipboard_unavailable');
    });
    await expectLater(
        readRuangClipboardPng(1024), throwsA(isA<PlatformException>()));
  });

  test('sends UTF-8 to the local-only method and respects refusal', () async {
    const text = 'Ruang 📝\nCoba';
    var allowed = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'copyLocalText');
      expect(utf8.decode(call.arguments as Uint8List), text);
      return allowed;
    });
    expect(await copyRuangLocalText(utf8.encode(text)), isTrue);
    allowed = false;
    expect(await copyRuangLocalText(utf8.encode(text)), isFalse);
  });
}
