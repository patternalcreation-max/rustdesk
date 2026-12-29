import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Worker, ever, everAll;

import '../../common.dart' show openMonitorInTheSameTab, sessionRefreshVideo;
import '../../common/shared_state.dart';
import '../../common/widgets/toolbar.dart' show allowDisplaySwitchInPrivacyMode;
import '../../models/model.dart';
import '../../models/ruang_presentation.dart';
import '../../models/tablet_viewport.dart';
import 'ruang_app_icon.dart';
import 'ruang_display_map.dart';
import 'ruang_dock.dart' show dockLabel;
import 'ruang_trackpad.dart';

part 'ruang_overview.dart';

class RuangApp {
  const RuangApp(
      {required this.token, required this.label, required this.display,
      this.windowId, this.minimized = false});

  final String token, label;
  // Presentation identity only. The host accepts only a current action token.
  final String? windowId;
  final bool minimized;
  final int display;
}

enum _Panel { desktop, map, apps }

typedef _Preview = ({ui.Image image, DateTime taken});

class RuangNavigation extends ChangeNotifier {
  RuangNavigation(
    this._ffi, {
    required this.onSuspend,
    this.onInterrupt,
    this.onPresented,
    this.canPreview,
    this.scrollMomentum = false,
  }) {
    _readTopology();
    _active = _pi.currentDisplay;
    _ffi.ffiModel.addListener(_sync);
    // RustDesk's automatic monitor restore changes CurrentDisplayState
    // directly, without emitting a FfiModel notification.
    _displayEvents = everAll([
      CurrentDisplayState.find(_ffi.id),
      _ffi.ffiModel.waitForFirstImage,
    ], (_) => _sync());
    _privacyEvents = ever(PrivacyModeState.find(_ffi.id), (_) {
      interruptInput();
      _panel = _Panel.desktop;
      clearPreviews();
    });
  }

  final FFI _ffi;
  final VoidCallback onSuspend;
  final VoidCallback? onInterrupt;
  final ValueChanged<int>? onPresented;
  final bool Function()? canPreview;
  late final Worker _displayEvents, _privacyEvents;
  bool scrollMomentum;
  bool precisionAssist = false;

  int wheelLimit = 15;
  double cursorGain(double speed) {
    if (!speed.isFinite) return 1;
    final t = (speed / 1000).clamp(0.0, 1.0);
    return precisionAssist
        ? math.min(1.0, .16 + 1.1 * math.pow((speed / 400).clamp(0.0, 1.0), 2)).toDouble()
        : .2 + 2 * t * t * (3 - 2 * t);
  }

  PeerInfo get _pi => _ffi.ffiModel.pi;
  CanvasModel get _canvas => _ffi.canvasModel;
  Map<int, Rect> _screens = {};
  List<double> _scales = [];
  final _views = <int, RuangView>{};
  final _previews = <int, _Preview>{};
  int _previewEpoch = 0;
  int _inputEpoch = 0;
  int get inputEpoch => _inputEpoch;
  late int _active;
  int? _target;
  bool _syncPointer = false;
  bool _disposed = false;
  bool _delayed = false;
  Timer? _timeout, _momentum;
  int? _peek;
  _Panel _panel = _Panel.desktop;
  RuangMotion? _motion;
  int? _edge;
  bool _mapHint = false;
  bool get pending => _target != null;
  bool get showingApps => _panel == _Panel.apps;
  bool get blocked => pending || _panel != _Panel.desktop || _peek != null;
  bool get canSwitch {
    if (_disposed || _ffi.closed) return false;
    final privacy = PrivacyModeState.find(_ffi.id);
    return privacy.value.isEmpty ||
        allowDisplaySwitchInPrivacyMode(_pi, privacy.value);
  }

  // Keep the shortcut predictable even with three or more monitors. The map
  // still offers every display. Recheck live bounds in case one was unplugged.
  int? get nextDisplay {
    if (blocked || !canSwitch || !_ffi.ffiModel.keyboard ||
        _ffi.ffiModel.viewOnly || _ffi.ffiModel.waitForFirstImage.value ||
        _active != _pi.currentDisplay || !_screens.containsKey(_active)) {
      return null;
    }
    final target = _active == 1 ? 0 : 1;
    return _screens.containsKey(target) &&
            _screens[target] == _pi.getDisplayRect(target)
        ? target
        : null;
  }

  Map<int, Rect> get _visibleScreens => canSwitch
      ? _screens
      : {if (_screens[_active] != null) _active: _screens[_active]!};

