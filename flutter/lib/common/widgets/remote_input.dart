import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_selection.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_taps.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_trackpad.dart';

import './gestures.dart';

class RawKeyFocusScope extends StatelessWidget {
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final InputModel inputModel;
  final Widget child;

  RawKeyFocusScope({
    this.focusNode,
    this.onFocusChange,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // https://github.com/flutter/flutter/issues/154053
    final useRawKeyEvents = isLinux && !isWeb;
    // FIXME: On Windows, `AltGr` will generate `Alt` and `Control` key events,
    // while `Alt` and `Control` are separated key events for en-US input method.
    return FocusScope(
        autofocus: true,
        child: Focus(
            autofocus: true,
            canRequestFocus: true,
            focusNode: focusNode,
            onFocusChange: onFocusChange,
            onKey: useRawKeyEvents
                ? (FocusNode data, RawKeyEvent event) =>
                    inputModel.handleRawKeyEvent(event)
                : null,
            onKeyEvent: useRawKeyEvents
                ? null
                : (FocusNode node, KeyEvent event) =>
                    inputModel.handleKeyEvent(event),
            child: child));
  }
}

// For virtual mouse when using the mouse mode on mobile.
// Special hold-drag mode: one finger holds a button (left/right button), another finger pans.
// This flag is to override the scale gesture to a pan gesture.
bool isSpecialHoldDragActive = false;
// Cache the last focal point to calculate deltas in special hold-drag mode.
Offset _lastSpecialHoldDragFocalPoint = Offset.zero;

class RawTouchGestureDetectorRegion extends StatefulWidget {
  final Widget child;
  final FFI ffi;
  final bool isCamera;
  final VoidCallback? onMousePan;
  final bool ruangSmoothScroll;
  final bool ruangLoupe;
  final ValueChanged<String>? onThreeFinger;
  final bool Function()? trackpadAllowed;
  final bool ruangFastTaps;
  final RuangSelection? ruangSelection;
  final RuangNavigation? ruangNavigation;
  final VoidCallback? onPrimaryClick;
  late final InputModel inputModel = ffi.inputModel;
  late final FfiModel ffiModel = ffi.ffiModel;

  RawTouchGestureDetectorRegion({
    required this.child,
    required this.ffi,
    this.isCamera = false,
    this.onMousePan,
    this.ruangSmoothScroll = false,
    this.ruangLoupe = false,
    this.onThreeFinger,
    this.trackpadAllowed,
    this.ruangFastTaps = false,
    this.ruangSelection,
    this.ruangNavigation,
    this.onPrimaryClick,
  });

