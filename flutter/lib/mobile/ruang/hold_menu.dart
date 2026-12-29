import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../widgets/ruang_edge.dart' show RuangAction;

const kRuangScreenshotPcActionId = 'screenshot-pc';

/// Keeps the radial menu's 44 logical pixel wedges inside the overlay's safe
/// bounds. The menu uses an 88 pixel center radius, so its center needs one
/// additional half-wedge (22 pixels) of clearance on every side.
Offset ruangClampHoldMenuOrigin(
  Offset origin,
  Size overlaySize, {
  EdgeInsets safePadding = EdgeInsets.zero,
  double viewInsetsBottom = 0,
  double radius = 88,
  double wedgeSize = 44,
}) {
  final clearance = radius + wedgeSize / 2;
  safePadding = safePadding.copyWith(
    bottom: safePadding.bottom + viewInsetsBottom,
  );

  double clampAxis(double value, double min, double max) {
    if (max < min) return (min + max) / 2;
    return value.clamp(min, max).toDouble();
  }

  return Offset(
    clampAxis(
      origin.dx,
      safePadding.left + clearance,
      overlaySize.width - safePadding.right - clearance,
    ),
    clampAxis(
      origin.dy,
      safePadding.top + clearance,
      overlaySize.height - safePadding.bottom - clearance,
    ),
  );
}

/// An action available from a capsule hold. The caller is responsible for
/// filtering this list against the current host capabilities.
class RuangHoldMenuEntry {
  const RuangHoldMenuEntry({
    required this.id,
    required this.label,
    required this.icon,
    required this.action,
    this.enabled = true,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool enabled;
  final RuangAction action;
}

/// Applies the capability/state filtering used by the session bar before the
/// entries reach the radial menu. Unknown entries remain available so callers
/// can add local actions without changing this contract.
List<RuangHoldMenuEntry> ruangFilterHoldMenuEntries(
  Iterable<RuangHoldMenuEntry> entries, {
  required bool canType,
  required bool canPaste,
  required bool canApps,
  required bool canSnip,
  required bool canCopyPad,
}) => [
      for (final entry in entries)
        if (switch (entry.id) {
          'copy-pc' || 'keyboard' || 'compose' => canType,
          'paste-pc' => canType && canPaste,
          'apps' => canApps,
          'snip' || kRuangScreenshotPcActionId => canSnip,
          'copy-pad' => canCopyPad,
          _ => true,
        })
          entry,
    ];

/// A local, tap-selected radial menu. Pointer handling belongs to this widget
/// and its capsule child, so the remote canvas never enters its gesture arena.
/// A hold starts only on the widget's background and is cancelled by movement
/// before the 420 ms threshold.
class RuangHoldMenu extends StatefulWidget {
  const RuangHoldMenu({
    super.key,
    required this.entries,
    required this.onSelect,
    required this.onDismiss,
    this.child,
    this.holdDuration = const Duration(milliseconds: 420),
    this.cancelDistance = 16,
  });

  final List<RuangHoldMenuEntry> entries;
  final ValueChanged<RuangHoldMenuEntry> onSelect;
  final VoidCallback onDismiss;
  final Widget? child;
  final Duration holdDuration;
  final double cancelDistance;

  @override
  State<RuangHoldMenu> createState() => _RuangHoldMenuState();
}

class _RuangHoldMenuState extends State<RuangHoldMenu> {
  Timer? _timer;
  int? _pointer;
  Offset? _origin;
  Offset? _menuOrigin;
  bool _open = false;
  bool _moved = false;
  OverlayEntry? _overlay;
  ValueNotifier<bool>? _overlayActive;

  @override
  void dispose() {
    _cancel();
    _overlay?.remove();
    _overlay = null;
    super.dispose();
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
    _pointer = null;
    _origin = null;
    _menuOrigin = null;
    _moved = false;
  }

  void _down(PointerDownEvent event) {
    if (_open || _pointer != null || widget.entries.isEmpty) return;
    _pointer = event.pointer;
    _origin = event.localPosition;
    _moved = false;
    _timer = Timer(widget.holdDuration, () {
      if (!mounted || _pointer == null || _moved || _origin == null) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached) return;
      _menuOrigin = box.localToGlobal(_origin!);
      setState(() => _open = true);
      final overlayActive = ValueNotifier(true);
      _overlayActive = overlayActive;
      _overlay = OverlayEntry(
        builder: (_) => _RuangOverlayBlocker(
          active: overlayActive,
          child: _RuangRadialMenu(
          entries: widget.entries,
          origin: _menuOrigin!,
          onOverlayPointerUp: (position, shouldDismiss) {
            if (_menuOrigin == null) return;
            if (_pointer != null) {
              _pointer = null;
              if ((position - _menuOrigin!).distance > widget.cancelDistance) {
                _close();
                widget.onDismiss();
              }
              return;
            }
            if (shouldDismiss) {
              _close();
              widget.onDismiss();
            }
          },
          onSelect: (entry) {
            _close();
            if (entry.enabled) {
              widget.onSelect(entry);
            } else {
              widget.onDismiss();
            }
          },
          onDismiss: () {
            _close();
            widget.onDismiss();
          },
          ),
        ),
      );
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      if (overlay == null) {
        _close();
        widget.onDismiss();
      } else {
        overlay.insert(_overlay!);
      }
    });
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer || _origin == null) return;
    if (_open) {
      return;
    }
    if ((event.localPosition - _origin!).distance > widget.cancelDistance) {
      _moved = true;
      _cancel();
    }
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    if (_open && _origin != null) {
      final moved =
          (event.localPosition - _origin!).distance > widget.cancelDistance;
      _pointer = null;
      if (moved) {
        _close();
        widget.onDismiss();
      }
      // A hold release at the center completes the open gesture. Wedges are
      // selected by a subsequent tap so a drag cannot trigger an action.
      return;
    }
    _cancel();
  }

