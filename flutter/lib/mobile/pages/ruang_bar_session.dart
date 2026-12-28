part of 'remote_page.dart';

extension _RuangBarSession on _RemotePageState {
  bool get _canToggleBar =>
      _room &&
      !_barPaused &&
      !_roomBlocked &&
      _link.supports(2) &&
      !_selection.active &&
      !_appFit.touching &&
      !_showBar.value &&
      !_showGestureHelp &&
      !isSpecialHoldDragActive &&
      !gFFI.chatModel.inputNode.hasFocus &&
      gFFI.chatModel.chatWindowOverlayEntry == null;

  bool get _canUseBar => _canToggleBar && _appBar &&
      (View.of(context).viewInsets.bottom == 0 || _keyboardBar);

  // Local controls alone receive the double-tap guard. The desktop's
  // recognizers, scrolling physics and first tap dispatch are independent.
  bool _toggleReady() {
    if (!_canToggleBar || _toggleLock?.isActive == true) return false;
    _toggleLock = Timer(const Duration(milliseconds: 315), () {});
    return true;
  }

  void _dockInteraction(bool active) {
    if (!_room) return;
    _barRelease?.cancel();
    if (active) {
      _quick.setInteracting(true);
      _nav.stopMomentum();
      _glide.stop();
    } else {
      // _quick also keeps the current order until the host ACK and paint.
      _barRelease = Timer(const Duration(milliseconds: 400), () {
        if (_room) _quick.setInteracting(false);
      });
    }
  }

  void _showAppBar() {
    if (!_toggleReady()) return;
    _keyboardBar = _roomKeyboardVisible || View.of(context).viewInsets.bottom > 0;
    _setAppBar(true);
  }

  void _dockBar(bool top) {
    if (_barDrag != 0 && _room) _roomUpdate(() => _barDrag = 0);
    if (!_canUseBar || _png.hasImage || _barOnTop == top) return;
    unawaited(HapticFeedback.selectionClick());
    _roomUpdate(() => _barOnTop = top);
    _save('bar-top', top ? 'Y' : 'N');
  }

  void _setAppBar(bool value) {
    if (!_room || _quick.busy || _appFit.touching) return;
    _roomUpdate(() {
      _barDrag = 0;
      _appBar = value;
      if (!value) _keyboardBar = false;
    });
    _save('app-bar', value ? 'Y' : 'N');
    if (!value) _quick.collapse();
    if (value) unawaited(_reloadBar());
  }

  // Chat shortcuts also work when the user saved a collapsed dock. Never
  // assume a label from a different display or a previous session.
  bool get _canReadWindows => _canToggleBar &&
      (_canUseBar || _typing.current?.verified == true);

  Future<void> _reloadBar() async {
    if (_readingApps || !_canReadWindows) return;
    final epoch = _link.epoch, input = _nav.inputEpoch;
    final revision = _quick.revision;
    var applied = false;
    final display = gFFI.ffiModel.pi.currentDisplay;
    _readingApps = true;
    try {
      final reply = await _link.request('windows');
      if (reply == null ||
          !_canReadWindows ||
          _quick.revision != revision ||
          _link.epoch != epoch ||
          _nav.inputEpoch != input ||
          display != gFFI.ffiModel.pi.currentDisplay) {
        return;
      }
      final items = reply['items'];
      if (items is! List) return;
      String? front;
      for (final item in items.take(64)) {
        if (item is RuangReply && item['active'] == true) {
          front = RuangField.validToken(item['token']);
          break;
        }
      }
      _canResize = reply['layoutAllowed'] == true &&
          (reply['arranged'] != true || _appFit.enabled);
      _quick.populate(
        _apps(reply).where((app) => app.display == display).toList(),
        front,
      );
      applied = true;
    } finally {
      _readingApps = false;
      // A hide and rapid restore can supersede a pending windows request.
      // Fetch once for that newer revision instead of waiting for the poll.
      if (!applied && _canReadWindows && _quick.apps.isEmpty && _quick.revision != revision) {
        unawaited(_reloadBar());
      }
    }
  }

