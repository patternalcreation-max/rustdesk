import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'ruang_dock.dart' show dockLabel;
import 'ruang_link.dart';

enum ImageDelivery { pasted, copied, refocus, interrupted, unknown, cancelled }

/// One reviewed screenshot in RAM, scoped to this session. Uploading chunks
/// never touches the clipboard. Only the last, single-use request can do so.
class RuangImagePaste extends ChangeNotifier {
  RuangImagePaste(this.link, {required this.allowed});
  final RuangLink link;
  final bool Function() allowed;
  static const maxBytes = 8 * 1024 * 1024;
  static const _chunk = 45000;
  Uint8List? _png;
  Timer? _expiry;
  int _version = 0;
  bool _disposed = false;
  bool busy = false;
  bool committing = false;
  double progress = 0;

  bool get hasImage => _png != null;
  bool get available => !_disposed && link.supports(256) && allowed();

  bool stage(Uint8List png) {
    if (busy || !available || png.isEmpty || png.length > maxBytes)
      return false;
    _version++;
    _png = png;
    _armExpiry();
    notifyListeners();
    return true;
  }

  void _armExpiry() {
    _expiry?.cancel();
    _expiry = Timer(const Duration(minutes: 3), clear);
  }

  void clear() {
    if (!hasImage) return;
    _version++;
    _expiry?.cancel();
    _png = null;
    busy = committing = false;
    progress = 0;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    clear();
    super.dispose();
  }

  Future<ImageDelivery> send({
    required bool Function() current,
    RuangField? field,
    Future<bool> Function(RuangField)? recheck,
  }) async {
    final png = _png;
    if (png == null || busy || !available || !current()) {
      return ImageDelivery.cancelled;
    }
    if (field != null && (!field.verified || recheck == null)) {
      return ImageDelivery.refocus;
    }
    final version = _version, epoch = link.epoch;
    bool live() =>
        version == _version && epoch == link.epoch && available && current();
    busy = true;
    _expiry?.cancel();
    notifyListeners();
    try {
      if (field != null && !await recheck!(field)) {
        return live() ? ImageDelivery.refocus : ImageDelivery.cancelled;
      }
      final upload = const Uuid().v4();
      final size = png.length;
      final count = (size + _chunk - 1) ~/ _chunk;
      for (var start = 0; start < count; start += 3) {
        if (!live()) return ImageDelivery.cancelled;
        final batch = <Future<RuangReply?>>[];
        for (var i = start; i < start + 3 && i < count; i++) {
          final part = Uint8List.sublistView(
            png,
            i * _chunk,
            i + 1 == count ? size : (i + 1) * _chunk,
          );
          batch.add(
            link.request('image', {
              'upload': upload,
              'index': i,
              'size': size,
              'data': base64Encode(part),
            }),
          );
        }
        final replies = await Future.wait(batch);
        if (!live()) return ImageDelivery.cancelled;
        for (var j = 0; j < replies.length; j++) {
          if (replies[j]?['index'] != start + j)
            return ImageDelivery.interrupted;
        }
        progress = (start + batch.length) / count;
        notifyListeners();
      }
      if (!live()) return ImageDelivery.cancelled;
      committing = true;
      notifyListeners();
      if (!live()) return ImageDelivery.cancelled;
      final reply = await link.request('imagepaste', {
        'upload': upload,
        if (field != null) 'token': field.token,
        if (field != null) 'field': field.field,
      });
      if (!live()) return ImageDelivery.cancelled;
      if (reply?['pasted'] != (field != null)) return ImageDelivery.unknown;
      return field == null ? ImageDelivery.copied : ImageDelivery.pasted;
    } catch (_) {
      return committing ? ImageDelivery.unknown : ImageDelivery.interrupted;
    } finally {
      if (version == _version) {
        // A lost final ACK cannot be distinguished from a completed paste.
        // Never leave an ambiguous action queued for automatic replay.
        if (committing || !live()) {
          clear();
        } else {
          busy = false;
          progress = 0;
          _armExpiry();
          notifyListeners();
        }
      }
    }
  }
}

class RuangImageStrip extends StatelessWidget {
  const RuangImageStrip({
    super.key,
    required this.image,
    required this.verified,
    required this.onCopy,
    required this.onPaste,
  });

  final RuangImagePaste image;
  final bool verified;
  final VoidCallback onCopy, onPaste;

  @override
  Widget build(BuildContext context) {
    final l = dockLabel;
    const accent = Color(0xffc7c4ff);
    final copy = l('Copy to PC', 'Salin ke PC');
    final paste = l('Paste image', 'Tempel gambar');
    return TextFieldTapRegion(
      child: Material(
        elevation: 5,
        color: const Color(0xff191c26),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.crop_rounded, color: accent, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: image.busy
                    ? SizedBox(
                        width: 240,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              image.committing
                                  ? l('Checking the PC…', 'Memeriksa PC…')
                                  : '${(image.progress * 100).floor()}%',
                              style: const TextStyle(color: Colors.white),
                            ),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                              color: accent,
                              value: image.committing ? null : image.progress,
                            ),
                          ],
                        ),
                      )
                    : Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        children: [
                          if (!verified)
                            Text(
                              l('Tap a text field', 'Ketuk kolom tujuan'),
                              style: const TextStyle(color: Colors.white),
                            ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: accent,
                              minimumSize: const Size(44, 44),
                            ),
                            onPressed: onCopy,
                            child: Text(copy),
                          ),
                          if (verified)
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: const Color(0xff171920),
                                minimumSize: const Size(44, 44),
                              ),
                              onPressed: onPaste,
                              child: Text(paste),
                            ),
                        ],
                      ),
              ),
              if (!image.committing)
                IconButton(
                  tooltip: l('Discard crop', 'Batalkan cuplikan'),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  onPressed: image.clear,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