  bool _readTopology() {
    final screens = <int, Rect>{};
    final scales = <double>[];
    for (var i = 0; i < _pi.displays.length; i++) {
      final r = _pi.getDisplayRect(i);
      if (r != null && r.isFinite && !r.isEmpty) screens[i] = r;
      scales.add(_pi.scaleOfDisplay(i));
    }
    if (mapEquals(screens, _screens) && listEquals(scales, _scales)) {
      return false;
    }
    _screens = screens;
    _scales = scales;
    return true;
  }

  void _sync() {
    if (_disposed ||
        _ffi.closed ||
        !_ffi.ffiModel.isPeerWindows ||
        _ffi.ffiModel.waitForFirstImage.value) {
      return;
    }
    final changed = _readTopology();
    if (changed) {
      _views.clear();
      _clearPreviews();
      _panel = _Panel.desktop;
    }
    if (!_ffi.ffiModel.keyboard || _ffi.ffiModel.viewOnly) {
      stopMomentum();
      _clearPreviews();
      if (_panel == _Panel.apps) _panel = _Panel.map;
      notifyListeners();
    } else if (_ffi.ffiModel.permissions['screenshot'] == false) {
      clearPreviews();
    }
    if (_screens.isEmpty) {
      clear();
      return;
    }
    final selected = _pi.currentDisplay;
    if (!_screens.containsKey(selected) && canSwitch) {
      final primary = _screens.containsKey(_pi.primaryDisplay)
          ? _pi.primaryDisplay
          : _screens.keys.first;
      _select(primary, fallback: true);
    } else if (_screens.containsKey(selected) &&
        (changed ||
            selected != (_target ?? _active) &&
                (!pending || _pi.isSupportMultiUiSession))) {
      _select(selected, request: false, fallback: changed);
    }
  }

  void interruptInput() {
    stopMomentum();
    _inputEpoch++;
    onInterrupt?.call();
    _motion = null;
    _edge = null;
    _mapHint = false;
  }

  void _suspend() {
    interruptInput();
    onSuspend();
  }

  void openMap() => _open(_Panel.map);
  void openApps() => _open(_Panel.apps);

  void suspendForAppSwitch() => _suspend();

  void _open(_Panel panel) {
    if (_disposed || pending || _screens.isEmpty) return;
    if (!blocked) _suspend();
    _panel = panel;
    _peek = null;
    notifyListeners();
  }

  void close() {
    if (_disposed || pending) return;
    _peek = null;
    _panel = _Panel.desktop;
    notifyListeners();
  }

  void peek(int index) {
    if (_disposed || pending || !_visibleScreens.containsKey(index)) return;
    if (!blocked) _suspend();
    _peek = index;
    notifyListeners();
  }

  void endPeek() {
    if (_disposed || _peek == null) return;
    _peek = null;
    notifyListeners();
  }

  void _clearPreviews() {
    _previewEpoch++;
    _peek = null;
    for (final preview in _previews.values) {
      preview.image.dispose();
    }
    _previews.clear();
  }

  void clearPreviews() {
    _clearPreviews();
    if (!_disposed) notifyListeners();
  }

  bool get _previewAllowed =>
      !_disposed &&
      !_ffi.closed &&
      _ffi.ffiModel.keyboard &&
      !_ffi.ffiModel.viewOnly &&
      canPreview?.call() == true;

  Future<void> _capture(int index) async {
    if (!_previewAllowed) return;
    final image = _ffi.imageModel.image;
    final rect = _screens[index];
    if (image == null ||
        rect == null ||
        image.width != rect.width ||
        image.height != rect.height) {
      return;
    }
    final epoch = _previewEpoch;
    final time = DateTime.now();
    final scale = math.min(1.0, 384 / rect.longestSide);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(scale)
      ..drawImage(
          image, Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.low);
    final picture = recorder.endRecording();
    try {
      final thumbnail = await picture.toImage(
          (rect.width * scale).ceil(), (rect.height * scale).ceil());
      if (epoch != _previewEpoch ||
          !_previewAllowed ||
          _previews[index]?.taken.isAfter(time) == true) {
        thumbnail.dispose();
        return;
      }
      _previews[index]?.image.dispose();
      _previews[index] = (image: thumbnail, taken: time);
      if (blocked) notifyListeners();
    } on Exception {
      // A failed readback leaves the diagram available.
    } finally {
      picture.dispose();
    }
  }

  RuangView? pixelView(double density, double pixels) {
    final bounds = _canvas.ruangCanvas;
    if (_disposed || pending || bounds == null || _canvas.scale <= 0) return null;
    final here = bounds.save(_canvas.scale, Offset(_canvas.x, _canvas.y));
    return bounds.pixelView(here.center, density, pixels);
  }

  void pixelZoom(double density, double pixels) {
    final view = pixelView(density, pixels);
    if (view == null) return;
    stopMomentum();
    _canvas.applyRuangView(view);
    close();
  }