  Widget _buildBar(bool layout, RuangField? chat, double travel) {
    final target = _nav.nextDisplay;
    return RuangAppBar(
      apps: _quick.apps,
      activeToken: _quick.active,
      pendingToken: _quick.pending,
      busy: _roomBlocked,
      fitted: _appFit.enabled,
      onInteraction: _dockInteraction,
      onDrag: _png.hasImage ? null : (dy) {
        if (!_canUseBar) return;
        _roomUpdate(() => _barDrag = (_barDrag + dy)
            .clamp(_barOnTop ? 0.0 : -travel, _barOnTop ? travel : 0.0)
            .toDouble());
      },
      onDragCancel: () => _roomUpdate(() => _barDrag = 0),
      chatIdentity: chat,
      onNewline: chat == null ? null
          : () => unawaited(_chatKey(chat, submit: false)),
      onSubmit: chat == null ? null
          : () => unawaited(_chatKey(chat, submit: true)),
      onDock: _png.hasImage ? null : _dockBar,
      dockedTop: _barOnTop && !_png.hasImage,
      nextDisplay: target,
      onSwitchDisplay: () {
        if (_canUseBar && target != null && _nav.nextDisplay == target) {
          _nav.switchTo(target);
        }
      },
      onSelect: _pickWindow,
      onApps: () => _barAction(RuangAction.apps),
      onLayout: layout ? () => _barAction(RuangAction.layout) : null,
      onKeyboard: () => _barAction(RuangAction.keyboard),
      onHide: () {
        if (!_canUseBar || !_toggleReady()) return;
        if (_keyboardBar && View.of(context).viewInsets.bottom > 0) {
          _roomUpdate(() => _keyboardBar = false);
        } else {
          _setAppBar(false);
        }
      },
    );
  }

  void _barAction(RuangAction action) {
    if (_canUseBar) _action(action);
  }

  Future<void> _pickWindow(RuangApp app) async {
    if (!_canUseBar ||
        _lastPick == (app.windowId ?? app.token) ||
        app.display != gFFI.ffiModel.pi.currentDisplay ||
        !_quick.begin(app)) {
      return;
    }
    _nav.suspendForAppSwitch();
    final epoch = _link.epoch, input = _nav.inputEpoch;
    bool valid() =>
        _room && !_barPaused && _allowed &&
        _link.epoch == epoch && _nav.inputEpoch == input &&
        _quick.pending == app.token &&
        gFFI.ffiModel.pi.currentDisplay == app.display;
    var shown = false;
    try {
      final resize = _canResize && _pairs.isEmpty && _appFit.supported &&
          _adaptive.mode != FitMode.resolution;
      // Never override an explicit Desktop choice or an existing split layout.
      if (resize && !_fitChosen && !_appFit.enabled) {
        _appFit.setMode(RuangFitMode.adaptive);
      }
      final fit = resize && _appFit.enabled;
      if (fit && app.minimized) {
        final restored = await _link.request('activate', {'token': app.token});
        if (!valid()) return;
        if (_display(RuangField.readBounds(restored ?? {})) != app.display) {
          _nav.openApps();
          return;
        }
      }
      final bounds = fit
          ? await _appFit.fit(app.token)
          : RuangField.readBounds(
              await _link.request('activate', {'token': app.token}) ?? {},
            );
      if (!valid()) return;
      if (bounds == null || _display(bounds) != app.display) {
        if (bounds != null || app.minimized) _nav.openApps();
        showToast(dockLabel('Window unavailable. Select again.',
            'Jendela tidak tersedia. Pilih lagi.'));
        return;
      }
      if (fit || (!_fitChosen && _pairs.isEmpty &&
          _adaptive.mode != FitMode.resolution)) {
        _showFittedWindow(bounds);
      }
      shown = await _waitForWindow(app.display, valid);
      if (!shown && valid()) _nav.openApps();
    } finally {
      if (_room && _link.epoch == epoch) {
        if (shown) {
          _lastPickTimer?.cancel();
          _lastPick = app.windowId ?? app.token;
          _lastPickTimer = Timer(const Duration(milliseconds: 400), () {
            _lastPick = null;
          });
        }
        _quick.complete(app, shown);
        if (!shown || app.minimized) unawaited(_reloadBar());
      }
    }
  }

  // An activation acknowledgement alone is not a displayed frame. Require
  // a fresh decode and paint before allowing input through to the desktop.
  Future<bool> _waitForWindow(int display, bool Function() valid) async {
    final images = gFFI.imageModel;
    final done = Completer<bool>();
    final target = RuangPresentation(display, () {
      if (!done.isCompleted) done.complete(true);
    });
    final previous = images.ruangTarget;
    images.ruangTarget = target;
    final refresh = Timer(const Duration(milliseconds: 160), () {
      if (valid() && images.ruangTarget == target && !done.isCompleted) {
        sessionRefreshVideo(gFFI.sessionId, gFFI.ffiModel.pi);
      }
    });
    try {
      final painted = await done.future.timeout(
        const Duration(seconds: 2), onTimeout: () => false,
      );
      return painted && valid() && images.ruangTarget == target;
    } finally {
      refresh.cancel();
      if (images.ruangTarget == target && previous == null) {
        images.ruangTarget = null;
      }
    }
  }
}
