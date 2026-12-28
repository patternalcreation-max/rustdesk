import 'dart:async';

import 'package:flutter/gestures.dart';

/// Enter only the second contact's arena. Holding the first arena for a
/// possible drag would put the double-tap timeout back on every click.
class RuangRepeatDrag extends PanGestureRecognizer {
  RuangRepeatDrag() : super(supportedDevices: const {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  });

  late bool Function(PointerDownEvent) arm;
  Timer? _hold;
  Offset? _origin;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!arm(event) || _origin != null) return;
    _origin = event.position;
    super.addAllowedPointer(event);
    _hold = Timer(kDoubleTapTimeout, () => resolve(GestureDisposition.accepted));
  }

  @override
  void handleEvent(PointerEvent event) {
    final origin = _origin;
    if (event is PointerMoveEvent && origin != null &&
        (event.position - origin).distance > kDoubleTapTouchSlop) {
      _hold?.cancel();
      resolve(GestureDisposition.accepted);
    }
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _hold?.cancel();
    _origin = null;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }
}