  void fit() => _center(false);
  void fill() => _center(true);

  void _center(bool cover) {
    final bounds = _canvas.ruangCanvas;
    if (_disposed || pending || bounds == null) return;
    _canvas.applyRuangView((
      center: const Offset(.5, .5),
      zoom: cover ? bounds.fill / bounds.fit : 1.0,
    ), wholeDesktop: !cover);
    close();
  }

  void reset() {
    if (_disposed || pending) return;
    _views.remove(_active);
    _canvas.reset();
    close();
  }

  void switchTo(int index) {
    if (_disposed || !_visibleScreens.containsKey(index)) return;
    if (!pending && index == _active && _pi.currentDisplay == index) {
      close();
      return;
    }
    if (!pending && _active == _pi.currentDisplay) {
      final bounds = _canvas.ruangCanvas;
      if (bounds != null) {
        _views[_active] =
            bounds.save(_canvas.scale, Offset(_canvas.x, _canvas.y));
      }
      unawaited(_capture(_active));
    }
    _select(index);
  }

  void _select(int index, {bool request = true, bool fallback = false}) {
    _suspend();
    _target = index;
    _panel = _Panel.desktop;
    _peek = null;
    _canvas.clearRuangView();
    _startTimeout();
    late final RuangPresentation target;
    target = RuangPresentation(index, 'display:$index', () {
      if (_disposed ||
          _ffi.closed ||
          _target != index ||
          _ffi.imageModel.ruangTarget != target ||
          _pi.currentDisplay != index ||
          _screens[index] != _pi.getDisplayRect(index) ||
          _screens[index] != _ffi.ffiModel.rect) {
        return;
      }
      _timeout?.cancel();
      _target = null;
      _active = index;
      _syncPointer = !_ffi.ffiModel.touchMode;
      if (_syncPointer &&
          (!_screens[index]!.contains(_ffi.cursorModel.offset) ||
              !_ffi.cursorModel
                  .getVisibleRect()
                  .contains(_ffi.cursorModel.offset))) {
        final center = _canvas.getSize().center(Offset.zero);
        _ffi.cursorModel.moveLocal(center.dx, center.dy);
      }
      _delayed = false;
      notifyListeners();
      onPresented?.call(index);
    });
    _ffi.imageModel.ruangTarget = target;
    if (request) {
      openMonitorInTheSameTab(index, _ffi, _pi, updateCursorPos: false);
    } else if (_ffi.ffiModel.rect != _screens[index]) {
      _ffi.ffiModel.updateCurDisplay(_ffi.sessionId, updateCursorPos: false);
    }
    final view = _views[index];
    if (view != null) {
      _canvas.applyRuangView(view);
    } else {
      final bounds = _canvas.ruangCanvas;
      if (bounds != null) {
        _canvas.applyRuangView((
          center: const Offset(.5, .5),
          zoom: (fallback ? bounds.minimum : bounds.fill) / bounds.fit
        ));
      }
    }
    notifyListeners();
  }

  // The monitor selection itself must not move the PC pointer. Align it with
  // the visible iPad cursor only when the first mouse action is requested.
  Future<bool> prepareMouse() async {
    if (blocked || _disposed) return false;
    if (!_syncPointer) return true;
    if (_ffi.closed ||
        !_ffi.ffiModel.keyboard ||
        _ffi.ffiModel.viewOnly ||
        _active != _pi.currentDisplay ||
        _screens[_active]?.contains(_ffi.cursorModel.offset) != true ||
        !_ffi.cursorModel.getVisibleRect().contains(_ffi.cursorModel.offset)) {
      return false;
    }
    final before = inputEpoch;
    await _ffi.cursorModel.syncCursorPosition();
    if (before != inputEpoch || _disposed || blocked) return false;
    _syncPointer = false;
    return true;
  }

  void _startTimeout() {
    _timeout?.cancel();
    _delayed = false;
    _timeout = Timer(const Duration(seconds: 2), () {
      _delayed = true;
      notifyListeners();
    });
  }

  void _wait() {
    if (_disposed || !pending || _ffi.closed) return;
    if (_pi.currentDisplay == _target) {
      sessionRefreshVideo(_ffi.sessionId, _pi);
    }
    _startTimeout();
    notifyListeners();
  }

  void begin(bool pinch) {
    final bounds = _canvas.ruangCanvas;
    if (blocked || bounds == null) return;
    _motion = RuangMotion(
      pinch: pinch,
      scale: _canvas.scale,
      offset: Offset(_canvas.x, _canvas.y),
      area: bounds.area,
      image: bounds.image,
      minimum: math.min(bounds.minimum, _canvas.scale),
    );
  }

