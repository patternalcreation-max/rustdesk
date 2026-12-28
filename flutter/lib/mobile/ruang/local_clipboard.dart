import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// An older Windows host can still emit unsolicited text before its first
/// image. Only user-directed ticket reads may populate a Ruang iPad clipboard.
bool ruangPassiveClipboard(bool ios, String platform) =>
    !ios || (platform.isNotEmpty && platform != 'Windows');

class RuangIOSBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() =>
      RuangClipboardMessenger(super.createBinaryMessenger());
}

/// Covers Flutter's built-in Cut, Copy, hardware shortcuts and accessibility
/// actions, including text menus which bypass widget-level Actions overrides.
/// Pass every unrelated platform request straight to the standard messenger.
class RuangClipboardMessenger implements BinaryMessenger {
  RuangClipboardMessenger(this.delegate);
  final BinaryMessenger delegate;
  static bool active = false;
  static const codec = JSONMethodCodec();

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (active && channel == 'flutter/platform' && message != null) {
      final call = codec.decodeMethodCall(message);
      if (call.method == 'Clipboard.setData') {
        final text = call.arguments['text'];
        return _write(text is String ? text : '');
      }
    }
    return delegate.send(channel, message);
  }

  Future<ByteData?> _write(String text) async {
    final local =
        MethodChannel('ruang/ipad', const StandardMethodCodec(), delegate);
    try {
      if (text.isNotEmpty &&
          await local.invokeMethod<bool>('copyLocalText', utf8.encode(text)) ==
              true) {
        return codec.encodeSuccessEnvelope(null);
      }
    } on PlatformException {
      // Never fall back to the universal clipboard on a failed local copy.
    } on MissingPluginException {
      // The local channel is unavailable before the scene connects.
    }
    return codec.encodeErrorEnvelope(code: 'local_clipboard_unavailable');
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      delegate.setMessageHandler(channel, handler);
  @override
  Future<void> handlePlatformMessage(String channel, ByteData? data,
          ui.PlatformMessageResponseCallback? callback) =>
      // ignore: deprecated_member_use
      delegate.handlePlatformMessage(channel, data, callback);
}