  @override
  State<RawTouchGestureDetectorRegion> createState() =>
      _RawTouchGestureDetectorRegionState();
}

/// touchMode only:
///   LongPress -> right click
///   OneFingerPan -> start/end -> left down start/end
///   onDoubleTapDown -> move to
///   onLongPressDown => move to
///
/// mouseMode only:
///   DoubleFiner -> right click
///   HoldDrag -> left drag
class _RawTouchGestureDetectorRegionState
    extends State<RawTouchGestureDetectorRegion> {
  Offset _cacheLongPressPosition = Offset(0, 0);
  // Timestamp of the last long press event.
  int _cacheLongPressPositionTs = 0;
  double _mouseScrollIntegral = 0; // mouse scroll speed controller
  double _scale = 1;

  // Workaround tap down event when two fingers are used to scale(mobile)
  TapDownDetails? _lastTapDownDetails;

  PointerDeviceKind? lastDeviceKind;

  // For touch mode, onDoubleTap
  // `onDoubleTap()` does not provide the position of the tap event.
  Offset _lastPosOfDoubleTapDown = Offset.zero;
  bool _touchModePanStarted = false;
  Object? _directDrag;
  Future<bool>? _wheelTarget;
  bool _wheelReady = false;
  bool _holding = false;
  int? _inputEpoch;
  Duration? _sampleTime;
  double _speed = 1;
  Offset _doubleFinerTapPosition = Offset.zero;

  // For mouse mode, we need to block the events when the cursor is in a blocked area.
  // So we need to cache the last tap down position.
  Offset? _lastTapDownPositionForMouseMode;
  // Cache global position for onTap (which lacks position info).
  Offset? _lastTapDownGlobalPosition;

  FFI get ffi => widget.ffi;
  FfiModel get ffiModel => widget.ffiModel;
  InputModel get inputModel => widget.inputModel;
  RuangSelection? get _selection =>
      widget.ruangFastTaps ? widget.ruangSelection : null;
  bool get handleTouch => widget.ruangFastTaps
      ? ffiModel.touchMode
      : (isDesktop || isWebDesktop) || ffiModel.touchMode;
  SessionID get sessionId => ffi.sessionId;
  bool get canvasLocked => isMobile && ffi.canvasModel.locked;
  bool get _suspended {
    if (!mounted) return true;
    final nav = widget.ruangNavigation;
    return nav != null && (nav.blocked || _inputEpoch != nav.inputEpoch);
  }

  Offset? _lens;
  bool _lensRight = false, _lensMoved = false;
  bool get _canMagnify => widget.ruangLoupe && widget.ruangFastTaps && handleTouch;
  void _startLens(){
    if (_suspended || !_allowed(_cacheLongPressPosition)) return;
    _lensRight = _lensMoved = false;
    setState(()=>_lens=_cacheLongPressPosition);
    unawaited(ffi.cursorModel.move(_cacheLongPressPosition.dx,_cacheLongPressPosition.dy));
  }
  void _moveLens(LongPressMoveUpdateDetails d) {
    if(_lens==null || _suspended || !_canMagnify)return;
    final point=_cacheLongPressPosition+d.offsetFromOrigin*.45;
    if(!_allowed(point))return;
    _lensMoved |= d.offsetFromOrigin.distance>=6;
    setState(()=>_lens=point);
    unawaited(ffi.cursorModel.move(point.dx,point.dy));
  }
  Future<void> _endLens() async {
    final p=_lens;
    if(p==null)return;
    final button=_lensRight || !_lensMoved ? MouseButtons.right : MouseButtons.left;
    setState(()=>_lens=null);
    final epoch=_inputEpoch;
    if(!_canMagnify || _suspended || !_allowed(p) ||
       !await ffi.cursorModel.move(p.dx,p.dy) || _suspended || !_allowed(p) || epoch!=_inputEpoch)return;
    await inputModel.tap(button);
  }
  Widget _lensOverlay(Widget body) => Listener(
    onPointerDown:(e){if(_lens!=null)_lensRight=true;},
    onPointerCancel:(_){if(_lens!=null)setState(()=>_lens=null);},
    child:LayoutBuilder(builder:(context,box){
      final p=_lens;
      final center=p==null ? Offset.zero : Offset(
        p.dx.clamp(39.0,max(39.0,box.maxWidth-39)).toDouble(),
        (p.dy<115?p.dy+75:p.dy-75).clamp(39.0,max(39.0,box.maxHeight-39)).toDouble());
      return Stack(fit:StackFit.expand,children:[
        body,
        if(p!=null)Positioned(left:center.dx-38,top:center.dy-38,child:IgnorePointer(child:
          RawMagnifier(size:const Size.square(76),magnificationScale:2.2,focalPointOffset:p-center,
            clipBehavior:Clip.antiAlias,decoration:const MagnifierDecoration(
              shape:CircleBorder(side:BorderSide(color:Colors.white,width:2)),
              shadows:[BoxShadow(color:Colors.black38,blurRadius:10)]),
            child:const Center(child:Icon(Icons.add_rounded,color:Colors.tealAccent,size:17)))))
      ]);
    }),
  );

  Timer? _focusProbe;
  Offset? _tapAnchor;
  bool? _directAtDown;
  bool _repeated = false;
  int _tapCount = 0;

  bool _armRepeat(PointerDownEvent event) {
    final anchor = _tapAnchor;
    _repeated = _tapCount < 3 && _directAtDown == handleTouch && anchor != null &&
        _focusProbe?.isActive == true &&
        widget.ruangNavigation?.inputEpoch == _inputEpoch &&
        (event.localPosition - anchor).distance <=
            (handleTouch ? kDoubleTapTouchSlop : kDoubleTapSlop);
    _focusProbe?.cancel();
    _directAtDown = _allowed(event.localPosition) ? handleTouch : null;
    return _repeated && _directAtDown == false;
  }

  Future<void> _quickTap(TapUpDetails d) async {
    _lastTapDownDetails = null;
    if (_directAtDown != handleTouch ||
        _suspended ||
        isNotTouchBasedDevice() ||
        !_allowed(d.localPosition) ||
        inputModel.shouldIgnoreTouchTap(d.globalPosition)) {
      return;
    }
    final epoch = _inputEpoch;
    // Reserve the pixel before asynchronous cursor movement. A second
    // or third touch may arrive while the previous move is still in flight.
    final repeated = _repeated;
    if (!repeated) _tapAnchor = d.localPosition;
    _tapCount = repeated ? _tapCount + 1 : 1;
    var delivered = false;
    _focusProbe?.cancel();
    if (_tapCount < 3) {
      _focusProbe = Timer(kDoubleTapTimeout, () {
        if (delivered && !repeated && mounted && epoch == _inputEpoch) _clicked();
      });
    }
    final nav = widget.ruangNavigation;
    if (handleTouch) {
      // Windows needs both clicks at the same pixel despite fingertip drift.
      final point = repeated ? _tapAnchor! : d.localPosition;
      if (!await ffi.cursorModel.move(point.dx, point.dy)) return;
    } else if (nav != null && !await nav.prepareMouse()) {
      return;
    }
    if (_suspended || _inputEpoch != epoch || _directAtDown != handleTouch ||
        !_allowed(d.localPosition)) {
      return;
    }
    await inputModel.tap(MouseButtons.left);
    delivered = true;
  }

  void _finishRepeatDrag([InputModel? target]) {
    if (!_holding) return;
    _holding = false;
    unawaited((target ?? inputModel).sendMouse('up', MouseButtons.left));
  }

  void _finishDirectDrag([InputModel? target]) {
    if (_directDrag == null) return;
    _directDrag = null;
    if (!_touchModePanStarted) return;
    _touchModePanStarted = false;
    unawaited((target ?? inputModel).sendMouse('up', MouseButtons.left));
  }

  @override
  void didUpdateWidget(RawTouchGestureDetectorRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ruangSelection != _selection ||
        oldWidget.ffi != widget.ffi ||
        oldWidget.ruangNavigation != widget.ruangNavigation) {
      oldWidget.ruangSelection?.cancel();
    }
    if (oldWidget.ruangFastTaps &&
        (!widget.ruangFastTaps || oldWidget.ffi != widget.ffi ||
            oldWidget.ruangNavigation != widget.ruangNavigation)) {
      _focusProbe?.cancel();
      _directAtDown = null;
      _finishDirectDrag(oldWidget.inputModel);
      _finishRepeatDrag(oldWidget.inputModel);
    }
  }

