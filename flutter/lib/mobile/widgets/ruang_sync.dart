import 'adaptive_display.dart';

/// One per remote session. Windows sends the panel size, negative for portrait.
class RuangSync {
  int? _applied;

  void update(AdaptiveDisplay display, Object? raw) {
    final screen = display.monitor();
    if (screen == null || screen.count != 1) {
      _applied = null;
      return;
    }
    if (raw is! int || !const {0, 11, -11, 13, -13}.contains(raw)) return;

    final previous = _applied;
    final following = previous != null &&
        display.mode == FitMode.center &&
        display.inches == previous.abs() &&
        display.portrait == (previous < 0);
    if (raw == 0) {
      _applied = null;
      if (following) display.stop(restore: false);
      return;
    }

    // A manual choice, including switching back to the whole desktop, wins
    // until the PC closes this workspace. Never interrupt resolution mode.
    if (previous == raw) return;
    if (previous == null ? display.mode != FitMode.off : !following) return;
    _applied = raw;
    display.select(FitMode.center, screen, inches: raw.abs(), portrait: raw < 0);
  }
}
