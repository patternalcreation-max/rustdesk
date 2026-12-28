import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _Reply = Void Function(Pointer<Uint8>, IntPtr);
typedef _Callback = Pointer<NativeFunction<_Reply>>;

final _clipboard = DynamicLibrary.open(
    '@executable_path/Frameworks/RuangClipboard.framework/RuangClipboard');

/// UIKit runs on the main queue, which can be separate from Flutter's UI
/// isolate. Every native request calls its listener exactly once.
Future<Uint8List?> readRuangClipboardPng(int maxBytes) async {
  if (!Platform.isIOS) return null;
  final read = _clipboard.lookupFunction<Void Function(_Callback),
      void Function(_Callback)>('RuangReadClipboardPng');
  final result = Completer<Uint8List?>();
  final listener =
      NativeCallable<_Reply>.listener((Pointer<Uint8> data, int size) {
    try {
      if (size == 0 && data == nullptr) {
        result.complete(null);
      } else if (size < 1 || size > maxBytes || data == nullptr) {
        result.completeError(const FormatException('Image unavailable'));
      } else {
        result.complete(Uint8List.fromList(data.asTypedList(size)));
      }
    } finally {
      if (data != nullptr) malloc.free(data);
    }
  });
  try {
    read(listener.nativeFunction);
    return await result.future;
  } finally {
    listener.close();
  }
}

Future<bool> copyRuangLocalText(List<int> utf8) async {
  if (!Platform.isIOS || utf8.isEmpty) return false;
  final copy = _clipboard.lookupFunction<
      Void Function(Pointer<Uint8>, IntPtr, _Callback),
      void Function(Pointer<Uint8>, int, _Callback)>('RuangCopyLocalText');
  final result = Completer<bool>();
  final listener = NativeCallable<_Reply>.listener(
      (Pointer<Uint8> _, int status) => result.complete(status == 1));
  try {
    using((arena) {
      final data = arena<Uint8>(utf8.length);
      data.asTypedList(utf8.length).setAll(0, utf8);
      copy(data, utf8.length, listener.nativeFunction);
    });
    return await result.future;
  } finally {
    listener.close();
  }
}
