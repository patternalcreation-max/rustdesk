import 'package:flutter/foundation.dart';

enum RuangGlassQuality { full, lowBlur, solid }

/// Chooses the least expensive glass effect after sustained frame pressure.
///
/// Frame samples are deliberately kept separate from [RuangFrameMeter], which
/// samples remote pixels to choose a light or dark tone. This controller only
/// publishes when its quality mode changes, so a timing callback cannot rebuild
/// the capsule once per frame.
class RuangGlassQualityController extends ChangeNotifier {
  static const frameBudget = Duration(microseconds: 16667);
  static const transitionCooldown = Duration(milliseconds: 500);
  static const solidOverBudgetFrames = 30;

  RuangGlassQuality _quality = RuangGlassQuality.full;
  Duration _sinceTransition = transitionCooldown;
  int _overBudget = 0;
  int _recovered = 0;

  RuangGlassQuality get quality => _quality;

  void observeFrame(Duration frameTime) {
    if (frameTime < Duration.zero) return;
    _sinceTransition += frameTime;
    if (frameTime > frameBudget) {
      _overBudget++;
      _recovered = 0;
    } else {
      _recovered++;
      _overBudget = 0;
    }

    if (_quality == RuangGlassQuality.full &&
        _overBudget >= 3 &&
        _sinceTransition >= transitionCooldown) {
      _setQuality(RuangGlassQuality.lowBlur);
    } else if (_quality == RuangGlassQuality.lowBlur &&
        _overBudget >= solidOverBudgetFrames &&
        _sinceTransition >= transitionCooldown) {
      _setQuality(RuangGlassQuality.solid);
    } else if (_quality == RuangGlassQuality.lowBlur &&
        _recovered >= 30 &&
        _sinceTransition >= transitionCooldown) {
      _setQuality(RuangGlassQuality.full);
    } else if (_quality == RuangGlassQuality.solid &&
        _recovered >= 30 &&
        _sinceTransition >= transitionCooldown) {
      _setQuality(RuangGlassQuality.lowBlur);
    }
  }

  void reset() {
    _overBudget = 0;
    _recovered = 0;
    _sinceTransition = transitionCooldown;
    _setQuality(RuangGlassQuality.full);
  }

  void _setQuality(RuangGlassQuality next) {
    if (_quality == next) return;
    _quality = next;
    _sinceTransition = Duration.zero;
    _overBudget = 0;
    _recovered = 0;
    notifyListeners();
  }
}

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