  void transform(double factor, Offset center, Offset delta) {
    final motion = _motion;
    final bounds = _canvas.ruangCanvas;
    if (blocked || motion == null || bounds == null) return;
    if (motion.area != bounds.area || motion.image != bounds.image) {
      end(true);
      return;
    }
    motion.add(factor, delta);
    // From an explicit Fit, only zooming in should leave the whole desktop.
    if (_canvas.scale >= bounds.minimum || motion.scale > bounds.fit) {
      final scale = bounds.boundScale(motion.scale);
      final focal = center - Offset(0, _canvas.getAdjustY());
      final pos = Offset(_canvas.x, _canvas.y);
      final offset = focal - (focal - delta - pos) * (scale / _canvas.scale);
      _canvas.applyRuangView(bounds.save(scale, bounds.settle(scale, offset)));
    }
    final edge = motion.next(_visibleScreens, _active);
    if (motion.showMap != _mapHint || edge != _edge) {
      _mapHint = motion.showMap;
      _edge = edge;
      notifyListeners();
    }
  }

  void end(bool cancelled) {
    _motion = null;
    final map = _mapHint;
    final edge = _edge;
    _mapHint = false;
    _edge = null;
    if (!cancelled && !blocked) {
      if (map) return openMap();
      if (edge != null) return switchTo(edge);
    }
    if (!_disposed && (map || edge != null)) notifyListeners();
  }

  Ticker? _smoothMomentum;

  void stopMomentum() {
    if (_momentum == null && _smoothMomentum == null) return;
    _smoothMomentum?.dispose();
    _smoothMomentum = null;
    _momentum?.cancel();
    _momentum = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_stopOnPointer);
  }

  void _stopOnPointer(PointerEvent event) {
    if (event is PointerDownEvent ||
        event is PointerSignalEvent ||
        event is PointerPanZoomStartEvent) {
      stopMomentum();
    }
  }

  void smoothWheelEnd(double velocity) {
    stopMomentum();
    if (_disposed ||
        !scrollMomentum ||
        blocked ||
        !velocity.isFinite ||
        velocity.abs() < 800) return;
    // Integrate by elapsed time, capping each individual frame so
    // a 120 Hz display travels exactly as far as one running at 60 Hz.
    final cap = wheelLimit * 120.0;
    final travel = (velocity * 120 / 550).clamp(-cap, cap);
    var integrated = 0;
    var sent = 0;
    var previous = Duration.zero;
    final epoch = inputEpoch;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_stopOnPointer);
    _smoothMomentum = Ticker((elapsed) {
      if (_ffi.closed ||
          blocked ||
          !scrollMomentum ||
          epoch != inputEpoch ||
          !_ffi.ffiModel.keyboard ||
          _ffi.ffiModel.viewOnly ||
          _ffi.ffiModel.waitForFirstImage.value ||
          elapsed - previous > const Duration(milliseconds: 218)) {
        stopMomentum();
        return;
      }
      integrated += (elapsed - previous).inMicroseconds.clamp(0, 33000).toInt();
      previous = elapsed;
      final r = 1.0 - math.min(1.0, integrated / 218000);
      final total = (travel * (1 - r * r * r)).round();
      if (sent != total) _ffi.inputModel.scrollPrecise(total - sent);
      sent = total;
      if (r == 0) stopMomentum();
    })..start();
  }

  void wheelEnd(double velocity) {
    stopMomentum();
    if (!scrollMomentum || blocked || velocity.abs() < 800) return;
    var ticks = (velocity.abs() / 550).floor().clamp(1, wheelLimit);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_stopOnPointer);
    _momentum = Timer.periodic(const Duration(milliseconds: 42), (_) {
      if (_ffi.closed ||
          blocked ||
          !scrollMomentum ||
          !_ffi.ffiModel.keyboard ||
          _ffi.ffiModel.viewOnly ||
          _ffi.ffiModel.waitForFirstImage.value ||
          --ticks < 0) {
        stopMomentum();
        return;
      }
      _ffi.inputModel.scroll(velocity.sign.toInt());
    });
  }

  void clear() {
    _inputEpoch++;
    onInterrupt?.call();
    if (!_disposed && (pending || _ffi.ffiModel.waitForFirstImage.value)) {
      _active = -1;
    }
    _syncPointer = false;
    stopMomentum();
    _timeout?.cancel();
    _motion = null;
    _mapHint = false;
    _edge = null;
    _target = null;
    _panel = _Panel.desktop;
    _ffi.imageModel.ruangTarget = null;
    _canvas.clearRuangView();
    _views.clear();
    _clearPreviews();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _displayEvents.dispose();
    _privacyEvents.dispose();
    _ffi.ffiModel.removeListener(_sync);
    clear();
    super.dispose();
  }
}
