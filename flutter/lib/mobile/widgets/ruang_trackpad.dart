import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

enum _Motion { waiting, wheel, zoom, pan, three }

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
  void Function(Offset center)? onWheelStart;
  void Function()? onTouch;
  void Function(String)? onThreeFinger;
  Offset _origin = Offset.zero;
  double _radius = 0;
  String? _gesture;
  double _spread(Offset center) => _points.values.fold<double>(0,
    (v,p)=>v+(p-center).distance)/_points.length;

  String? _classify(Duration time){
    final center = _mid;
    final delta = center - _origin;
    final spread = _spread(center) - _radius;
    if(spread.abs() >= 22 && spread.abs()>delta.distance*.6) {
      return spread<0 ? (time-_down>const Duration(milliseconds:550)?'ipad':'copy'):'paste';
    }
    if(delta.distance<12 && time-_down<kDoubleTapTimeout)return 'menu';
    if(delta.distance<44)return null;
    if(delta.dx.abs()>delta.dy.abs()) return delta.dx<0?'undo':'redo';
    return delta.dy<0?'apps':'compose';
  }

  static const _step = 40.0; // logical points per Windows wheel detent
  static const _unitsPerPoint = 120 / _step;
  bool smooth = false;
  int? _scrollFrame;
  double _units = 0;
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
  Duration? _liftTime;
  double? _liftSpeed;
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
      _gesture = null;
      _liftSpeed = null;
      _liftTime = null;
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
    _motion = _points.length != 3 ? _Motion.waiting :
        onThreeFinger == null ? _Motion.wheel : _Motion.three;
    if(_motion == _Motion.three){
      _origin = _mid;
      _radius = _spread(_origin);
    }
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
      if (!_ending && _motion == _Motion.three) _gesture = _classify(event.timeStamp);
      if (!_ending && _wheelSpeed != null &&
          event.timeStamp - _lastWheel <= const Duration(milliseconds: 50)) {
        _liftTime = event.timeStamp;
        _liftSpeed = _wheelSpeed!.getVelocity().pixelsPerSecond.dy;
      }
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
        if (_scrollFrame != null) {
          SchedulerBinding.instance.cancelFrameCallbackWithId(_scrollFrame!);
          _flushScroll();
        }
        if (_motion == _Motion.zoom || _motion == _Motion.pan) {
          onTransformEnd?.call(_cancelled);
        } else if (!_cancelled && _liftTime != null &&
            event.timeStamp - _liftTime! <= const Duration(milliseconds: 120)) {
          onWheelEnd?.call(_liftSpeed!);
        }
      }
      if(_points.length==1 && !_cancelled && _gesture!=null && _motion==_Motion.three) {
        onThreeFinger?.call(_gesture!);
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
    if (_motion == _Motion.three) return;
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
      } else if (smooth && _changed.length == 2 &&
          delta.dy.abs() >= 6 && delta.dy.abs() > delta.dx.abs() &&
          _points.keys.every((id) =>
              (_points[id]!.dy - _origins[id]!.dy) * delta.dy.sign >= 3)) {
        // Two fingers moving together are already deliberate at this distance.
        _motion = _Motion.wheel;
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
        if (_wheelSpeed == null) onWheelStart?.call(_center);
        _lastWheel = event.timeStamp;
        _wheelSpeed ??= VelocityTracker.withKind(event.kind);
        _wheelSpeed!.addPosition(_lastWheel, center);
      }
      if (smooth) {
        // iPadOS reports one move per finger. Send the combined displacement
        // once per display frame, preserving sub-unit motion between frames.
        _units += delta.dy.clamp(-2 * _step, 2 * _step) * _unitsPerPoint;
        _scrollFrame ??= SchedulerBinding.instance.scheduleFrameCallback(
          (_) => _flushScroll(),
        );
      } else {
        if (_remainder * delta.dy < 0) _remainder = 0;
        _remainder += delta.dy.clamp(-2 * _step, 2 * _step);
        while (_remainder.abs() >= _step) {
          final direction = _remainder.sign.toInt();
          _remainder -= direction * _step;
          scroll(direction);
        }
      }
    } else {
      final zoom = _motion == _Motion.zoom && _span > 1 && span > 1;
      transform(zoom ? span / _span : 1.0, center, delta);
    }
    _span = span;
    _center = center;
  }

  void _flushScroll() {
    _scrollFrame = null;
    if (!smooth || _cancelled || !_points.values.every(allowed)) {
      _units = 0;
      _cancelled = _ending = true;
      return;
    }
    final amount = _units.truncate();
    _units -= amount;
    if (amount != 0) scroll(amount);
  }

  void _clearScroll() {
    if (_scrollFrame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_scrollFrame!);
      _scrollFrame = null;
    }
    _units = 0;
  }

  @override
  void dispose() {
    _clearScroll();
    super.dispose();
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
    _clearScroll();
    _origins.clear();
    resolve(GestureDisposition.rejected);
  }
}
