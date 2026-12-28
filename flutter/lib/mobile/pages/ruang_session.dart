part of 'remote_page.dart';

typedef _RuangPair = ({
  List<String> tokens,
  int share,
  int focus,
  bool stacked,
});

typedef _RuangSource = ({
  RuangApp app,
  RuangView view,
  Rect screen,
});

extension _RuangSession on _RemotePageState {
  bool get _ready =>
      mounted &&
      !gFFI.closed &&
      gFFI.id == widget.id &&
      gFFI.ffiModel.isPeerWindows &&
      gFFI.ffiModel.pi.isSet.value &&
      !gFFI.ffiModel.waitForFirstImage.value;
  bool get _allowed =>
      _ready &&
      !inputModel.isViewOnly &&
      !inputModel.isViewCamera &&
      inputModel.keyboardPerm &&
      inputModel.keyboardInputAllowed;
  bool get _roomBlocked =>
      _room &&
      (_localBusy || _restoring || _nav.blocked || _quick.busy || _appFit.busy ||
          _png.busy || !_ready);
  int get _caps {
    final value = gFFI.ffiModel.pi.platformAdditions['ruang_caps_v1'];
    return value is int && value >= 0 ? value : 0;
  }

  bool get _clipboard =>
      _allowed &&
      gFFI.ffiModel.permissions['clipboard'] != false &&
      !bind.sessionGetToggleOptionSync(
        sessionId: sessionId,
        arg: 'disable-clipboard',
      );
  // Windows uses its own full-resolution desktop. Only the optional
  // on-device cropper needs a decoded Flutter image.
  bool get _pcCapture =>
      _allowed &&
      !_barPaused &&
      !_nav.pending &&
      gFFI.ffiModel.permissions['screenshot'] != false;
  bool get _capture => _pcCapture && gFFI.imageModel.image != null;
  bool get _files =>
      _allowed &&
      gFFI.ffiModel.permissions['file'] != false &&
      bind.mainGetBuildinOption(key: 'disable-file-transfer') != 'Y';
  bool get _canInsert =>
      _clipboard &&
      !_nav.blocked &&
      (_caps == 0 || (_link.supports(8) && _typing.current?.verified == true));
  String _pref(String key) => bind.mainGetLocalOption(key: 'ruang-ipad-$key');
  void _save(String key, String value) =>
      unawaited(bind.mainSetLocalOption(key: 'ruang-ipad-$key', value: value));

