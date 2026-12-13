import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/tablet_viewport.dart';

typedef DisplayMode = ({int width, int height});

/// Snapshot from one authorized Windows session and its selected monitor.
class AdaptiveMonitor {
  final int index;
  final int count;
  final DisplayMode current;
  final bool virtual;
  final List<DisplayMode> modes;

  const AdaptiveMonitor({
    required this.index,
    required this.count,
    required this.current,
    required this.virtual,
    required this.modes,
  });

  bool matches(AdaptiveMonitor? other) =>
      other != null &&
      index == other.index &&
      count == other.count &&
      virtual == other.virtual;

  DisplayMode? bestFit(Size viewport, int textPercent) {
    if (viewport.isEmpty || !viewport.isFinite || textPercent <= 0) return null;
    final target = viewport * (100 / textPercent);
    if (virtual) {
      if (target.longestSide > target.shortestSide * 8) return null;
      // Only RustDesk IDD reports arbitrary-mode support. Keep both axes even
      // for 4:2:0 video and avoid excessively small or expensive modes.
      final factor = math.min(
        3840 / target.longestSide,
        math.max(1.0, 480 / target.shortestSide),
      );
      int even(double axis) => (axis * factor / 2).round() * 2;
      return (width: even(target.width), height: even(target.height));
    }

    // Prefer the advertised shape over an exact pixel count. A portrait
    // viewport must not rotate a landscape-only monitor.
    DisplayMode? best;
    double score = double.infinity;
    for (final mode in modes) {
      if (mode.width <= 0 || mode.height <= 0) continue;
      if ((mode.width < mode.height) != (target.width < target.height)) {
        continue;
      }
      final x = math.log(mode.width / target.width);
      final y = math.log(mode.height / target.height);
      final cost = 2 * (x - y).abs() + (x + y).abs() / 2;
      if (cost < score || (cost == score && mode == current)) {
        best = mode;
        score = cost;
      }
    }
    return best;
  }
}

enum FitMode { off, center, resolution }

class AdaptiveDisplay {
  AdaptiveDisplay({
    required this.monitor,
    required this.project,
    required this.request,
  });

  final AdaptiveMonitor? Function() monitor;
  final ValueChanged<TabletViewport?> project;
  final Future<void> Function(int display, DisplayMode target) request;

  FitMode _mode = FitMode.off;
  FitMode get mode => _mode;
  int _textPercent = 100;
  int get textPercent => _textPercent;
  int _inches = 11;
  int get inches => _inches;
  bool? _portrait;
  bool? get portrait => _portrait;
  Size _viewport = Size.zero;
  Size get viewport => _viewport;
  AdaptiveMonitor? _initial;
  DisplayMode? _sent;
  bool _fullscreen = false;
  bool _projectedFullscreen = false;
  bool _keyboard = false;
  bool _paused = false;
  bool _disposed = false;
  Timer? _pending;

  void observe(Size size, {required bool keyboard, bool fullscreen = false}) {
    if (_disposed || size.isEmpty || !size.isFinite) return;
    if (keyboard) {
      _keyboard = true;
      _pending?.cancel();
      return;
    }
    if (!_keyboard && size == _viewport && fullscreen == _fullscreen) return;
    _keyboard = false;
    _fullscreen = fullscreen;
    _viewport = size;
    _schedule();
  }

  void pause(bool value) {
    _paused = value;
    _schedule();
  }

  void _schedule() {
    _pending?.cancel();
    if (_disposed || _paused || _keyboard) return;
    final local = _fullscreen || _projectedFullscreen;
    if (!local && mode == FitMode.off) return;
    final delay = !local && mode == FitMode.resolution
        ? const Duration(milliseconds: 450)
        : Duration.zero;
    _pending = Timer(delay, _apply);
  }

  void select(
    FitMode value,
    AdaptiveMonitor selected, {
    int percent = 100,
    int inches = 11,
    bool? portrait,
  }) {
    if (_disposed || !selected.matches(monitor())) return;
    if (mode != value) stop();
    if (value == FitMode.off) return;
    _initial ??= selected;
    _mode = value;
    _textPercent = percent;
    _inches = inches;
    _portrait = portrait;
    _pending?.cancel();
    _apply();
  }

  void validate() {
    if (_initial != null && !_initial!.matches(monitor())) {
      stop(restore: false);
    }
  }

  void _apply() {
    if (_disposed || _keyboard || _paused || _viewport.isEmpty) return;
    validate();
    final screen = monitor();
    final local = _fullscreen || _projectedFullscreen;
    if (screen == null || (mode == FitMode.off && !_fullscreen)) {
      if (_projectedFullscreen) {
        _projectedFullscreen = false;
        project(null);
      }
      return;
    }
    _projectedFullscreen = _fullscreen;
    project(
      TabletViewport(
        viewport,
        inches: mode == FitMode.center ? inches : null,
        portrait: portrait,
        fullscreen: _fullscreen,
      ),
    );
    // Both directions of a dock toggle are local, even if the user previously
    // enabled adaptive resolution for the visible workspace.
    if (local || mode != FitMode.resolution) return;
    final next = screen.bestFit(viewport, textPercent);
    if (next == null || next == _sent || next == screen.current) return;
    _sent = next;
    unawaited(_send(screen.index, next));
  }

  Future<void> _send(int index, DisplayMode next) async {
    try {
      await request(index, next);
    } catch (error) {
      if (_sent == next) _sent = null;
      debugPrint('Resolution request failed: $error');
    }
  }

  void stop({bool restore = true}) {
    _pending?.cancel();
    final before = _initial;
    if (before == null) return;
    final last = _sent;
    _mode = FitMode.off;
    _initial = null;
    _sent = null;
    _projectedFullscreen = _fullscreen && monitor() != null;
    project(_projectedFullscreen
        ? TabletViewport(viewport, fullscreen: true)
        : null);
    if (!restore || last == null || last == before.current) return;
    final screen = monitor();
    if (screen != null && before.matches(screen) && screen.current == last) {
      unawaited(_send(before.index, before.current));
    }
  }

  void dispose() {
    _disposed = true;
    _pending?.cancel();
    _initial = null;
    _mode = FitMode.off;
  }
}
