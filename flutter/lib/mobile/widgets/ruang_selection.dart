import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'ruang_dock.dart' show dockLabel;

/// Keep the original recognizer's pointer path intact. A new contact must
/// bypass the arena before ScaleGestureRecognizer can end the current drag.
class _SelectionGate extends SingleChildRenderObjectWidget {
  const _SelectionGate(this.selection, {required super.child});
  final RuangSelection selection;

  @override
  _SelectionHitTest createRenderObject(BuildContext context) =>
      _SelectionHitTest(selection);

  @override
  void updateRenderObject(BuildContext context, _SelectionHitTest renderObject) {
    renderObject.selection = selection;
  }
}

class _SelectionHitTest extends RenderProxyBox {
  _SelectionHitTest(this.selection);
  RuangSelection selection;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      !selection.active && super.hitTestChildren(result, position: position);
}

class RuangSelection {
  final _contacts = <int, Offset>{};
  final _assisted = ValueNotifier(false);
  int? _original, _driver;
  Offset? _rest;
  VoidCallback? _release;
  VoidCallback? onAssistedRelease;
  bool _wasAssisted=false;

  bool get active => _release != null;
  bool get originalLifted => active && !_contacts.containsKey(_original);

  // Called only on an actual drag down, never for either half of a tap.
  void begin(VoidCallback release) {
    if (active || _contacts.length != 1) return;
    _original = _driver = _contacts.keys.single;
    _release = release;
  }

  void _down(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch || _contacts.length >= 2) return;
    _contacts[event.pointer] = event.localPosition;
    if (!active) return;
    _wasAssisted=true;
    _assisted.value = true;
    _driver ??= event.pointer;
  }

  void _move(PointerMoveEvent event, void Function(Offset, Offset) move) {
    final id = event.pointer;
    if (!_contacts.containsKey(id)) return;
    _contacts[id] = event.localPosition;
    if (!active || id == _original) return;
    if (_driver == null) {
      // Ignore tremor in the supporting finger. Only subsequent deltas
      // move the cursor, regardless of how far away that finger landed.
      if ((event.localPosition - _rest!).distance <= 6) return;
      _driver = id;
      return;
    }
    if (_driver == id) move(event.localDelta, event.localPosition);
  }

  void _up(PointerUpEvent event) {
    if (_contacts.remove(event.pointer) == null || !active) return;
    if (_contacts.length < 2) _assisted.value = false;
    if (_contacts.isEmpty) {
      final notify=_wasAssisted;
      cancel();
      if(notify)onAssistedRelease?.call();
    } else if (_driver == event.pointer) {
      _driver = null;
      _rest = _contacts.values.single;
    }
  }

  void cancel() {
    final release = _release;
    _release = null;
    _wasAssisted=false;
    _contacts.clear();
    _original = _driver = null;
    _rest = null;
    if (_assisted.value) _assisted.value = false;
    release?.call();
  }

  void dispose() {
    cancel();
    _assisted.dispose();
  }

  Widget guard(Widget child) => _SelectionGate(this, child: child);

  Widget wrap(Widget child, {
    required bool Function() valid,
    required void Function(Offset, Offset) move,
  }) => Stack(
    fit: StackFit.passthrough,
    children: [
      Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (active && !valid()) {
            cancel();
            return;
          }
          _down(e);
        },
        onPointerMove: (e) {
          if (active && !valid()) {
            cancel();
            return;
          }
          _move(e, move);
        },
        onPointerUp: _up,
        onPointerCancel: (e) {
          if (_contacts.containsKey(e.pointer)) cancel();
        },
        child: guard(child),
      ),
      Positioned(
        top: 12, left: 0, right: 0,
        child: IgnorePointer(
          child: ValueListenableBuilder<bool>(
            valueListenable: _assisted,
            builder: (context, held, _) => !held
                ? const SizedBox.shrink()
                : Center(
                    child: DecoratedBox(
                      key: const ValueKey('ruang-selection-held'),
                      decoration: const ShapeDecoration(
                        color: Color(0xf51a1d28),
                        shape: StadiumBorder(side: BorderSide(color: Color(0x66c7c4ff))),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.pan_tool_alt_rounded,
                              color: Color(0xffc7c4ff), size: 17),
                          const SizedBox(width: 7),
                          Flexible(child: Text(
                            dockLabel('Selection held', 'Seleksi ditahan'),
                            style: const TextStyle(color: Colors.white, fontSize: 13,
                                fontWeight: FontWeight.w600),
                          )),
                        ]),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ],
  );
}
