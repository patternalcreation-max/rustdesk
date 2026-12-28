import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _clipboard = MethodChannel('ruang/ipad');

Future<Uint8List?> readRuangClipboardPng(int maxBytes) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return null;
  // Only a missing image permits the caller to try the text clipboard.
  final png = await _clipboard.invokeMethod<Uint8List>('readClipboardPng');
  if (png != null && (png.isEmpty || png.length > maxBytes)) {
    throw const FormatException('Image unavailable');
  }
  return png;
}

Future<bool> copyRuangLocalText(List<int> utf8) async {
  if (defaultTargetPlatform != TargetPlatform.iOS || utf8.isEmpty) return false;
  return await _clipboard.invokeMethod<bool>('copyLocalText',
          utf8 is Uint8List ? utf8 : Uint8List.fromList(utf8)) ==
      true;
}
