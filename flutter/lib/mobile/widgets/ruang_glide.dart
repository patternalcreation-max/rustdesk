import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Keep normal mouse motion untouched. Only a fast, single-finger cursor
/// sweep can travel beyond lift-off. Drag handles and zoom never coast.
class RuangGlide {
  RuangGlide({required this.allowed, required this.move});

  final bool Function() allowed;
  final ValueChanged<Offset> move;
  static const _releaseWindow = Duration(milliseconds: 50);
  static const _duration = Duration(milliseconds: 160);

  bool _enabled = true;
  bool get enabled => _enabled;
  set enabled(bool value) {
    _enabled = value;
    if (!value) stop();
  }

  final _pointers = <int>{};
  VelocityTracker? _velocity;
  Duration _lastMove = Duration.zero;
  bool _cursorMoved = false;
  Offset _travel = Offset.zero;
  double _progress = 0;
  late final _ticker = Ticker(_tick, debugLabel: 'Ruang glide');

  // Observe the whole page so the next tap, even on the toolbar, stops
  // motion before the tap recognizer can send a click to Windows.
  Widget listen(Widget child) => Listener(
        onPointerDown: _down,
        onPointerMove: _sample,
        onPointerUp: _up,
        onPointerCancel: (e) {
          _pointers.remove(e.pointer);
          stop();
        },
        onPointerHover: (_) => stop(),
        onPointerSignal: (_) => stop(),
        onPointerPanZoomStart: (_) => stop(),
        child: child,
      );

  void _down(PointerDownEvent e) {
    stop();
    _pointers.add(e.pointer);
    if (!_enabled ||
        _pointers.length != 1 ||
        e.kind != PointerDeviceKind.touch ||
        !allowed()) {
      return;
    }
    _velocity = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
  }

  void _sample(PointerMoveEvent e) {
    if (_velocity == null) return;
    _cursorMoved = false;
    _lastMove = e.timeStamp;
    _velocity!.addPosition(e.timeStamp, e.position);
  }

  // Called by the one-finger recognizer after its blocked-area checks.
  void cursorMoved() {
    if (_velocity != null) _cursorMoved = true;
  }

  void _up(PointerUpEvent e) {
    _pointers.remove(e.pointer);
    final tracker = _velocity;
    _velocity = null;
    if (tracker == null ||
        !_cursorMoved ||
        _pointers.isNotEmpty ||
        e.timeStamp - _lastMove > _releaseWindow ||
        !allowed()) {
      return;
    }
    final velocity = tracker.getVelocity().pixelsPerSecond;
    final speed = velocity.distance;
    if (!speed.isFinite || speed <= 550) return;
    final distance = math.min(96.0, (speed - 550) * .055);
    _travel = velocity * (distance / speed);
    _progress = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    if (!allowed()) {
      stop();
      return;
    }
    final t = math.min(1.0, elapsed.inMicroseconds / _duration.inMicroseconds);
    final remaining = 1 - t;
    final progress = 1 - remaining * remaining * remaining;
    final delta = _travel * (progress - _progress);
    _progress = progress;
    if (t == 1) _ticker.stop();
    if (delta != Offset.zero) move(delta);
  }

  void stop() {
    _ticker.stop();
    _velocity = null;
    _cursorMoved = false;
  }

  void dispose() {
    stop();
    _pointers.clear();
    _ticker.dispose();
  }
}
