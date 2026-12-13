import 'package:flutter/gestures.dart';

enum _Motion { waiting, wheel, zoom, pan }

/// Own only overlapping touches. A lone pointer stays in RustDesk's arena for
/// tap, double click, one-finger glide, long press and hold-drag.
class RuangTrackpadRecognizer extends OneSequenceGestureRecognizer {
  RuangTrackpadRecognizer()
    : super(supportedDevices: const {PointerDeviceKind.touch});

  late bool Function(Offset point) allowed;
  late void Function(Offset local, Offset global) rightClick;
  late void Function(int direction) scroll;
  late void Function(double factor, Offset center, Offset delta) transform;
  void Function(bool pinch)? onTransformStart;
  void Function(bool cancelled)? onTransformEnd;
  void Function(double pointsPerSecond)? onWheelEnd;
  void Function()? onTouch;

  static const _step = 40.0; // logical points per Windows wheel detent
  final _points = <int, Offset>{};
  final _origins = <int, Offset>{};
  final _changed = <int>{};
  Duration _down = Duration.zero;
  Duration? _movement;
  late Offset _firstGlobal, _center;
  double _span = 0, _remainder = 0;
  bool _tap = false, _ending = false;
  bool _cancelled = false;
  VelocityTracker? _wheelSpeed;
  Duration _lastWheel = Duration.zero;
  _Motion _motion = _Motion.waiting;

  @override
  String get debugDescription => 'Ruang trackpad';

  Offset get _mid =>
      _points.values.reduce((a, b) => a + b) / _points.length.toDouble();
  double get _distance => (_points.values.first - _points.values.last).distance;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    onTouch?.call();
    if (!allowed(event.localPosition)) {
      _cancelled = _ending = true;
      _tap = false;
      return;
    }
    super.addAllowedPointer(event);
    if (_points.isEmpty) {
      _cancelled = _ending = false;
      _motion = _Motion.waiting;
      _wheelSpeed = null;
      _tap = true;
      _down = event.timeStamp;
      _firstGlobal = event.position;
    }
    _origins[event.pointer] = _points[event.pointer] = event.localPosition;
    if (_points.length == 1) return;

    _tap = _tap && _points.length == 2 && !_ending;
    if (_points.length > 3 || _motion != _Motion.waiting || _ending) {
      _cancelled = _ending = true;
      resolve(GestureDisposition.accepted);
      return;
    }
    _motion = _points.length == 3 ? _Motion.wheel : _Motion.waiting;
    _movement = null;
    _center = _mid;
    _span = _distance;
    _remainder = 0;
    _changed.clear();
    // Resolve before a scale or a long press can synthesize button events.
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    final id = event.pointer;
    if (!_points.containsKey(id)) return;
    _points[id] = event.localPosition;
    if ((_origins[id]! - event.localPosition).distance > 10 ||
        event.timeStamp - _down > kDoubleTapTimeout) {
      _tap = false;
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _ending = true;
      if (event is PointerCancelEvent || !allowed(event.localPosition)) {
        _tap = false;
        _cancelled = true;
      }
      if (_tap &&
          _origins.length == 2 &&
          _points.length == 1 &&
          _motion == _Motion.waiting &&
          _origins.values.every(allowed)) {
        rightClick(_origins.values.first, _firstGlobal);
      }
      if (_points.length == 1) {
        if (_motion == _Motion.zoom || _motion == _Motion.pan) {
          onTransformEnd?.call(_cancelled);
        } else if (!_cancelled && _wheelSpeed != null &&
            event.timeStamp - _lastWheel <= const Duration(milliseconds: 50)) {
          onWheelEnd?.call(_wheelSpeed!.getVelocity().pixelsPerSecond.dy);
        }
      }
      _remove(id);
      return;
    }
    if (event is! PointerMoveEvent || _ending || _points.length < 2) return;
    if (!allowed(event.localPosition)) {
      _tap = false;
      _cancelled = _ending = true;
      return;
    }
    _movement ??= event.timeStamp;
    _changed.add(id);
    final center = _mid;
    final delta = center - _center;
    final span = _distance;
    if (_motion == _Motion.waiting) {
      // iOS delivers one movement per contact. Don't interpret half a frame
      // of parallel scrolling as a pinch. Allow a stationary pinch anchor.
      if (_changed.length < 2 &&
          event.timeStamp - _movement! < const Duration(milliseconds: 65)) {
        return;
      }
      final spread = (span - _span).abs();
      if (spread >= 12 && spread > delta.distance * 1.25) {
        _motion = _Motion.zoom;
      } else if (delta.distance >= 10 && _changed.length == 2) {
        _motion = delta.dy.abs() >= delta.dx.abs()
            ? _Motion.wheel
            : _Motion.pan;
      } else {
        return;
      }
      _tap = false;
      if (_motion != _Motion.wheel) onTransformStart?.call(_motion == _Motion.zoom);
    }
    if (_motion == _Motion.wheel) {
      if (onWheelEnd != null) {
        _lastWheel = event.timeStamp;
        _wheelSpeed ??= VelocityTracker.withKind(event.kind);
        _wheelSpeed!.addPosition(_lastWheel, center);
      }
      if (_remainder * delta.dy < 0) _remainder = 0;
      _remainder += delta.dy.clamp(-2 * _step, 2 * _step);
      while (_remainder.abs() >= _step) {
        final direction = _remainder.sign.toInt();
        _remainder -= direction * _step;
        scroll(direction);
      }
    } else {
      final zoom = _motion == _Motion.zoom && _span > 1 && span > 1;
      transform(zoom ? span / _span : 1.0, center, delta);
    }
    _span = span;
    _center = center;
  }

  void _remove(int pointer) {
    if (_points.remove(pointer) != null) stopTrackingPointer(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    _tap = false;
    _cancelled = _ending = true;
    _remove(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _origins.clear();
    resolve(GestureDisposition.rejected);
  }
}