  @override
  void dispose() {
    _focusProbe?.cancel();
    _selection?.cancel();
    _finishDirectDrag();
    if (widget.ruangFastTaps) _finishRepeatDrag();
    super.dispose();
  }

  void _clicked() {
    if (!_suspended && widget.onPrimaryClick != null &&
        widget.trackpadAllowed?.call() != false) {
      widget.onPrimaryClick?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget detector = RawGestureDetector(
      child: widget.child,
      gestures: makeGestures(context),
    );
    final nav = widget.ruangNavigation;
    if (nav != null) detector = Listener(
      onPointerDown: (event) {
        _inputEpoch = nav.inputEpoch;
        _sampleTime = event.timeStamp;
        _speed = 1;
      },
      onPointerMove: (event) {
        final previous = _sampleTime;
        _sampleTime = event.timeStamp;
        if (previous == null || event.kind != PointerDeviceKind.touch) return;
        final micros = (event.timeStamp - previous).inMicroseconds;
        if (micros <= 0) return;
        final speed = event.delta.distance * 1e6 / micros;
        _speed = nav.cursorGain(speed);
      },
      child: detector,
    );
    if (_canMagnify) detector = _lensOverlay(detector);
    return _selection?.wrap(
      detector,
      valid: () =>
          !_suspended &&
          (_holding || _touchModePanStarted) &&
          _directAtDown == handleTouch &&
          widget.trackpadAllowed?.call() == true,
      move: (delta, point) {
        if (!ffi.cursorModel.shouldBlock(point.dx, point.dy)) {
          ffi.cursorModel.updatePan(delta, point, false);
        }
      },
    ) ?? detector;
  }

  bool isNotTouchBasedDevice() {
    return !kTouchBasedDeviceKinds.contains(lastDeviceKind);
  }

  // Mobile, mouse mode.
  // Check if should block the mouse tap event (`_lastTapDownPositionForMouseMode`).
  bool shouldBlockMouseModeEvent() {
    return _lastTapDownPositionForMouseMode != null &&
        ffi.cursorModel.shouldBlock(_lastTapDownPositionForMouseMode!.dx,
            _lastTapDownPositionForMouseMode!.dy);
  }

  onTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    _lastTapDownGlobalPosition = d.globalPosition;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      // Desktop or mobile "Touch mode"
      _lastTapDownDetails = d;
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onTapUp(TapUpDetails d) async {
    final TapDownDetails? lastTapDownDetails = _lastTapDownDetails;
    _lastTapDownDetails = null;
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    // Filter duplicate touch tap events on iOS (Magic Mouse issue).
    if (inputModel.shouldIgnoreTouchTap(d.globalPosition)) {
      return;
    }
    if (handleTouch) {
      final isMoved =
          await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
      if (isMoved && !_suspended) {
        // If pan already handled 'down', don't send it again.
        if (lastTapDownDetails != null && !_touchModePanStarted) {
          await inputModel.tapDown(MouseButtons.left);
        }
        await inputModel.tapUp(MouseButtons.left);
        if (lastTapDownDetails != null && !_touchModePanStarted) _clicked();
      }
    }
  }

  onTap() async {
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    // Filter duplicate touch tap events on iOS (Magic Mouse issue).
    final lastPos = _lastTapDownGlobalPosition;
    if (lastPos != null && inputModel.shouldIgnoreTouchTap(lastPos)) {
      return;
    }
    if (!handleTouch) {
      // Cannot use `_lastTapDownDetails` because Flutter calls `onTapUp` before `onTap`, clearing the cached details.
      // Using `_lastTapDownPositionForMouseMode` instead.
      if (shouldBlockMouseModeEvent()) {
        return;
      }
      // Mobile, "Mouse mode"
      final nav = widget.ruangNavigation;
      if (nav != null && !await nav.prepareMouse()) return;
      await inputModel.tap(MouseButtons.left);
      _clicked();
    }
  }

  onDoubleTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onDoubleTap() async {
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    if (ffiModel.touchMode && ffi.cursorModel.lastIsBlocked) {
      return;
    }
    if (handleTouch &&
        !ffi.cursorModel.isInRemoteRect(_lastPosOfDoubleTapDown)) {
      return;
    }
    // Check if the position is in a blocked area when using the mouse mode.
    if (!handleTouch) {
      if (shouldBlockMouseModeEvent()) {
        return;
      }
      final nav = widget.ruangNavigation;
      if (nav != null && !await nav.prepareMouse()) return;
    }
    await inputModel.tap(MouseButtons.left);
    if (_suspended) return;
    await inputModel.tap(MouseButtons.left);
  }

  onLongPressDown(LongPressDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      _cacheLongPressPosition = d.localPosition;
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }
      _cacheLongPressPositionTs = DateTime.now().millisecondsSinceEpoch;
      if (ffiModel.isPeerMobile) {
        await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
        await inputModel.tapDown(MouseButtons.left);
      }
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onLongPressUp() async {
    if (isNotTouchBasedDevice() || widget.ruangFastTaps) {
      return;
    }
    if (handleTouch) {
      await inputModel.tapUp(MouseButtons.left);
    }
  }

  // for mobiles
  onLongPress() async {
    if (_suspended || isNotTouchBasedDevice() ||
        (widget.ruangFastTaps &&
            (_directAtDown != handleTouch || widget.trackpadAllowed?.call() != true))) {
      return;
    }
    if (!ffi.ffiModel.isPeerMobile) {
      if (handleTouch) {
        final isMoved = await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
        if (!isMoved) {
          return;
        }
      } else {
        if (shouldBlockMouseModeEvent()) {
          return;
        }
        final nav = widget.ruangNavigation;
        if (nav != null && !await nav.prepareMouse()) return;
      }
      if (widget.ruangFastTaps &&
          (_suspended || widget.trackpadAllowed?.call() != true)) {
        return;
      }
      await inputModel.tap(MouseButtons.right);
    } else {
      // It's better to send a message to tell the controlled device that the long press event is triggered.
      // We're now using a `TimerTask` in `InputService.kt` to decide whether to trigger the long press event.
      // It's not accurate and it's better to use the same detection logic in the controlling side.
    }
  }

  onLongPressMoveUpdate(LongPressMoveUpdateDetails d) async {
    if (!ffiModel.isPeerMobile || isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    }
  }

  onDoubleFinerTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    _doubleFinerTapPosition = d.localPosition;
    // ignore for desktop and mobile
  }

