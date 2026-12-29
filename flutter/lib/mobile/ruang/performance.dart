import 'dart:typed_data';

/// Samples the two bands where the capsule docks. Called synchronously while
/// the decoder owns its buffer. Neither the buffer nor the samples are retained.
class RuangFrameMeter {
  String tone = 'auto';
  int? _last;
  void reset() {
    tone = 'auto';
    _last = null;
  }

  bool observe(int micros, int w, int h, Uint8List bgra,
      {bool top = false, bool reduced = false}) {
    if (w < 8 || h < 8 || w * h * 4 != bgra.length) return false;
    if (_last != null && micros - _last! < (reduced ? 250000 : 66667))
      return false;
    _last = micros;
    var sum = 0;
    for (int row = 0; row < 4; row++) {
      final dy = (row + 2) * h ~/ 48;
      final y = top ? dy : h - 1 - dy;
      for (int col = 0; col < 8; col++) {
        final i = 4 * (y * w + (col + 4) * w ~/ 16);
        sum += 72 * bgra[i] + 715 * bgra[i + 1] + 213 * bgra[i + 2];
      }
    }
    final brightness = sum / (32 * 255000);
    final next = brightness > .58
        ? 'light'
        : brightness < .46
            ? 'dark'
            : tone;
    if (next == tone) return false;
    tone = next;
    return true;
  }
}
