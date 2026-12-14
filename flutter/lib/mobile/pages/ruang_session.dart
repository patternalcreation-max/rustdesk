part of 'remote_page.dart';

typedef _RuangPair = ({
  List<String> tokens,
  int share,
  int focus,
  bool stacked,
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
      _room && (_localBusy || _nav.blocked || _appFit.busy || !_ready);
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
  bool get _capture =>
      _allowed &&
      gFFI.imageModel.image != null &&
      !_nav.pending &&
      gFFI.ffiModel.permissions['screenshot'] != false;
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
    );
    final saved = bind.mainGetPeerFlutterOptionSync(
      id: widget.id,
      k: RuangAppFit.option,
    );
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
      onPresented: (index) {
        final callback = _afterPresentation;
        _afterPresentation = null;
        callback?.call(index);
      },
      canPreview: () =>
          _allowed &&
          gFFI.ffiModel.permissions['screenshot'] != false &&
          _quality.allowPreview &&
          PrivacyModeState.find(widget.id).value.isEmpty,
      scrollMomentum: _pref('momentum') == 'Y',
    )..precisionAssist = _pref('precision') == 'Y';
    _materials = RuangMaterials(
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
  }

  void _checkRoom() {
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
    gFFI.canvasModel.ruangCaret = null;
    if (_showEdit) _hideRoomKeyboard();
  }

  void _invalidateRoom() {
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
    _appFit.pause(state != AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) return;
    _timer?.cancel();
    _typing.dismiss();
    _nav.stopMomentum();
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
    _roomWorker?.dispose();
    _rotation?.cancel();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    gFFI.ffiModel.onRuangEvent = null;
    _typing.cancel(clear: true);
    _appFit.dispose();
    _link.dispose();
    _materials.dispose();
    _quality.dispose();
    _nav.dispose();
  }

  void _primary() {
    if (!_room || _roomBlocked) return;
    _afterPresentation = null;
    gFFI.canvasModel.ruangCaret = null;
    if (!_showEdit) _timer?.cancel();
    unawaited(_typing.click());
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
    if (field.verified && screen != null && pos != null) {
      _bookmark = (view: pos, screen: screen, index: display);
    }
    c.ruangCaret =
        field.rect ??
        Rect.fromCenter(center: gFFI.cursorModel.offset, width: 1, height: 2);
    _roomUpdate();
    if (_roomKeyboardVisible) {
      c.revealRuangCaret();
    } else if (!external && _autoKeyboard && field.canShowKeyboard) {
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

  void _chord(RuangChord key) {
    if (!_room || !_allowed || _localBusy || _nav.pending || _appFit.busy)
      return;
    if (_nav.blocked) _nav.close();
    _typing.cancel();
    gFFI.canvasModel.ruangCaret = null;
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
      }
    }
  }

  void _action(RuangAction action) {
    if (!_room || _roomBlocked) return;
    if ((action == RuangAction.paste || action == RuangAction.drafts) &&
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
      case RuangAction.paste:
        unawaited(_modal(_materials.showPaste));
      case RuangAction.capture:
        unawaited(_modal(_materials.showCapture));
      case RuangAction.drop:
        unawaited(_modal(_materials.showQuickDrop));
    }
  }

  Widget _withRoom(Widget child) {
    if (!_room) return child;
    return ListenableBuilder(
      listenable: Listenable.merge([_nav, _appFit]),
      child: child,
      builder: (context, body) {
        final blocked = _roomBlocked;
        final apps = _link.supports(2);
        final layout = _link.supports(64);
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
            if (_ready && !blocked && !_showBar.value && !_showGestureHelp)
              RuangEdge(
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
                canCapture: _capture,
                canTransfer: _files,
                canPaste: _clipboard,
                onPosition: (value) {
                  _edgePosition = value;
                  _save('edge', value);
                },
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
      result.add(RuangApp(token: token, label: label, display: display));
    }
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
    if (_appFit.enabled) {
      final generation = _link.epoch;
      final current = gFFI.ffiModel.pi.currentDisplay;
      final fromShelf = _nav.showingApps;
      bool valid() =>
          _room &&
          _allowed &&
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
      final rect = await _appFit.fit(token);
      if (!valid()) return null;
      final target = _display(rect);
      if (rect == null ||
          target == null ||
          (display != null && target != display)) {
        _fitUnavailable();
        return null;
      }
      if (target == current) {
        _showFittedWindow(rect);
      } else {
        _afterPresentation = (index) {
          if (index == target &&
              _room &&
              generation == _link.epoch &&
              _allowed) {
            _showFittedWindow(rect);
          }
        };
      }
      return target;
    }
    final response = await _link.request('activate', {'token': token});
    if (response == null || !_room || !_allowed || epoch != _nav.inputEpoch)
      return null;
    final target = _display(RuangField.readBounds(response));
    return _follow ? target : gFFI.ffiModel.pi.currentDisplay;
  }

  Future<void> _returnToInput() async {
    final previous = _typing.bookmark;
    final spot = _bookmark;
    if (previous == null || spot == null || !_allowed) return;
    if (spot.index != gFFI.ffiModel.pi.currentDisplay && !_nav.canSwitch)
      return;
    _suspendNavigation();
    final generation = _link.epoch;
    final target = await _activateApp(previous.token!, display: spot.index);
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
