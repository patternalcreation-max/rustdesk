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

  bool get _canUseBar => _canToggleBar;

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

  void _dockBar(bool top) {
    if (!_room || _roomBlocked || _png.hasImage || _barOnTop == top) return;
    if (_prefs.enabled('taptic')) unawaited(HapticFeedback.selectionClick());
    _roomUpdate(() => _barOnTop = top);
    _prefs.save('bar-top', top ? 'Y' : 'N');
  }

  bool get _canReadWindows => _canToggleBar;

  // The host answers once per focus change or quiet timeout. A dirty
  // notification survives a drag or a sheet without interrupting either.
  Future<void> _listenFront() async {
    if (_waitingFront || !_room || !mounted || !_link.canFront) return;
    _frontRetry?.cancel();
    if (!_canReadWindows) {
      _frontRetry = Timer(const Duration(milliseconds: 650), _listenFront);
      return;
    }
    _waitingFront = true;
    final epoch = _link.epoch;
    if (_frontDirty) {
      _frontDirty = false;
      unawaited(_reloadBar());
    }
    final reply = await _link.request('front_wait');
    _waitingFront = false;
    if (!mounted || !_room || !_link.canFront) return;
    final valid = epoch == _link.epoch && reply?['ok'] == true;
    if (valid && reply?['changed'] == true) {
      _typing.onFrontWindowChange();
      _frontDirty = true;
    }
    _frontRetry = Timer(Duration(milliseconds: valid ? 60 : 2500), _listenFront);
  }

  Future<void> _reloadBar() async {
    if (_room && _link.canPace) unawaited(_link.setIdleFps(_prefs.idleFps));
    if (!_canReadWindows) return;
    if (!_waitingFront && _frontRetry?.isActive != true) unawaited(_listenFront());
    final pending = _readingApps;
    if (pending != null) return pending.future;
    final epoch = _link.epoch, input = _nav.inputEpoch;
    final revision = _quick.revision;
    var applied = false;
    final display = gFFI.ffiModel.pi.currentDisplay;
    final done = _readingApps = Completer<void>();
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
      if (front != _quick.active) {
        _typing.onForegroundChange();
      }
      _canResize = reply['layoutAllowed'] == true &&
          (reply['arranged'] != true || _appFit.enabled);
      _quick.populate(
        _apps(reply).where((app) => app.display == display).toList(),
        front,
      );
      applied = true;
    } finally {
      _readingApps = null;
      done.complete();
      // A hide and rapid restore can supersede a pending windows request.
      // Fetch once for that newer revision instead of waiting for the poll.
      if (!applied && _canReadWindows && _quick.apps.isEmpty && _quick.revision != revision) {
        unawaited(_reloadBar());
      }
    }
  }

  void _holdAction(RuangHoldMenuEntry entry) {
    switch (entry.id) {
      case 'copy-pc':
        _chord(RuangChord.copy);
      case 'paste-pc':
        if (_allowed) _chord(RuangChord.paste);
      case 'compose':
        _compose();
      case 'snip':
        _action(_capture && _prefs.enabled('crop-pad')
            ? RuangAction.cropOnPad
            : RuangAction.capture);
      case 'copy-pad':
        _action(RuangAction.copyToPad);
      case 'more':
        _openLive();
      default:
        _action(entry.action);
    }
  }

  Widget _buildBar(RuangField? chat, bool keyboard) => RuangLivingCapsule(
      apps: _quick.apps, slots:_quick.slots, active:_quick.active,
      pendingToken:_quick.pending, keyboard:keyboard,
      glassQuality:_glassQuality.quality,
      holdEntries:ruangFilterHoldMenuEntries([
        RuangHoldMenuEntry(id:'copy-pc', label:dockLabel('Copy PC', 'Salin PC'),
            icon:Icons.copy_rounded, action:RuangAction.copyToPad,
            enabled:_allowed),
        RuangHoldMenuEntry(id:'paste-pc', label:dockLabel('Paste PC', 'Tempel PC'),
            icon:Icons.content_paste_rounded, action:RuangAction.paste,
            enabled:_allowed && _clipboard),
        RuangHoldMenuEntry(id:'keyboard', label:dockLabel('Keyboard', 'Keyboard'),
            icon:Icons.keyboard_rounded, action:RuangAction.keyboard,
            enabled:_allowed),
        const RuangHoldMenuEntry(id:'apps', label:'Apps',
            icon:Icons.grid_view_rounded, action:RuangAction.apps),
        RuangHoldMenuEntry(id:'compose', label:dockLabel('Compose', 'Tulis'),
            icon:Icons.edit_note_rounded, action:RuangAction.backToInput,
            enabled:_allowed),
        RuangHoldMenuEntry(id:'snip', label:dockLabel('Snip', 'Cuplik'),
            icon:Icons.content_cut_rounded,
            action:_capture && _prefs.enabled('crop-pad')
                ? RuangAction.cropOnPad : RuangAction.capture),
        const RuangHoldMenuEntry(id:'copy-pad', label:'Copy to iPad',
            icon:Icons.tablet_mac_rounded, action:RuangAction.copyToPad),
        const RuangHoldMenuEntry(id:'more', label:'More',
            icon:Icons.more_horiz_rounded, action:RuangAction.controls),
      ], canType:_allowed, canPaste:_clipboard, canApps:_link.supports(2),
      canSnip:_pcCapture, canCopyPad:_clipboard && _link.supports(512)),
      onHoldAction:_holdAction,
      onInteraction:_dockInteraction, onPick:_pickWindow, onPin:_quick.togglePin,
      onUnpinSlot:_quick.unpinSlot,
      onAction:_action,
      onTop:_barOnTop, onDock:_dockBar, onControls:_openLive, onCompose:_compose,
      idle:_prefs.enabled('auto-hide') ? _prefs.idle : null,
      haptics:_prefs.enabled('taptic'),style:_glassStyle,
      canType:_allowed,canPaste:_clipboard,canApps:_link.supports(2),showKeys:_quickTools,
      favorites:_favorites, onRefresh:()=>unawaited(_reloadBar()),
      onCopy:_clipboard && _link.supports(512) ? ()=>_action(RuangAction.copyToPad):null,
      onSnip:_pcCapture ? ()=>_action(_capture && _prefs.enabled('crop-pad') ?
        RuangAction.cropOnPad : RuangAction.capture):null,
      onChord:_chord,
      onCaret:(key,word,select){
        if (!_room || _roomBlocked || !_allowed || !_showEdit || _barPaused ||
            _selection.active || _appFit.touching) return;
        bind.sessionInputKey(sessionId:sessionId,name:key.key,down:false,press:true,
            ctrl:word,shift:select,alt:false,command:false);
      },
      onNewline:chat==null ? null:()=>unawaited(_chatKey(chat, submit:false)),
      chatIdentity:chat,
      onSubmit:chat==null ? null:()=>unawaited(_chatKey(chat,submit:true)));

  Future<void> _pickWindow(RuangApp app) async {
    if (!_canUseBar ||
        _lastPick == (app.windowId ?? app.token) ||
        app.display != gFFI.ffiModel.pi.currentDisplay ||
        !_quick.begin(app)) {
      return;
    }
    _typing.onAppActivation();
    _nav.suspendForAppSwitch();
    final epoch = _link.epoch, input = _nav.inputEpoch;
    bool valid() =>
        _room && !_barPaused && _allowed &&
        _link.epoch == epoch && _nav.inputEpoch == input &&
        identical(_quick.pendingApp, app) &&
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
      shown = await _waitForWindow(app, valid);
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
  Future<bool> _waitForWindow(RuangApp app, bool Function() valid) async {
    return _waitForPresentation(app, valid, requirePending: true);
  }

  // A foreground app activated by the editor path has no shelf pending item,
  // but it still needs the same decoded-and-painted frame barrier.
  Future<bool> _waitForDisplay(RuangApp app, bool Function() valid) async {
    return _waitForPresentation(app, valid, requirePending: false);
  }

  Future<bool> _waitForPresentation(
      RuangApp app, bool Function() valid, {required bool requirePending}) async {
    final images = gFFI.imageModel;
    final done = Completer<bool>();
    final linkEpoch = _link.epoch;
    final inputEpoch = _nav.inputEpoch;
    late final RuangPresentation target;
    late final RuangPresentationGuard guard;
    target = RuangPresentation(app.display, app.token, () {
      if (!done.isCompleted && guard.matches(images.ruangTarget)) {
        done.complete(true);
      }
    });
    guard = RuangPresentationGuard(
      target: target,
      token: app.token,
      display: app.display,
      linkEpoch: linkEpoch,
      inputEpoch: inputEpoch,
      readLinkEpoch: () => _link.epoch,
      readInputEpoch: () => _nav.inputEpoch,
      readDisplay: () => gFFI.ffiModel.pi.currentDisplay,
      pendingMatches: () =>
          !requirePending || identical(_quick.pendingApp, app),
      valid: valid,
    );
    final previous = images.ruangTarget;
    images.ruangTarget = target;
    void refresh() {
      if (!done.isCompleted && guard.matches(images.ruangTarget)) {
        sessionRefreshVideo(gFFI.sessionId, gFFI.ffiModel.pi);
      }
    }
    // Ask for the first frame on the next Flutter frame. Keep the delayed
    // request as a safety net for hosts that acknowledge the switch late.
    WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
    final fallback = Timer(const Duration(milliseconds: 160), refresh);
    var success = false;
    try {
      final painted = await done.future.timeout(
        const Duration(seconds: 2), onTimeout: () => false,
      );
      success = painted && guard.matches(images.ruangTarget);
      return success;
    } finally {
      fallback.cancel();
      // A timeout or failed validation may clean up its own target. Never
      // overwrite a newer A -> B -> A target that was installed meanwhile.
      guard.restoreIfNeeded(
        installed: images.ruangTarget,
        previous: previous,
        success: success,
        install: (restored) => images.ruangTarget = restored,
      );
    }
  }
}