  void _startRoom() {
    _room = true;
    _quick = RuangQuickApps();
    _fastTaps = _pref('fast-taps') != 'N';
    _assistSelection = _pref('selection-assist') != 'N';
    _smoothScroll = _pref('smooth-scroll') != 'N';
    _appBar = _pref('app-bar') != 'N';
    _barOnTop = _pref('bar-top') == 'Y';
    _keyboardBar = false;
    _quickTools = _pref('quick-tools') != 'N';
    _railCollapsed = _pref('rail-collapsed') == 'Y';
    _edgePosition = _pref('edge');
    _favorites = RuangChord.parse(_pref('keys'));
    _autoKeyboard = _pref('auto-keyboard') != 'N';
    _follow = _pref('follow') != 'N';
    _link = RuangLink(
      allowed: () => _room && _allowed,
      capabilities: () => _caps,
      send: (msg) => bind.sessionSendPointer(sessionId: sessionId, msg: msg),
    );
    gFFI.ffiModel.onRuangEvent = _link.accept;
    _appFit = RuangAppFit(
      _link,
      ready: () =>
          _room &&
          _allowed &&
          !_roomBlocked &&
          !_showEdit &&
          !_showBar.value &&
          !_showGestureHelp &&
          !isSpecialHoldDragActive &&
          !gFFI.chatModel.inputNode.hasFocus &&
          gFFI.chatModel.chatWindowOverlayEntry == null &&
          !gFFI.dialogManager.existing(_RuangOverlay.tag) &&
          ModalRoute.of(context)?.isCurrent == true &&
          _adaptive.mode != FitMode.resolution &&
          View.of(context).viewInsets.bottom == 0,
      visible: (rect) => _display(rect) == gFFI.ffiModel.pi.currentDisplay,
      present: _showFittedWindow,
      onFailure: _fitUnavailable,
      onForeground: _quick.foreground,
    );
    final saved = bind.mainGetPeerFlutterOptionSync(
      id: widget.id,
      k: RuangAppFit.option,
    );
    _fitChosen = saved.isNotEmpty;
    _appFit.setMode(
      RuangFitMode.values.firstWhere(
        (item) => item.name == saved,
        orElse: () => RuangFitMode.desktop,
      ),
    );
    final initialArea = gFFI.canvasModel.mobileCanvasSize;
    if (initialArea != null) _appFit.observe(initialArea);
    _quality = RuangQuality(gFFI);
    _typing = RuangTyping(
      _link,
      hardware: () async =>
          await const MethodChannel(
            'ruang/ipad',
          ).invokeMethod<bool>('hardwareKeyboard') ??
          false,
      ready: () =>
          _room &&
          _allowed &&
          !_roomBlocked &&
          !gFFI.chatModel.inputNode.hasFocus &&
          gFFI.chatModel.chatWindowOverlayEntry == null &&
          !gFFI.dialogManager.existing(_RuangOverlay.tag),
      onFocus: _onField,
    );
    _nav = RuangNavigation(
      gFFI,
      onSuspend: _suspendNavigation,
      onInterrupt: _selection.cancel,
      onPresented: (index) {
        final callback = _afterPresentation;
        _afterPresentation = null;
        callback?.call(index);
        _quick.clear();
        unawaited(_reloadBar());
      },
      canPreview: () =>
          _allowed &&
          gFFI.ffiModel.permissions['screenshot'] != false &&
          _quality.allowPreview &&
          PrivacyModeState.find(widget.id).value.isEmpty,
      scrollMomentum: _pref('momentum') != 'N',
    )..precisionAssist = _pref('precision') == 'Y';
    _png = RuangImagePaste(_link, allowed: () =>
        _room && !_barPaused && _clipboard &&
        gFFI.ffiModel.permissions['screenshot'] != false);
    _materials = RuangMaterials(
      clipboardLink: _link,
      canStageImage: () => _png.available,
      stageImage: (png) {
        if (!_png.stage(png)) return false;
        // The source app may itself have an editor focused. Require a new
        // deliberate click on the destination after leaving the preview.
        _typing.cancel();
        return true;
      },
      peerId: widget.id,
      forceRelay: widget.forceRelay,
      canInsert: () => _room && _canInsert,
      canReadClipboard: () => _room && _clipboard,
      manualTarget: () => _caps == 0,
      canInsertMultiline: () => false,
      insert: _insert,
      frame: () => gFFI.imageModel.image,
      canCapture: () => _room && _capture && !_nav.blocked,
      canTransfer: () => _room && _files,
      displayToken: () =>
          (_link.epoch, _nav.inputEpoch, gFFI.ffiModel.pi.currentDisplay),
    );
    _permitted = _allowed;
    _roomWorker = ever(gFFI.ffiModel.waitForFirstImage, (bool waiting) {
      if (!_room || !mounted) return;
      if (waiting) _invalidateRoom();
      _roomUpdate();
    });
    if (inputModel.relativeMouseMode.value)
      inputModel.setRelativeMouseMode(false);
    _roomUpdate(() => _showBar.value = false);
    unawaited(_reloadBar());
    _barRefresh = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_reloadBar()),
    );
  }

  void _checkRoom() {
    if (_png.hasImage && !_png.available) _png.clear();
    final pi = gFFI.ffiModel.pi;
    final displays = (
      pi.displays.map((d) => [d.x, d.y, d.width, d.height].join(',')).join('/'),
      _caps,
    );
    if ((_permitted && !_allowed) ||
        (_roomDisplays != null && _roomDisplays != displays)) {
      _invalidateRoom();
    }
    _roomDisplays = displays;
    _permitted = _allowed;
  }

  void _suspendNavigation() {
    if (!_room) return;
    _glide.stop();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    _typing.cancel();
    if (_showAfterPaste && !_restoring) _clearReturn();
    gFFI.canvasModel.ruangCaret = null;
    if (_showEdit) _hideRoomKeyboard();
  }

  void _invalidateRoom() {
    _clearReturn();
    _png.clear();
    _quick.clear();
    _minimizedTokens.clear();
    _canResize = false;
    _rotation?.cancel();
    _pairs.clear();
    _bookmark = null;
    _afterPresentation = null;
    _suspendNavigation();
    _typing.cancel(clear: true);
    _link.invalidate();
    _materials.stop();
    _quality.clear();
    _nav.clear();
  }

  void _roomLifecycle(AppLifecycleState state) {
    _barPaused = state != AppLifecycleState.resumed;
    if (_barPaused) {
      _barDrag = 0;
      _clearReturn();
      _png.clear();
    }
    _appFit.pause(_barPaused);
    if (!_barPaused) {
      unawaited(_reloadBar());
      return;
    }
    _quick.clear();
    _timer?.cancel();
    _typing.dismiss();
    _nav.interruptInput();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _materials.stop();
      _link.invalidate();
      _afterPresentation = null;
      _nav.clearPreviews();
      _typing.cancel(clear: true);
      _bookmark = null;
      _rotation?.cancel();
      if (_showEdit) _hideRoomKeyboard();
    }
  }

  void _endRoom() {
    _room = false;
    _barRefresh?.cancel();
    _barRelease?.cancel();
    _lastPickTimer?.cancel();
    _toggleLock?.cancel();
    _clearReturn();
    _quick.dispose();
    _localShield.dispose();
    _roomWorker?.dispose();
    _rotation?.cancel();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    gFFI.ffiModel.onRuangEvent = null;
    _typing.cancel(clear: true);
    _appFit.dispose();
    _png.dispose();
    _link.dispose();
    _materials.dispose();
    _quality.dispose();
    _nav.dispose();
  }

  void _primary() {
    if (!_room || _roomBlocked) return;
    _afterPresentation = null;
    gFFI.canvasModel.beginRuangFocus();
    if (!_showEdit) _timer?.cancel();
    unawaited(_typing.click());
    if (_showAfterPaste) _closeReturn();
    if (_png.hasImage || _showEdit) _roomUpdate();
  }

  void _onField(RuangField field, bool external) {
    if (!_room || _roomBlocked || !_allowed) return;
    final c = gFFI.canvasModel;
    if (!field.editable) {
      c.ruangCaret = null;
      if (field.state == 'protected') _bookmark = null;
      if (_showEdit &&
          (field.state == 'readonly' || field.state == 'protected'))
        _hideRoomKeyboard();
      _roomUpdate();
      return;
    }
    final pi = gFFI.ffiModel.pi;
    final display = pi.currentDisplay;
    final screen = pi.getDisplayRect(display);
    final pos = c.ruangCanvas?.save(c.scale, Offset(c.x, c.y));
    if (field.verified && !_quick.matches(field.token, display, RegExp('.'))) {
      unawaited(_reloadBar());
    }
    if (field.verified && screen != null && pos != null) {
      _bookmark = (view: pos, screen: screen, index: display);
    }
    c.ruangCaret =
        field.rect ??
        Rect.fromCenter(center: gFFI.cursorModel.offset, width: 1, height: 2);
    _roomUpdate();
    if (_roomKeyboardVisible) {
      c.revealRuangCaret();
    } else if (!_png.hasImage && !external && _autoKeyboard && field.canShowKeyboard) {
      _showRoomKeyboard();
    }
  }

  bool get _roomKeyboardVisible =>
      _showEdit &&
      (keyboardVisibilityController.isVisible ||
          View.of(context).viewInsets.bottom > 0);

  void _showRoomKeyboard() {
    if (!_room ||
        !_allowed ||
        _roomBlocked ||
        gFFI.chatModel.inputNode.hasFocus)
      return;
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    _glide.stop();
    _nav.stopMomentum();
    if (!_showEdit || !_mobileFocusNode.hasFocus) {
      _value = initText;
      _textController.value = TextEditingValue(
        text: _value,
        selection: TextSelection.collapsed(offset: _value.length),
      );
    }
    _roomUpdate(() {
      _showBar.value = false;
      _showEdit = true;
    });
    // Request the actual text input connection, including on repeated taps
    // when the node has focus but iPadOS dismissed its keyboard.
    final state = _roomEditor.currentState;
    if (state != null) {
      state.requestKeyboard();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_room && _showEdit && _allowed && !_roomBlocked) {
          _roomEditor.currentState?.requestKeyboard();
        }
      });
    }
  }

  void _hideRoomKeyboard() {
    _keyboardBar = false;
    _roomKeyboardReported = false;
    _typing.dismiss();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    gFFI.cursorModel.keyHelpToolsVisibilityChanged(null, false);
    _mobileFocusNode.unfocus();
    if (!_localBusy) _physicalFocusNode.requestFocus();
    _roomUpdate(() => _showEdit = false);
  }

  Future<bool> _insert(String text) async {
    if (!_room ||
        !_canInsert ||
        !_materials.active ||
        text.isEmpty ||
        text.contains(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]')))
      return false;
    if (_caps == 0) {
      await bind.sessionInputString(sessionId: sessionId, value: text);
      return true;
    }
    final field = _typing.current;
    if (field == null ||
        !await _typing.stillFocused(field) ||
        !_room ||
        !_canInsert ||
        !_materials.active ||
        !identical(_typing.current, field))
      return false;
    final reply = await _link.request('insert', {
      'text': text,
      'field': field.field,
      'token': field.token,
    });
    _typing.cancel();
    return reply != null;
  }

  Future<void> _disconnect() async {
    if (_room && (_materials.hasDrafts || _materials.transferring)) {
      var confirmed = false;
      await _modal((ctx) async {
        confirmed = await _materials.confirmDiscard(ctx);
      });
      if (!confirmed) return;
    }
    if (mounted && !gFFI.closed && gFFI.id == widget.id)
      clientClose(sessionId, gFFI);
  }

  bool _knownChat(RuangField field) =>
      field.verified && _quick.matches(
        field.token, gFFI.ffiModel.pi.currentDisplay,
        RegExp(r'^(Claude|Codex|ChatGPT)( [0-9]+)?$'),
      );

  // This is an explicit keyboard shortcut for a verified editor. It never
  // runs as a continuation of paste, app switching or focus detection.
  Future<void> _chatKey(RuangField field, {required bool submit}) async {
    if (!_room || _checkingChatKey || _barPaused) return;
    final input = _nav.inputEpoch, connection = _link.epoch;
    bool valid() => mounted && _room && !_barPaused && _canToggleBar && !_png.hasImage &&
        input == _nav.inputEpoch && connection == _link.epoch &&
        identical(_typing.current, field) && _knownChat(field) &&
        (!_textController.value.composing.isValid ||
            _textController.value.composing.isCollapsed);
    if (!valid()) return;
    _checkingChatKey = true;
    try {
      if (!await _typing.stillFocused(field) || !valid()) return;
      await bind.sessionInputKey(
        sessionId: sessionId, name: 'VK_RETURN', down: false, press: true,
        alt: false, ctrl: false, shift: !submit, command: false,
      );
    } finally {
      _checkingChatKey = false;
    }
  }

  void _chord(RuangChord key) {
    if (!_room || _selection.active || _quick.busy || _png.busy ||
        _appFit.touching) return;
    if (!_room || !_allowed || _localBusy || _nav.pending || _appFit.busy)
      return;
    if (_nav.blocked) _nav.close();
    if (const {RuangChord.copy, RuangChord.paste, RuangChord.undo,
        RuangChord.selectAll}.contains(key)) {
      _typing.dismiss();
    } else {
      _typing.cancel();
      gFFI.canvasModel.ruangCaret = null;
      if (_png.hasImage) _roomUpdate();
    }
    bind.sessionInputKey(
      sessionId: sessionId,
      name: key.key,
      down: false,
      press: true,
      alt: key.alt,
      ctrl: key.ctrl,
      shift: key.shift,
      command: false,
    );
  }

  Future<void> _modal(Future<void> Function(BuildContext) show) async {
    if (!mounted || _localBusy || _nav.pending) return;
    if (_nav.blocked) _nav.close();
    _localBusy = true;
    _glide.stop();
    _nav.stopMomentum();
    _typing.dismiss();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    if (_showEdit) _hideRoomKeyboard();
    _physicalFocusNode.unfocus();
    _roomUpdate();
    try {
      await show(context);
    } finally {
      _localBusy = false;
      if (mounted && _room) {
        _roomUpdate();
        unawaited(_reloadBar());
      }
    }
  }

  Future<void> _snipOnPC() async {
    // PrtSc opens the user's Windows snipper. It owns selection and the
    // resulting Windows clipboard. Never queue a picture, retry, or paste.
    if (!_room || !_pcCapture || _roomBlocked || _png.hasImage ||
        _selection.active || _appFit.touching || isSpecialHoldDragActive ||
        _checkingChatKey || _showBar.value || _showGestureHelp ||
        gFFI.chatModel.inputNode.hasFocus ||
        gFFI.chatModel.chatWindowOverlayEntry != null ||
        gFFI.dialogManager.existing(_RuangOverlay.tag) ||
        ModalRoute.of(context)?.isCurrent != true) return;
    _nav.stopMomentum();
    _suspendNavigation();
    _roomUpdate();
    final epoch = _link.epoch;
    try {
      await bind.sessionInputKey(
        sessionId: sessionId, name: 'VK_SNAPSHOT', down: false, press: true,
        alt: false, ctrl: false, shift: false, command: false,
      );
    } catch (_) {
      if (mounted && _room && !_barPaused && epoch == _link.epoch) {
        showToast(dockLabel('Could not send Print Screen.',
            'Print Screen gagal dikirim.'));
      }
    }
  }

  void _action(RuangAction action) {
    if (!_room || _roomBlocked || _selection.active || _appFit.touching) return;
    if ((action == RuangAction.paste || action == RuangAction.drafts ||
        action == RuangAction.copyToPad) &&
        _typing.current?.state == 'protected') {
      showToast(
        dockLabel(
          'Select a non-password field',
          'Pilih kolom selain kata sandi',
        ),
      );
      return;
    }
    switch (action) {
      case RuangAction.keyboard:
        if (_allowed)
          _roomKeyboardVisible ? _hideRoomKeyboard() : _showRoomKeyboard();
      case RuangAction.monitors:
        _nav.openMap();
      case RuangAction.apps:
        _nav.openApps();
      case RuangAction.backToInput:
        unawaited(_returnToInput());
      case RuangAction.controls:
        if (_showEdit) _hideRoomKeyboard();
        _roomUpdate(() => _showBar.value = true);
      case RuangAction.disconnect:
        unawaited(_disconnect());
      case RuangAction.settings:
        unawaited(_modal(_preferences));
      case RuangAction.layout:
        unawaited(_modal(_layout));
      case RuangAction.drafts:
        unawaited(_modal(_materials.showDrafts));
      case RuangAction.copyToPad:
        if (_clipboard && _link.supports(512)) unawaited(_modal(_materials.showCopy));
      case RuangAction.paste:
        _clearReturn();
        unawaited(_modal(_materials.showPaste));
      case RuangAction.capture:
        unawaited(_snipOnPC());
      case RuangAction.cropOnPad:
        if (_capture) unawaited(_modal(_captureWithSource));
      case RuangAction.drop:
        unawaited(_modal(_materials.showQuickDrop));
    }
  }

void _clearReturn() {
    _captureSerial++;
    _source = null;
    _pasteField = null;
    _showAfterPaste = false;
    _afterPasteTimer?.cancel();
  }

  void _closeReturn() {
    if (_room && mounted) _roomUpdate(_clearReturn);
  }

  // Snapshot the original desktop separately from the editable destination.
  // Opening the cropper clones the video frame synchronously, without waiting
  // on the host. A late window list may not replace a subsequent capture.
  Future<void> _captureWithSource(BuildContext page) async {
    _clearReturn();
    final serial = _captureSerial, epoch = _link.epoch;
    final pi = gFFI.ffiModel.pi;
    final display = pi.currentDisplay, screen = pi.getDisplayRect(pi.currentDisplay);
    final c = gFFI.canvasModel;
    final view = c.ruangCanvas?.save(c.scale, Offset(c.x, c.y));
    if (view != null && screen != null && _link.supports(2)) {
      unawaited(_link.request('windows').then((reply) {
        if (!_room || serial != _captureSerial || _link.epoch != epoch ||
            reply == null || reply['items'] is! List) return;
        final active = (reply['items'] as List).whereType<RuangReply>()
            .where((item) => item['active'] == true).firstOrNull;
        final app = _apps(reply).where((item) => item.display == display &&
            item.token == active?['token']).firstOrNull;
        if (app != null) {
          _roomUpdate(() => _source = (app: app, screen: screen, view: view));
        }
      }));
    }
    await _materials.showCapture(page);
    if (_room && serial == _captureSerial && !_png.hasImage) _clearReturn();
  }

  Future<void> _resumeTyping() async {
    final field = _pasteField;
    if (field == null || !_canToggleBar || _checkingChatKey) return;
    final serial = _captureSerial, epoch = _nav.inputEpoch;
    final focused = await _typing.stillFocused(field);
    if (!_room || !_canToggleBar || serial != _captureSerial ||
        epoch != _nav.inputEpoch) return;
    if (!focused || !identical(field, _typing.current)) {
      showToast(dockLabel('Tap the field again', 'Ketuk lagi kolomnya'));
      return;
    }
    _closeReturn();
    _showRoomKeyboard();
    gFFI.canvasModel.revealRuangCaret();
  }

  Future<void> _returnToSource() async {
    final source = _source;
    if (source == null || !_canToggleBar) return;
    final display = source.app.display;
    final serial = _captureSerial, connection = _link.epoch;
    _roomUpdate(() => _restoring = true);
    _nav.suspendForAppSwitch();
    final epoch = _nav.inputEpoch;
    bool valid() => _room && mounted && _allowed && !_barPaused &&
        connection == _link.epoch && serial == _captureSerial &&
        epoch == _nav.inputEpoch;
    _afterPasteTimer?.cancel();
    try {
      final live = await _loadApps();
      if (!valid()) return;
      final app = live.where((entry) => entry.display == display &&
          (source.app.windowId != null
              ? entry.windowId == source.app.windowId
              : entry.token == source.app.token)).firstOrNull;
      if (app == null || gFFI.ffiModel.pi.getDisplayRect(display) != source.screen) {
        showToast(dockLabel('Choose the source window again', 'Pilih lagi jendela asal'));
        _nav.openApps();
        return;
      }
      final target = await _activateApp(app.token, display: display);
      if (!valid() || target == null) return;
      void restore(int index) {
        if (index == display && _room && _allowed && connection == _link.epoch &&
            gFFI.ffiModel.pi.getDisplayRect(display) == source.screen) {
          gFFI.canvasModel.applyRuangView(source.view);
        }
      }
      if (target == gFFI.ffiModel.pi.currentDisplay) {
        restore(target);
      } else {
        final fit = _afterPresentation;
        _afterPresentation = (index) {
          fit?.call(index);
          restore(index);
        };
        _nav.switchTo(target);
      }
      _clearReturn();
    } finally {
      if (_room) {
        _roomUpdate(() => _restoring = false);
        if (_showAfterPaste) {
          _afterPasteTimer = Timer(const Duration(seconds: 18), _closeReturn);
        }
      }
    }
  }

  Widget _afterPasteBar() {
    final l = dockLabel;
    final compact = MediaQuery.sizeOf(context).width < 470;
    Widget item(IconData icon, String label, VoidCallback onTap) => Flexible(
      child: Tooltip(
        message: label,
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xffd2ceff),
            minimumSize: const Size(48, 44),
          ),
          onPressed: onTap,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 19),
            if (!compact) ...[
              const SizedBox(width: 7),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ]),
        ),
      ),
    );
    return TextFieldTapRegion(child: Material(
      color: const Color(0xf5191c26),
      elevation: 6,
      shape: const StadiumBorder(side: BorderSide(color: Colors.white24)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 14),
        Tooltip(
          message: l('Check the attachment on PC', 'Periksa lampiran di PC'),
          child: const Icon(Icons.check_circle_rounded, color: Color(0xff9be6c7), size: 20),
        ),
        if (_source != null)
          item(Icons.undo_rounded, l('Back to source', 'Kembali ke sumber'), _returnToSource),
        item(Icons.keyboard_rounded, l('Resume typing', 'Lanjut mengetik'), _resumeTyping),
        IconButton(
          tooltip: l('Dismiss', 'Tutup'), onPressed: _closeReturn,
          icon: const Icon(Icons.close_rounded, size: 20, color: Colors.white70),
        ),
      ]),
    ));
  }

  Future<void> _sendImage({required bool paste}) async {
    if (!_room || _roomBlocked || _selection.active || _appFit.touching ||
        !_png.available || !_capture || isSpecialHoldDragActive) return;
    final field = paste ? _typing.current : null;
    if (paste && field?.verified != true) return;
    final epoch = _nav.inputEpoch;
    final display = gFFI.ffiModel.pi.currentDisplay;
    _glide.stop();
    _nav.stopMomentum();
    final result = await _png.send(
      field: field,
      recheck: _typing.stillFocused,
      current: () => _room && !_barPaused && !_localBusy && !_nav.blocked &&
          !_quick.busy && !_appFit.busy && _nav.inputEpoch == epoch &&
          gFFI.ffiModel.pi.currentDisplay == display &&
          (!paste || identical(_typing.current, field)),
    );
    if (!_room || !mounted || _barPaused || result == ImageDelivery.cancelled)
      return;
    if (result == ImageDelivery.pasted && field != null &&
        _nav.inputEpoch == epoch && identical(_typing.current, field)) {
      _pasteField = field;
      _roomUpdate(() => _showAfterPaste = true);
      _afterPasteTimer?.cancel();
      _afterPasteTimer = Timer(const Duration(seconds: 18), _closeReturn);
      return;
    }
    showToast(switch (result) {
      ImageDelivery.pasted => dockLabel(
          'Paste sent. Check the attachment.', 'Periksa lampiran di PC.'),
      ImageDelivery.copied => dockLabel(
          'Image copied. Tap a field, then Paste PC.',
          'Gambar disalin. Ketuk kolom, lalu Tempel PC.'),
      ImageDelivery.refocus => dockLabel(
          'Tap the field again or use Copy to PC.',
          'Ketuk ulang kolom atau pilih Salin ke PC.'),
      ImageDelivery.interrupted => dockLabel(
          'Upload interrupted. Try again.', 'Transfer terputus. Coba lagi.'),
      _ => dockLabel('Check the PC before trying again.',
          'Cek PC sebelum mencoba lagi.'),
    });
  }

  Widget _withRoom(Widget child) {
    if (!_room) return child;
    // Subscribe above Scaffold, which removes the keyboard inset in its body.
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return ListenableBuilder(
      listenable: Listenable.merge([_nav, _appFit, _quick, _png, _localShield]),
      child: child,
      builder: (context, body) {
        Widget temporaryStrip(Widget content) => _selection.guard(
          _localShield.watch(context, content),
        );
        final blocked = _roomBlocked;
        final apps = _link.supports(2);
        final layout = _link.supports(64);
        final showDock = apps && _ready && !_showBar.value && !_showGestureHelp &&
            !_localBusy && !_nav.blocked;
        final expanded = _appBar && (!hasKeyboard || _keyboardBar);
        final field = _typing.current;
        final chat = !blocked && !_png.hasImage &&
            MediaQuery.sizeOf(context).width >= 240 &&
            field != null && _knownChat(field) ? field : null;
        final returnBar = _showAfterPaste && showDock && !blocked && !_png.hasImage;
        final top = _barOnTop && !_png.hasImage && !returnBar;
        final safe = MediaQuery.viewPaddingOf(context);
        // Scaffold already shrinks for the keyboard. Keep the desktop's
        // coordinate system independent of both the dock and its restore tab.
        final bottom = hasKeyboard ? 6.0 : safe.bottom + 30;
        final dockHeight = expanded ? RuangAppBar.height : RuangAppTab.height;
        final edgeGap = showDock ? dockHeight + 5 : 0.0;
        final travel = (MediaQuery.sizeOf(context).height - safe.top - 6 -
            bottom - dockHeight - View.of(context).viewInsets.bottom /
            View.of(context).devicePixelRatio).clamp(0.0, double.infinity).toDouble();
        return Stack(
          fit: StackFit.expand,
          children: [
            RuangInputGate(
              blocked: blocked,
              onResume: () {
                if (!_room ||
                    !_allowed ||
                    _roomBlocked ||
                    _showEdit ||
                    gFFI.chatModel.inputNode.hasFocus ||
                    gFFI.chatModel.chatWindowOverlayEntry != null ||
                    gFFI.dialogManager.existing(_RuangOverlay.tag) ||
                    ModalRoute.of(context)?.isCurrent != true)
                  return;
                _physicalFocusNode.requestFocus();
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Listener(
                    onPointerDown: (e) => _appFit.touch(e.pointer, true),
                    onPointerUp: (e) => _appFit.touch(e.pointer, false),
                    onPointerCancel: (e) => _appFit.touch(e.pointer, false),
                    child: body!,
                  ),
                  RuangKeyboardInput(
                    editor: _roomEditor,
                    controller: _textController,
                    focus: _mobileFocusNode,
                    onChanged: handleSoftKeyboardInput,
                  ),
                ],
              ),
            ),
            if (showDock)
              Positioned(
                top: top ? safe.top + 6 : null,
                bottom: top ? null : bottom,
                left: safe.left + 8,
                right: safe.right + 8,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Align(
                      alignment: Alignment.centerRight,
                      heightFactor: 1,
                      child: Transform.translate(
                        offset: Offset(0, expanded
                            ? _barDrag.clamp(-travel, travel).toDouble() : 0),
                        child: _selection.guard(
                          expanded ? _buildBar(layout, chat, travel) : RuangAppTab(
                            key: ValueKey(chat),
                            onNewline: chat == null ? null
                                : () => unawaited(_chatKey(chat, submit: false)),
                            onSubmit: chat == null ? null
                                : () => unawaited(_chatKey(chat, submit: true)),
                            dockedTop: top,
                            onShow: blocked ? null : _showAppBar,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (returnBar)
              Positioned(
                top: safe.top + 6, left: safe.left + 8, right: safe.right + 8,
                child: Center(child: temporaryStrip(_afterPasteBar())),
              ),
            if (_ready && _png.hasImage && !_localBusy && !_nav.blocked &&
                !_quick.busy && !_appFit.busy && !_showBar.value && !_showGestureHelp)
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top + 8,
                left: 12, right: 12,
                child: Center(child: temporaryStrip(RuangImageStrip(
                  image: _png,
                  verified: _typing.current?.verified == true,
                  onCopy: () => unawaited(_sendImage(paste: false)),
                  onPaste: () => unawaited(_sendImage(paste: true)),
                ))),
              ),
            if (_ready && !blocked && !_png.hasImage && !_showBar.value && !_showGestureHelp)
              _selection.guard(Padding(
                padding: EdgeInsets.only(top: returnBar ? 64 : top && showDock ? edgeGap + 6 : 0),
                child: RuangEdge(
                quickTools: _quickTools,
                collapsed: _railCollapsed,
                onCollapse: (value) {
                  _railCollapsed = value;
                  _save('rail-collapsed', value ? 'Y' : 'N');
                },
                canCopyToPad: _clipboard && _link.supports(512),
                bottomReserve: !top && showDock ? bottom + edgeGap : 0,
                onAction: _action,
                onChord: _chord,
                canType: _allowed,
                onActivity: () {
                  _glide.stop();
                  _nav.stopMomentum();
                  _typing.dismiss();
                },
                keyboard: _roomKeyboardVisible,
                automatic: _link.supports(1) ? _autoKeyboard : null,
                position: _edgePosition,
                favorites: _favorites,
                hasApps: apps,
                canReturn: _typing.bookmark != null,
                multiple: gFFI.ffiModel.pi.displays.length > 1,
                pair: layout,
                canCapture: _pcCapture,
                canCropOnPad: _capture,
                protectSnip: (button) => _localShield.watch(context, button),
                canTransfer: _files,
                canPaste: _clipboard,
                onPosition: (value) {
                  _edgePosition = value;
                  _save('edge', value);
                },
              ))),
            if (!_png.hasImage && !returnBar && _localShield.rect != null)
              Positioned.fromRect(
                rect: _localShield.rect!,
                child: _selection.guard(const TextFieldTapRegion(
                  child: AbsorbPointer(child: SizedBox.expand()),
                )),
              ),
            if (_ready)
              RuangOverview(
                navigation: _nav,
                loadApps: apps ? _loadApps : null,
                activateApp: apps ? _activateApp : null,
                fitAvailable: _appFit.supported,
                onAltTab: _allowed ? () => _chord(RuangChord.switchApp) : null,
                onLayout: layout ? () => _modal(_layout) : null,
              ),
          ],
        );
      },
    );
  }

  int? _display(Rect? target) {
    final pi = gFFI.ffiModel.pi;
    return ruangDisplayFor(target, [
      for (var i = 0; i < pi.displays.length; i++) pi.getDisplayRect(i),
    ]);
  }

  List<RuangApp> _apps(RuangReply? response) {
    final list = response?['items'];
    if (list is! List) return [];
    final result = <RuangApp>[];
    final seen = <String>{};
    for (final item in list.take(64)) {
      if (item is! RuangReply) continue;
      final token = RuangField.validToken(item['token']);
      final label = item['label'];
      final display = _display(RuangField.readBounds(item));
      if (display == null ||
          token == null ||
          !seen.add(token) ||
          label is! String ||
          label.isEmpty ||
          label.length > 100)
        continue;
      result.add(RuangApp(token: token, label: label, display: display,
          windowId: RuangField.validToken(item['windowId']),
          minimized: item['minimized'] == true));
    }
    _minimizedTokens
      ..clear()
      ..addAll(result.where((a) => a.minimized).map((a) => a.token));
    return result;
  }

  Future<List<RuangApp>> _loadApps() async =>
      _apps(await _link.request('windows'));
  void _fitUnavailable() {
    showToast(
      dockLabel(
        'Could not fit window. Check the PC layout permission or choose another window.',
        'Jendela belum bisa disesuaikan. Cek izin tata letak di PC atau pilih jendela lain.',
      ),
    );
  }

  void _showFittedWindow(Rect rect) {
    _glide.stop();
    _nav.stopMomentum();
    _typing.cancel();
    gFFI.canvasModel.ruangCaret = null;
    gFFI.canvasModel.fitRuangWindow(rect);
  }

  Future<int?> _activateApp(String token, {int? display}) async {
    final epoch = _nav.inputEpoch;
    final generation = _link.epoch;
    final current = gFFI.ffiModel.pi.currentDisplay;
    final fromShelf = _nav.showingApps;
    bool valid() =>
        _room &&
        _allowed && !_barPaused &&
        generation == _link.epoch &&
        epoch == _nav.inputEpoch &&
        (!fromShelf || _nav.showingApps);
    if (display != null && display != current) {
      if (!_nav.canSwitch) return null;
      if (!_follow) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(dockLabel('Switch monitor?', 'Pindah monitor?')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(dockLabel('Cancel', 'Batal')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  dockLabel(
                    'View and activate on M${display + 1}',
                    'Lihat dan aktifkan di M${display + 1}',
                  ),
                ),
              ),
            ],
          ),
        );
        if (!valid() || accepted != true) return null;
      }
    }
    final fit = _appFit.enabled;
    if (fit && _minimizedTokens.contains(token)) {
      final restored = await _link.request('activate', {'token': token});
      final screen = _display(RuangField.readBounds(restored ?? {}));
      if (!valid() || screen == null || (display != null && screen != display)) {
        return null;
      }
    }
    final rect = fit ? await _appFit.fit(token) : RuangField.readBounds(
        await _link.request('activate', {'token': token}) ?? {});
    if (!valid()) return null;
    final target = _display(rect);
    if (rect == null || target == null ||
        (display != null && target != display)) {
      if (fit) _fitUnavailable();
      return null;
    }
    if (target == current) {
      if (fit) _showFittedWindow(rect);
      if (!await _waitForWindow(target, valid)) {
        if (valid() && !fromShelf) _nav.openApps();
        return null;
      }
      _quick.foreground(token);
    } else if (fit) {
      _afterPresentation = (index) {
        if (index == target && _room && generation == _link.epoch && _allowed) {
          _showFittedWindow(rect);
        }
      };
    }
    return target;
  }

  Future<void> _returnToInput() async {
    final previous = _typing.bookmark;
    final spot = _bookmark;
    if (previous == null || spot == null || !_allowed) return;
    if (spot.index != gFFI.ffiModel.pi.currentDisplay && !_nav.canSwitch)
      return;
    _suspendNavigation();
    final generation = _link.epoch;
    _roomUpdate(() => _restoring = true);
    final int? target;
    try {
      target = await _activateApp(previous.token!, display: spot.index);
    } finally {
      if (_room) _roomUpdate(() => _restoring = false);
    }
    if (!_room || !_allowed || _roomBlocked || generation != _link.epoch)
      return;
    if (target == null ||
        target != spot.index ||
        gFFI.ffiModel.pi.getDisplayRect(target) != spot.screen) {
      showToast(dockLabel('Select the field again', 'Pilih ulang kolomnya'));
      return;
    }
    Future<void> restore(int index) async {
      if (index != target || generation != _link.epoch || _roomBlocked) return;
      if (!await _typing.stillFocused(previous)) {
        if (_room && _allowed)
          showToast(dockLabel('Tap the field again', 'Ketuk lagi kolomnya'));
        return;
      }
      if (!_room || !_allowed || _roomBlocked || generation != _link.epoch)
        return;
      if (!_appFit.enabled) gFFI.canvasModel.applyRuangView(spot.view);
      _typing.current = previous;
      gFFI.canvasModel.ruangCaret = previous.rect;
      _roomUpdate();
    }

    if (target == gFFI.ffiModel.pi.currentDisplay) {
      await restore(target);
    } else {
      final fit = _appFit.enabled ? _afterPresentation : null;
      _afterPresentation = (index) {
        fit?.call(index);
        unawaited(restore(index));
      };
      _nav.switchTo(target);
    }
  }

  void _onTabletOrientation(Orientation value) {
    final previous = _tabletOrientation;
    _tabletOrientation = value;
    if (previous == null || previous == value || !_rotatePair) return;
    final index = gFFI.ffiModel.pi.currentDisplay;
    final pair = _pairs[index];
    if (pair == null || pair.tokens.length != 2) return;
    _rotation?.cancel();
    _rotation = Timer(const Duration(milliseconds: 450), () async {
      if (!_room ||
          _roomBlocked ||
          !_rotatePair ||
          !_allowed ||
          _pairs[index] != pair ||
          gFFI.ffiModel.pi.currentDisplay != index ||
          _showEdit)
        return;
      final apps = await _loadApps();
      if (!_room ||
          _roomBlocked ||
          !_rotatePair ||
          _pairs[index] != pair ||
          !pair.tokens.every(
            (t) => apps.any((a) => a.token == t && a.display == index),
          ))
        return;
      await _arrange(index, (
        tokens: pair.tokens,
        share: pair.share,
        focus: pair.focus,
        stacked: value == Orientation.portrait,
      ));
    });
  }

  Future<void> _arrange(int index, _RuangPair pair) async {
    if (!_allowed || !_link.supports(64)) return;
    final reply = await _link.request('arrange', {
      'tokens': pair.tokens,
      'share': pair.share,
      'focus': pair.focus,
      'stacked': pair.stacked,
    });
    if (!_room || !_allowed) return;
    if (reply == null) {
      showToast(
        dockLabel('Check window access on the PC', 'Cek akses jendela di PC'),
      );
      return;
    }
    if (pair.tokens.isEmpty) {
      _pairs.clear();
      _rotatePair = false;
      _nav.reset();
      return;
    }
    final rect = RuangField.readBounds(reply);
    if (rect == null || _display(rect) != index) return;
    _pairs[index] = pair;
    void fit(int current) {
      final c = gFFI.canvasModel;
      final screen = gFFI.ffiModel.pi.getDisplayRect(current);
      final bounds = c.ruangCanvas;
      if (index != current || screen == null || bounds == null || rect.isEmpty)
        return;
      final center = rect.center - screen.topLeft;
      final sx = bounds.area.width / rect.width,
          sy = bounds.area.height / rect.height;
      c.applyRuangView((
        center: Offset(center.dx / screen.width, center.dy / screen.height),
        zoom: (sx < sy ? sx : sy) / bounds.fit,
      ));
    }

    if (index == gFFI.ffiModel.pi.currentDisplay) {
      fit(index);
    } else {
      _afterPresentation = fit;
      _nav.switchTo(index);
    }
  }

  Future<void> _layout(BuildContext page) async {
    final reply = await _link.request('windows');
    if (!_room || !_allowed || !page.mounted) return;
    if (_appFit.supported) {
      if (reply == null) {
        _fitUnavailable();
        return;
      }
      final choice = await showDialog<String>(
        context: page,
        builder: (_) => RuangFitPicker(
          mode: _appFit.mode,
          allowed: reply['layoutAllowed'] == true,
        ),
      );
      if (choice == null || !_room || !page.mounted || !_appFit.supported)
        return;
      final classic = choice == 'layout';
      final mode = RuangFitMode.values.firstWhere(
        (item) => item.name == choice,
        orElse: () => RuangFitMode.desktop,
      );
      if (mode != RuangFitMode.desktop &&
          _adaptive.mode == FitMode.resolution) {
        showToast(
          dockLabel(
            'Turn off adaptive monitor resolution first.',
            'Matikan resolusi adaptif monitor lebih dulu.',
          ),
        );
        return;
      }
      if ((!classic || _appFit.enabled) &&
          reply['arranged'] == true &&
          (mode == RuangFitMode.desktop || _pairs.isNotEmpty)) {
        final restored = await _link.request('arrange', {'tokens': <String>[]});
        if (!_room || !page.mounted || !_appFit.supported) return;
        if (restored == null) {
          _fitUnavailable();
          return;
        }
        _pairs.clear();
        _rotatePair = false;
        reply['arranged'] = false;
      }
      _fitChosen = true;
      _appFit.setMode(mode);
      bind.mainSetPeerFlutterOptionSync(
        id: widget.id,
        k: RuangAppFit.option,
        v: mode.name,
      );
      if (mode == RuangFitMode.desktop && !classic) _nav.fill();
      if (choice == RuangFitMode.adaptive.name) _nav.openApps();
      if (mode == RuangFitMode.automatic) {
        showToast(
          dockLabel(
            'Automatic · follows the active window on this monitor',
            'Otomatis · mengikuti jendela aktif di monitor ini',
          ),
        );
      }
      if (!classic) return;
    }
    final apps = _apps(reply);
    final l = dockLabel;
    final restore = reply?['arranged'] == true;
    final allowed = reply?['layoutAllowed'] == true;
    if (!allowed && !restore) {
      showToast(
        l(
          'Allow iPad layouts in Ruang on the PC',
          'Aktifkan “Izinkan tata letak dari iPad” di Ruang PC',
        ),
      );
      return;
    }
    final index = gFFI.ffiModel.pi.currentDisplay;
    final pair = _pairs[index];
    final local = apps.where((a) => a.display == index).toList();
    String? match(int i) =>
        pair != null &&
            i < pair.tokens.length &&
            local.any((a) => a.token == pair.tokens[i])
        ? pair.tokens[i]
        : null;
    String? a = match(0) ?? (local.isEmpty ? null : local.first.token);
    String? b = match(1);
    if (b == a) b = null;
    var share = pair?.share ?? 60;
    var rotate = _rotatePair;
    final orient = _tabletOrientation;
    final result = await showDialog<int>(
      context: page,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget select(String? value, bool second) => DropdownButton<String>(
            isExpanded: true,
            value: value ?? '',
            items: [
              if (second)
                DropdownMenuItem(
                  value: '',
                  child: Text(l('One window', 'Satu jendela')),
                ),
              for (final app in local)
                if (!second || app.token != a)
                  DropdownMenuItem(
                    value: app.token,
                    child: Text(app.label, overflow: TextOverflow.ellipsis),
                  ),
            ],
            onChanged: (next) => update(() {
              if (second) {
                b = next == '' ? null : next;
              } else {
                a = next;
                if (b == a) b = null;
              }
            }),
          );
          return AlertDialog(
            title: Text(
              l('Arrange on monitor', 'Atur di monitor') + ' ${index + 1}',
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 390,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (local.isEmpty || !allowed)
                      Text(
                        l('No available windows', 'Tidak ada jendela tersedia'),
                      )
                    else ...[
                      select(a, false),
                      select(b, true),
                      if (b != null) ...[
                        Text(
                          '$share / ${100 - share}',
                          textAlign: TextAlign.center,
                        ),
                        Slider(
                          value: share.toDouble(),
                          min: 20,
                          max: 80,
                          divisions: 12,
                          onChanged: (v) => update(() => share = v.round()),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            l('Follow iPad rotation', 'Ikuti rotasi iPad'),
                          ),
                          value: rotate,
                          onChanged: (v) => update(() => rotate = v),
                        ),
                        Row(
                          children: [
                            for (final i in [0, 1])
                              Expanded(
                                child: TextButton(
                                  onPressed: () => Navigator.pop(ctx, i),
                                  child: Text(
                                    local
                                        .firstWhere(
                                          (app) =>
                                              app.token == (i == 0 ? a : b),
                                        )
                                        .label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                    Text(
                      l(
                        'Changes real windows on the PC. Restore before switching pairs.',
                        'Mengubah jendela asli di PC. Pulihkan sebelum ganti pasangan.',
                      ),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (restore)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, -2),
                  child: Text(l('Restore', 'Pulihkan')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l('Cancel', 'Batal')),
              ),
              if (a != null && allowed)
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, -1),
                  child: Text(
                    b == null
                        ? l('Fit window', 'Pas jendela')
                        : l('Show both', 'Tampilkan berdua'),
                  ),
                ),
            ],
          );
        },
      ),
    );
    if (result == null ||
        !_room ||
        !_allowed ||
        gFFI.ffiModel.pi.currentDisplay != index)
      return;
    final tokens = result == -2
        ? <String>[]
        : [if (a != null) a!, if (b != null) b!];
    _rotatePair = rotate && tokens.length == 2;
    await _arrange(index, (
      tokens: tokens,
      share: share,
      focus: result == -2 ? -1 : result,
      stacked: _rotatePair && orient == Orientation.portrait,
    ));
  }

  Future<void> _preferences(BuildContext page) async {
    final l = dockLabel;
    await showDialog<void>(
      context: page,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget toggle(
            String title,
            bool selected,
            ValueChanged<bool> set, {
            bool enabled = true,
          }) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            value: selected,
            onChanged: !enabled ? null : (v) => update(() => set(v)),
          );
          return AlertDialog(
            title: Text(l('Shortcuts & gestures', 'Pintasan & gestur')),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l('Choose up to six', 'Pilih hingga enam')),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final key in RuangChord.values)
                          FilterChip(
                            label: Text(key.title),
                            selected: _favorites.contains(key),
                            onSelected: (v) => update(() {
                              if (v && _favorites.length < 6)
                                _favorites.add(key);
                              if (!v && _favorites.length > 1)
                                _favorites.remove(key);
                              _save(
                                'keys',
                                _favorites.map((e) => e.name).join(','),
                              );
                            }),
                          ),
                      ],
                    ),
                    const Divider(),
                    toggle(
                      l('Automatic keyboard', 'Keyboard otomatis'),
                      _link.supports(1) && _autoKeyboard,
                      (v) {
                        _autoKeyboard = v;
                        _save('auto-keyboard', v ? 'Y' : 'N');
                      },
                      enabled: _link.supports(1),
                    ),
                    if (!_link.supports(1))
                      Text(
                        l(
                          'Connect to Ruang 77 or later on the PC. The side keyboard works manually.',
                          'Gunakan Ruang 77 atau lebih baru di PC. Ikon keyboard di tepi tetap bisa dipakai manual.',
                        ),
                      ),
                    if (_link.supports(2))
                      toggle(
                        l('Follow selected app', 'Ikuti aplikasi pilihan'),
                        _follow,
                        (v) {
                          _follow = v;
                          _save('follow', v ? 'Y' : 'N');
                        },
                      ),
                    if (_link.supports(2))
                      toggle(
                        l('App bar', 'Bilah aplikasi'),
                        _appBar,
                        _setAppBar,
                      ),
                    toggle(
                      l('Shortcut column', 'Kolom pintasan'),
                      _quickTools,
                      (v) {
                        _quickTools = v;
                        _save('quick-tools', v ? 'Y' : 'N');
                      },
                    ),
                    toggle(
                      l('Instant tap', 'Ketuk instan'),
                      _fastTaps,
                      (v) {
                        _fastTaps = v;
                        _save('fast-taps', v ? 'Y' : 'N');
                        _interactionPrefs.value++;
                      },
                    ),
                    toggle(
                      l('Two-finger selection assist', 'Bantu seleksi dua jari'),
                      _assistSelection && _fastTaps,
                      (v) {
                        _assistSelection = v;
                        _save('selection-assist', v ? 'Y' : 'N');
                        _interactionPrefs.value++;
                      },
                      enabled: _fastTaps,
                    ),
                    Text(
                      _fastTaps
                          ? l('While dragging, hold a second finger down to reposition the first.',
                              'Saat menyeret, tahan jari kedua agar jari pertama bisa dipindahkan.')
                          : l('Turn on Instant tap to use selection assist.',
                              'Aktifkan Ketuk instan untuk bantuan seleksi.'),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    toggle(
                      l('Smooth scrolling', 'Gulir halus'),
                      _smoothScroll,
                      (v) {
                        _nav.stopMomentum();
                        _smoothScroll = v;
                        _save('smooth-scroll', v ? 'Y' : 'N');
                        _interactionPrefs.value++;
                      },
                    ),
                    toggle(
                      l('Scroll momentum', 'Momentum gulir'),
                      _nav.scrollMomentum,
                      (v) {
                        _nav.stopMomentum();
                        _nav.scrollMomentum = v;
                        _save('momentum', v ? 'Y' : 'N');
                      },
                    ),
                    toggle(
                      l(
                        'Slow pointer for precision',
                        'Perlambat untuk presisi',
                      ),
                      _nav.precisionAssist,
                      (v) {
                        _nav.precisionAssist = v;
                        _save('precision', v ? 'Y' : 'N');
                      },
                    ),
                    toggle(
                      l(
                        'Pause previews on slow links',
                        'Jeda cuplikan saat koneksi lambat',
                      ),
                      _quality.enabled,
                      _quality.enable,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l('Done', 'Selesai')),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Select by overlap in physical Windows coordinates. Empty desktop space
/// between staggered displays does not belong to a monitor.
int? ruangDisplayFor(Rect? target, List<Rect?> monitors) {
  if (target == null || !target.isFinite || target.isEmpty) return null;
  double largest = 0;
  int? best;
  for (var i = 0; i < monitors.length; i++) {
    final r = monitors[i];
    if (r == null || !r.isFinite || !target.overlaps(r)) continue;
    final overlap = target.intersect(r);
    final area = overlap.width * overlap.height;
    if (area > largest) {
      largest = area;
      best = i;
    }
  }
  return best;
}