  onDoubleFinerTap(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }

    // mobile mouse mode or desktop touch screen
    final isMobileMouseMode = isMobile && !ffiModel.touchMode;
    // We can't use `d.localPosition` here because it's always (0, 0) on desktop.
    final isDesktopInRemoteRect = (isDesktop || isWebDesktop) &&
        ffi.cursorModel.isInRemoteRect(_doubleFinerTapPosition);
    if (isMobileMouseMode || isDesktopInRemoteRect) {
      await inputModel.tap(MouseButtons.right);
    }
  }

  onHoldDragStart(DragStartDetails d) async {
    lastDeviceKind = d.kind;
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      if (isSpecialHoldDragActive) return;
      final nav = widget.ruangNavigation;
      if (nav != null && !await nav.prepareMouse()) return;
      _holding = true;
      await inputModel.sendMouse('down', MouseButtons.left);
    }
  }

  onHoldDragUpdate(DragUpdateDetails d) async {
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      if (isSpecialHoldDragActive) return;
      await ffi.cursorModel.updatePan(d.delta, d.localPosition, handleTouch);
    }
  }

  onHoldDragEnd(DragEndDetails d) async {
    if (widget.ruangNavigation != null && !_holding) return;
    _holding = false;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      await inputModel.sendMouse('up', MouseButtons.left);
    }
  }

  onOneFingerPanStart(BuildContext context, DragStartDetails d) async {
    if (_suspended) return;
    final TapDownDetails? lastTapDownDetails = _lastTapDownDetails;
    _lastTapDownDetails = null;
    lastDeviceKind = d.kind ?? lastDeviceKind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      if (widget.ruangFastTaps) {
        if (_directAtDown != true || !_allowed(d.localPosition)) return;
        final start = lastTapDownDetails?.localPosition ?? _cacheLongPressPosition;
        final drag = _directDrag = Object();
        // A fast lift or cancellation can precede the asynchronous move.
        if (!await ffi.cursorModel.move(start.dx, start.dy) ||
            _directDrag != drag || _suspended || !_allowed(d.localPosition)) {
          return;
        }
        _touchModePanStarted = true;
        final target = inputModel;
        _selection?.begin(() => _finishDirectDrag(target));
        await inputModel.sendMouse('down', MouseButtons.left);
        if (_directDrag == drag && !_suspended &&
            _selection?.originalLifted != true) {
          await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
        }
        return;
      }
      if (lastTapDownDetails != null) {
        await ffi.cursorModel.move(lastTapDownDetails.localPosition.dx,
            lastTapDownDetails.localPosition.dy);
      }
      if (ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
        return;
      }
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }

      _touchModePanStarted = true;
      if (isDesktop || isWebDesktop) {
        ffi.cursorModel.trySetRemoteWindowCoords();
      }

      // Workaround for the issue that the first pan event is sent a long time after the start event.
      // If the time interval between the start event and the first pan event is less than 500ms,
      // we consider to use the long press position as the start position.
      //
      // TODO: We should find a better way to send the first pan event as soon as possible.
      if (DateTime.now().millisecondsSinceEpoch - _cacheLongPressPositionTs <
          500) {
        await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
      }
      // In relative mouse mode, skip mouse down - only send movement via sendMobileRelativeMouseMove
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('down', MouseButtons.left);
      }
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      final offset = ffi.cursorModel.offset;
      final cursorX = offset.dx;
      final cursorY = offset.dy;
      final visible =
          ffi.cursorModel.getVisibleRect().inflate(1); // extend edges
      final size = MediaQueryData.fromView(View.of(context)).size;
      if (!visible.contains(Offset(cursorX, cursorY))) {
        await ffi.cursorModel.move(size.width / 2, size.height / 2);
      }
    }
  }

  onOneFingerPanUpdate(DragUpdateDetails d) async {
    if (_suspended || isNotTouchBasedDevice()) {
      return;
    }
    if (ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
      return;
    }
    if (handleTouch && !_touchModePanStarted) {
      return;
    }
    // In relative mouse mode, send delta directly without position tracking.
    if (inputModel.relativeMouseMode.value) {
      await inputModel.sendMobileRelativeMouseMove(d.delta.dx, d.delta.dy);
    } else {
      if (!handleTouch && !isSpecialHoldDragActive) widget.onMousePan?.call();
      final precise = widget.ruangNavigation != null && !handleTouch &&
          !isSpecialHoldDragActive && !_holding;
      await ffi.cursorModel.updatePan(
          precise ? d.delta * _speed : d.delta, d.localPosition, handleTouch);
    }
  }

  onOneFingerPanEnd(DragEndDetails d) async {
    if (widget.ruangFastTaps) {
      if (_selection?.originalLifted != true) _finishDirectDrag();
      return;
    }
    _touchModePanStarted = false;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (isDesktop || isWebDesktop) {
      ffi.cursorModel.clearRemoteWindowCoords();
    }
    if (handleTouch) {
      // In relative mouse mode, skip mouse up - matches the skipped mouse down in onOneFingerPanStart
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('up', MouseButtons.left);
      }
    }
  }

  // Reset `_touchModePanStarted` if the one-finger pan gesture is cancelled
  // or rejected by the gesture arena. Without this, the flag can remain
  // stuck in the "started" state and cause issues such as the Magic Mouse
  // double-click problem on iPad with magic mouse.
  onOneFingerPanCancel() {
    if (widget.ruangFastTaps) {
      if (_touchModePanStarted) _selection?.cancel();
      _finishDirectDrag();
      return;
    }
    if (_touchModePanStarted && widget.ruangNavigation != null &&
        !inputModel.relativeMouseMode.value) {
      inputModel.sendMouse('up', MouseButtons.left);
    }
    _touchModePanStarted = false;
  }

  // scale + pan event
  onTwoFingerScaleStart(ScaleStartDetails d) {
    _lastTapDownDetails = null;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (isSpecialHoldDragActive) {
      // Initialize the last focal point to calculate deltas manually.
      _lastSpecialHoldDragFocalPoint = d.focalPoint;
    }
  }

  onTwoFingerScaleUpdate(ScaleUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }

    // If in special drag mode, perform a pan instead of a scale.
    if (isSpecialHoldDragActive) {
      // Calculate delta manually to avoid the jumpy behavior.
      final delta = d.focalPoint - _lastSpecialHoldDragFocalPoint;
      _lastSpecialHoldDragFocalPoint = d.focalPoint;
      await ffi.cursorModel.updatePan(delta * 2.0, d.focalPoint, handleTouch);
      return;
    }

    if (canvasLocked) return;

    if ((isDesktop || isWebDesktop)) {
      final scale = ((d.scale - _scale) * 1000).toInt();
      _scale = d.scale;

      if (scale != 0) {
        if (widget.isCamera) return;
        await bind.sessionSendPointer(
            sessionId: sessionId,
            msg: json.encode(
                PointerEventToRust(kPointerEventKindTouch, 'scale', scale)
                    .toJson()));
      }
    } else {
      // mobile
      ffi.canvasModel.updateScale(d.scale / _scale, d.focalPoint);
      _scale = d.scale;
      ffi.canvasModel.panX(d.focalPointDelta.dx);
      ffi.canvasModel.panY(d.focalPointDelta.dy);
    }
  }

  onTwoFingerScaleEnd(ScaleEndDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if ((isDesktop || isWebDesktop)) {
      if (widget.isCamera) return;
      await bind.sessionSendPointer(
          sessionId: sessionId,
          msg: json.encode(
              PointerEventToRust(kPointerEventKindTouch, 'scale', 0).toJson()));
    } else {
      // mobile
      _scale = 1;
      // No idea why we need to set the view style to "" here.
      // bind.sessionSetViewStyle(sessionId: sessionId, value: "");
    }
    if (!isSpecialHoldDragActive) {
      await inputModel.sendMouse('up', MouseButtons.left);
    }
  }

  get onHoldDragCancel => widget.ruangNavigation == null
      ? null
      : () {
          if (!_holding) return;
          _holding = false;
          inputModel.sendMouse('up', MouseButtons.left);
        };
  get onThreeFingerVerticalDragUpdate => ffi.ffiModel.isPeerAndroid
      ? null
      : (d) {
          final trackpad = widget.trackpadAllowed;
          if (trackpad != null && !trackpad()) return;
          _mouseScrollIntegral += d.delta.dy / (trackpad == null ? 4 : 40);
          if (_mouseScrollIntegral > 1) {
            inputModel.scroll(1);
            _mouseScrollIntegral = 0;
          } else if (_mouseScrollIntegral < -1) {
            inputModel.scroll(-1);
            _mouseScrollIntegral = 0;
          }
        };

  bool _allowed(Offset point) =>
      mounted &&
      !_holding &&
      !_touchModePanStarted &&
      widget.ruangNavigation?.blocked != true &&
      widget.trackpadAllowed?.call() == true &&
      !isSpecialHoldDragActive &&
      !ffi.cursorModel.shouldBlock(point.dx, point.dy);

  Future<void> _rightClick(Offset point, Offset global) async {
    _lastTapDownDetails = null;
    final epoch = _inputEpoch;
    if (_suspended || !_allowed(point) ||
        inputModel.shouldIgnoreTouchTap(global)) {
      return;
    }
    if (handleTouch && !await ffi.cursorModel.move(point.dx, point.dy)) return;
    final nav = widget.ruangNavigation;
    if (!handleTouch && nav != null && !await nav.prepareMouse()) return;
    if (!_suspended && _inputEpoch == epoch && _allowed(point)) {
      await inputModel.tap(MouseButtons.right);
    }
  }

  makeGestures(BuildContext context) {
    return <Type, GestureRecognizerFactory>{
      if (widget.trackpadAllowed != null)
        RuangTrackpadRecognizer:
            GestureRecognizerFactoryWithHandlers<RuangTrackpadRecognizer>(
                RuangTrackpadRecognizer.new, (instance) {
          final smooth = widget.ruangSmoothScroll;
          instance
            ..smooth = smooth
            ..onThreeFinger = widget.onThreeFinger
            ..allowed = _allowed
            ..rightClick = _rightClick
            ..onTouch = () {
              _wheelTarget=null;
              _wheelReady=false;
              widget.ruangNavigation?.stopMomentum();
            }
            ..onWheelStart = smooth
                ? (center) {
                    // Direct touch scrolls the pane under the gesture. Moving
                    // once also keeps hover stable during inertial scrolling.
                    _wheelReady = false;
                    _wheelTarget = handleTouch
                        ? (!_suspended && _allowed(center)
                            ? ffi.cursorModel.move(center.dx, center.dy)
                            : Future.value(false))
                        : widget.ruangNavigation?.prepareMouse();
                  }
                : null
            ..onWheelEnd = smooth
                ? (velocity) async {
                    final target = _wheelTarget;
                    final epoch = _inputEpoch;
                    if (target != null && !await target) return;
                    if (!mounted || target != _wheelTarget || epoch != _inputEpoch) return;
                    if (_wheelReady && !_suspended &&
                        widget.trackpadAllowed?.call() == true) {
                      widget.ruangNavigation?.smoothWheelEnd(velocity);
                    }
                  }
                : widget.ruangNavigation?.wheelEnd
            ..onTransformStart = (pinch) {
              if (!canvasLocked) widget.ruangNavigation?.begin(pinch);
            }
            ..onTransformEnd = (cancelled) {
              widget.ruangNavigation?.end(cancelled || canvasLocked || _suspended);
            }
            ..scroll = (direction) async {
              final nav = widget.ruangNavigation;
              final epoch = _inputEpoch;
              if (smooth && _suspended) return;
              final target = smooth ? _wheelTarget : null;
              if (target != null) {
                if (!await target || target != _wheelTarget) return;
              } else if (nav != null && !await nav.prepareMouse()) {
                return;
              }
              if (_suspended || smooth != widget.ruangSmoothScroll) return;
              if (smooth && _inputEpoch != epoch) return;
              if (widget.trackpadAllowed?.call() == true) {
                if (smooth) {
                  _wheelReady = true;
                  inputModel.scrollPrecise(direction);
                } else {
                  inputModel.scroll(direction);
                }
              }
            }
            ..transform = (factor, center, delta) {
              if (canvasLocked) return;
              final nav = widget.ruangNavigation;
              if (nav != null) {
                if (!_suspended) nav.transform(factor, center, delta);
                return;
              }
              if (factor != 1) ffi.canvasModel.updateScale(factor, center);
              ffi.canvasModel.panX(delta.dx);
              ffi.canvasModel.panY(delta.dy);
            };
        }),
      // Official
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(), (instance) {
        instance
          ..onTapDown = onTapDown
          ..onTapUp = widget.ruangFastTaps ? _quickTap : onTapUp
          ..onTap = widget.ruangFastTaps ? null : onTap;
      }),
      if (widget.ruangFastTaps)
        RuangRepeatDrag: GestureRecognizerFactoryWithHandlers<RuangRepeatDrag>(
          RuangRepeatDrag.new, (instance) {
            instance
              ..arm = _armRepeat
              ..dragStartBehavior = DragStartBehavior.down
              ..onStart = (d) {
                if (_suspended || handleTouch || !_allowed(d.localPosition)) return;
                _holding = true;
                final target = inputModel;
                _selection?.begin(() => _finishRepeatDrag(target));
                unawaited(inputModel.sendMouse('down', MouseButtons.left));
              }
              ..onUpdate = (d) {
                if (_holding && widget.trackpadAllowed?.call() == true) {
                  onHoldDragUpdate(d);
                }
              }
              ..onCancel = () {
                if (_holding) _selection?.cancel();
                _finishRepeatDrag();
              }
              ..onEnd = (_) {
                if (_selection?.originalLifted != true) _finishRepeatDrag();
              };
          },
        )
      else DoubleTapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
              () => DoubleTapGestureRecognizer(), (instance) {
        instance
          ..onDoubleTapDown = onDoubleTapDown
          ..onDoubleTap = onDoubleTap;
      }),
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration:widget.ruangLoupe
                    ? const Duration(milliseconds:360) : kLongPressTimeout), (instance) {
        instance
          ..onLongPressDown = onLongPressDown
          ..onLongPressUp = _canMagnify ? _endLens : onLongPressUp
          ..onLongPress = _canMagnify ? _startLens : onLongPress
          ..onLongPressMoveUpdate = _canMagnify ? _moveLens : onLongPressMoveUpdate;
      }),
      // Customized
      if (!widget.ruangFastTaps) HoldTapMoveGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HoldTapMoveGestureRecognizer>(
              () => HoldTapMoveGestureRecognizer(),
              (instance) => instance
                ..onHoldDragStart = onHoldDragStart
                ..onHoldDragUpdate = onHoldDragUpdate
                ..onHoldDragCancel = onHoldDragCancel
                ..onHoldDragEnd = onHoldDragEnd),
      if (widget.trackpadAllowed == null)
        DoubleFinerTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<DoubleFinerTapGestureRecognizer>(
                () => DoubleFinerTapGestureRecognizer(), (instance) {
          instance
            ..onDoubleFinerTap = onDoubleFinerTap
            ..onDoubleFinerTapDown = onDoubleFinerTapDown;
        }),
      CustomTouchGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<CustomTouchGestureRecognizer>(
              () => CustomTouchGestureRecognizer(), (instance) {
        instance.onOneFingerPanStart =
            (DragStartDetails d) => onOneFingerPanStart(context, d);
        instance
          ..resetAfterPan = widget.ruangFastTaps
          ..onOneFingerPanUpdate = onOneFingerPanUpdate
          ..onOneFingerPanEnd = onOneFingerPanEnd
          ..onOneFingerPanCancel = onOneFingerPanCancel
          ..onTwoFingerScaleStart = onTwoFingerScaleStart
          ..onTwoFingerScaleUpdate = onTwoFingerScaleUpdate
          ..onTwoFingerScaleEnd = onTwoFingerScaleEnd
          ..onThreeFingerVerticalDragUpdate = onThreeFingerVerticalDragUpdate;
      }),
    };
  }
}

