import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _Call = Pointer<Utf8> Function(Int32, Int32, Int32, Int32, Int32);
typedef _Invoke = Pointer<Utf8> Function(int, int, int, int, int);

// Local-only controls in the same Windows library already loaded by the runner.
class RuangNative {
  final _library = DynamicLibrary.open(
    '${File(Platform.resolvedExecutable).parent.path}\\librustdesk.dll',
  );
  late final _invoke = _library.lookupFunction<_Call, _Invoke>('ruang_desktop');
  late final _release = _library
      .lookupFunction<
        Void Function(Pointer<Utf8>),
        void Function(Pointer<Utf8>)
      >('ruang_desktop_free');

  Object? call(int action, int a, int b, int c, int d) {
    final ptr = _invoke(action, a, b, c, d);
    if (ptr == nullptr) throw StateError('Ruang tidak dapat diakses.');
    try {
      final reply = jsonDecode(ptr.toDartString()) as Map<String, dynamic>;
      if (reply.containsKey('error')) throw Exception(reply['error']);
      return reply['result'];
    } finally {
      _release(ptr);
    }
  }
}