  void _cancelPointer(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    final wasOpen = _open;
    _close();
    if (wasOpen) widget.onDismiss();
  }

  void _close() {
    _timer?.cancel();
    _timer = null;
    final overlay = _overlay;
    _overlay = null;
    _overlayActive?.value = false;
    _overlayActive = null;
    if (mounted && _open) {
      setState(() => _open = false);
      overlay?.markNeedsBuild();
    }
    overlay?.remove();
    overlay?.dispose();
    _pointer = null;
    _origin = null;
    _menuOrigin = null;
    _moved = false;
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.child ?? const SizedBox.expand();
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _cancelPointer,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          content,
        ],
      ),
    );
  }
}

class _RuangOverlayBlocker extends SingleChildRenderObjectWidget {
  const _RuangOverlayBlocker({
    required this.active,
    required super.child,
  });

  final ValueListenable<bool> active;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRuangOverlayBlocker(active);

  @override
  void updateRenderObject(
      BuildContext context, _RenderRuangOverlayBlocker renderObject) {
    renderObject.active = active;
  }
}

class _RenderRuangOverlayBlocker extends RenderProxyBox {
  _RenderRuangOverlayBlocker(this._active) {
    _active.addListener(_changed);
  }

  ValueListenable<bool> _active;

  ValueListenable<bool> get active => _active;

  set active(ValueListenable<bool> value) {
    if (identical(value, _active)) return;
    _active.removeListener(_changed);
    _active = value;
    _active.addListener(_changed);
    markNeedsPaint();
  }

  void _changed() => markNeedsPaint();

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_active.value) return false;
    return super.hitTest(result, position: position);
  }

  @override
  void detach() {
    _active.removeListener(_changed);
    super.detach();
  }
}

class _RuangRadialMenu extends StatelessWidget {
  const _RuangRadialMenu({
    required this.entries,
    required this.origin,
    required this.onOverlayPointerUp,
    required this.onSelect,
    required this.onDismiss,
  });

  final List<RuangHoldMenuEntry> entries;
  final Offset origin;
  final void Function(Offset position, bool shouldDismiss) onOverlayPointerUp;
  final ValueChanged<RuangHoldMenuEntry> onSelect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final count = entries.length;
    const radius = 88.0;
    final center = ruangClampHoldMenuOrigin(
      origin,
      MediaQuery.sizeOf(context),
      safePadding: MediaQuery.paddingOf(context),
      viewInsetsBottom: MediaQuery.viewInsetsOf(context).bottom,
    );
    return Listener(
      behavior: HitTestBehavior.deferToChild,
      onPointerUp: (event) {
        final distance = (event.position - center).distance;
        final wedgeIndex = _wedgeAt(event.position, center, count, radius);
        final wedge = wedgeIndex == null ? null : entries[wedgeIndex];
        onOverlayPointerUp(
          event.position,
          distance < 66 || distance > 116 || wedge == null || !wedge.enabled,
        );
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: null,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: center.dx - 33,
            top: center.dy - 33,
            width: 66,
            height: 66,
            child: Semantics(
              button: true,
              onTap: onDismiss,
              label: 'Dismiss hold menu',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context).colorScheme.surface.withOpacity(.97),
                  border:
                      Border.all(color: Theme.of(context).colorScheme.outline),
                ),
                child: const Center(child: Icon(Icons.close_rounded, size: 22)),
              ),
            ),
          ),
          for (var index = 0; index < count; index++)
            _wedge(context, entries[index], index, count, radius, center),
        ],
      ),
    );
  }

  int? _wedgeAt(Offset position, Offset center, int count, double radius) {
    for (var index = 0; index < count; index++) {
      final angle = -math.pi / 2 + (index + .5) * 2 * math.pi / count;
      final wedgeCenter = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );
      if (Rect.fromCenter(center: wedgeCenter, width: 44, height: 44)
          .contains(position)) return index;
    }
    return null;
  }

  Widget _wedge(
    BuildContext context,
    RuangHoldMenuEntry entry,
    int index,
    int count,
    double radius,
    Offset centerOrigin,
  ) {
    final angle = -math.pi / 2 + (index + .5) * 2 * math.pi / count;
    final center = Offset(
      centerOrigin.dx + math.cos(angle) * radius,
      centerOrigin.dy + math.sin(angle) * radius,
    );
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Positioned(
      left: center.dx - 22,
      top: center.dy - 22,
      width: 44,
      height: 44,
      child: GestureDetector(
        onTap: entry.enabled ? () => onSelect(entry) : null,
        child: Semantics(
          container: true,
          excludeSemantics: true,
          button: entry.enabled,
          enabled: entry.enabled,
          label: entry.label,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (entry.enabled
                      ? Theme.of(context).colorScheme.surface
                      : Theme.of(context).disabledColor)
                  .withOpacity(.97),
              border: Border.all(
                color: entry.enabled
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).disabledColor,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  entry.icon,
                  size: 18,
                  color:
                      entry.enabled ? foreground : foreground.withOpacity(.45),
                ),
                SizedBox(
                  width: 42,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(entry.label),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