class RawPointerMouseRegion extends StatefulWidget {
  final InputModel inputModel;
  final Widget child;
  final MouseCursor? cursor;
  final PointerEnterEventListener? onEnter;
  final PointerExitEventListener? onExit;
  final PointerDownEventListener? onPointerDown;
  final PointerUpEventListener? onPointerUp;
  final VoidCallback? onPrimaryClick;

  RawPointerMouseRegion({
    this.onEnter,
    this.onExit,
    this.cursor,
    this.onPointerDown,
    this.onPointerUp,
    this.onPrimaryClick,
    required this.inputModel,
    required this.child,
  });

  @override
  State<RawPointerMouseRegion> createState() => _RawPointerMouseRegionState();
}

class _RawPointerMouseRegionState extends State<RawPointerMouseRegion> {
  PointerDownEvent? _press;
  Timer? _single;

  @override
  void dispose() {
    _single?.cancel();
    super.dispose();
  }

  bool get _canClick =>
      widget.onPrimaryClick != null &&
      !widget.inputModel.isViewOnly &&
      widget.inputModel.keyboardPerm &&
      widget.inputModel.keyboardInputAllowed;

  bool _atPress(PointerEvent event) {
    final down = _press;
    return down != null &&
        event.pointer == down.pointer &&
        (event.position - down.position).distance <= kPrecisePointerHitSlop;
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer == _press?.pointer &&
        (event.buttons != kPrimaryMouseButton || !_atPress(event))) {
      _press = null;
    }
    widget.inputModel.onPointMoveImage(event);
  }

  void _down(PointerDownEvent event) {
    widget.onPointerDown?.call(event);
    final forwarded = widget.inputModel.onPointDownImage(event);
    if (widget.onPrimaryClick == null || event.kind != PointerDeviceKind.mouse) {
      return;
    }
    final previous = _press;
    final repeated = previous != null &&
        _single?.isActive == true &&
        (previous.position - event.position).distance <= kDoubleTapTouchSlop;
    _single?.cancel();
    _press = forwarded &&
            !event.synthesized &&
            !repeated &&
            event.buttons == kPrimaryMouseButton &&
            _canClick
        ? event
        : null;
  }

  void _up(PointerUpEvent event) {
    widget.onPointerUp?.call(event);
    final input = widget.inputModel;
    if (event.kind != PointerDeviceKind.mouse ||
        event.synthesized ||
        !_atPress(event) ||
        !_canClick) {
      input.onPointUpImage(event);
      return;
    }
    final press = _press;
    input.onPointUpImage(event, onPrimaryClick: () {
      if (!mounted || _press != press) return;
      // Delay only the keyboard probe. Both clicks reach Windows immediately.
      _single = Timer(kDoubleTapTimeout, () {
        if (_press == press && _canClick && input == widget.inputModel) {
          widget.onPrimaryClick!();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final inputModel = widget.inputModel;
    return Listener(
      onPointerHover: inputModel.onPointHoverImage,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: (event) {
        if (event.pointer == _press?.pointer) _press = null;
      },
      onPointerMove:
          widget.onPrimaryClick == null ? inputModel.onPointMoveImage : _move,
      onPointerSignal: inputModel.onPointerSignalImage,
      onPointerPanZoomStart: inputModel.onPointerPanZoomStart,
      onPointerPanZoomUpdate: inputModel.onPointerPanZoomUpdate,
      onPointerPanZoomEnd: inputModel.onPointerPanZoomEnd,
      child: MouseRegion(
        cursor: inputModel.isViewOnly
            ? MouseCursor.defer
            : (widget.cursor ?? MouseCursor.defer),
        onEnter: widget.onEnter,
        onExit: widget.onExit,
        child: widget.child,
      ),
    );
  }
}

class CameraRawPointerMouseRegion extends StatelessWidget {
  final InputModel inputModel;
  final Widget child;
  final PointerEnterEventListener? onEnter;
  final PointerExitEventListener? onExit;
  final PointerDownEventListener? onPointerDown;
  final PointerUpEventListener? onPointerUp;

  CameraRawPointerMouseRegion({
    this.onEnter,
    this.onExit,
    this.onPointerDown,
    this.onPointerUp,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: (evt) {
        final offset = evt.position;
        double x = offset.dx;
        double y = max(0.0, offset.dy);
        inputModel.handlePointerDevicePos(
            kPointerEventKindMouse, x, y, true, kMouseEventTypeDefault);
      },
      onPointerDown: (evt) {
        onPointerDown?.call(evt);
      },
      onPointerUp: (evt) {
        onPointerUp?.call(evt);
      },
      child: MouseRegion(
        cursor: MouseCursor.defer,
        onEnter: onEnter,
        onExit: onExit,
        child: child,
      ),
    );
  }
}
