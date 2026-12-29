import 'dart:async';

import 'package:flutter/gestures.dart' show PointerSignalEvent;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show FrameTiming, TimingsCallback;
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_sync.dart';
import 'package:flutter_hbb/mobile/widgets/adaptive_display_options.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/mobile/widgets/gesture_help.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_dock.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_glide.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_keys.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_mouse_controls.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_pointer.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../common.dart' hide Dialog;
import '../../common/widgets/overlay.dart';
import '../../common/widgets/dialog.dart';
import '../../common/widgets/remote_input.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/shortcut_model.dart';
import '../../utils/image.dart';
import '../widgets/dialog.dart';
import '../widgets/custom_scale_widget.dart';
import '../../models/tablet_viewport.dart' show RuangView;
import '../widgets/ruang_link.dart';
import '../widgets/ruang_app_fit.dart';
import '../ruang/surface.dart';
import '../ruang/performance.dart';
import '../ruang/canvas.dart';
import '../ruang/local_clipboard.dart';
import '../ruang/capsule.dart';
import '../ruang/hold_menu.dart';
import '../ruang/composer.dart';
import '../widgets/ruang_quick_apps.dart';
import '../../models/ruang_presentation.dart';
import '../widgets/ruang_edge.dart';
import '../widgets/ruang_keyboard_input.dart';
import '../widgets/ruang_image_paste.dart';
import '../widgets/ruang_materials.dart';
import '../widgets/ruang_navigation.dart';
import '../widgets/ruang_selection.dart';
import '../widgets/ruang_quality.dart';

part 'ruang_session.dart';
part 'ruang_bar_session.dart';
part 'ruang_controls.dart';

final initText = '1' * 1024;

// Workaround for Android (default input method, Microsoft SwiftKey keyboard) when using physical keyboard.
// When connecting a physical keyboard, `KeyEvent.physicalKey.usbHidUsage` are wrong is using Microsoft SwiftKey keyboard.
// https://github.com/flutter/flutter/issues/159384
// https://github.com/flutter/flutter/issues/159383
void _disableAndroidSoftKeyboard({bool? isKeyboardVisible}) {
  if (isAndroid) {
    if (isKeyboardVisible != true) {
      // `enable_soft_keyboard` will be set to `true` when clicking the keyboard icon, in `openKeyboard()`.
      gFFI.invokeMethod("enable_soft_keyboard", false);
    }
  }
}

bool handleMobileLocalKeyEvent(KeyEvent event,
    {required bool remoteFocused, required InputModel inputModel}) {
  if (event is KeyUpEvent && inputModel.isViewOnly) {
    // View-only skips normal modifier cleanup; stale physical keys would
    // otherwise look like touch selections in the input helper.
    inputModel.handleKeyUpEventModifiers(event);
  }
  if (!remoteFocused &&
      event is KeyUpEvent &&
      const [
        PhysicalKeyboardKey.controlLeft,
        PhysicalKeyboardKey.controlRight,
        PhysicalKeyboardKey.altLeft,
        PhysicalKeyboardKey.altRight,
        PhysicalKeyboardKey.shiftLeft,
        PhysicalKeyboardKey.shiftRight,
        PhysicalKeyboardKey.metaLeft,
        PhysicalKeyboardKey.metaRight,
      ].contains(event.physicalKey)) {
    // Local UI may consume key-ups while the remote input path still owns
    // the modifiers pressed before focus moved.
    inputModel.handleKeyEvent(event);
  }
  return false;
}

class RemotePage extends StatefulWidget {
  RemotePage(
      {Key? key,
      required this.id,
      this.loginMethod = '',
      this.password,
      this.isSharedPassword,
      this.forceRelay})
      : super(key: key);

  final String id;
  final String loginMethod;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;

  @override
  State<RemotePage> createState() => _RemotePageState(id);
}

class _RemotePageState extends State<RemotePage> with WidgetsBindingObserver {
  Timer? _timer;
  final _showBar = ValueNotifier(!isWebDesktop);
  bool _showGestureHelp = false;
  bool _showRuangKeys = false;
  String _value = '';
  Orientation? _currentOrientation;
  final _uniqueKey = UniqueKey();
  Timer? _iosKeyboardWorkaroundTimer;

  final _blockableOverlayState = BlockableOverlayState();

  final keyboardVisibilityController = KeyboardVisibilityController();
  late final StreamSubscription<bool> keyboardSubscription;
  final FocusNode _mobileFocusNode = FocusNode();
  final _roomEditor = GlobalKey<EditableTextState>();
  bool _roomKeyboardReported = false;
  final FocusNode _physicalFocusNode = FocusNode();
  // The mobile Overlay retains its initial entry. Rebuild the input field
  // explicitly, even when the desktop is still and the dock stays hidden.
  final _editing = ValueNotifier(false);
  final _interactionPrefs = ValueNotifier(0);
  bool get _showEdit => _editing.value;
  set _showEdit(bool value) => _editing.value = value;

  Worker? _waylandKeyboardGateWorker;
  bool _waylandKeyboardGateInitialized = false;

  InputModel get inputModel => gFFI.inputModel;
  SessionID get sessionId => gFFI.sessionId;

  bool _trackpadAllowed() =>
        mounted &&
        !_barPaused &&
        !_roomBlocked &&
        !gFFI.closed &&
        gFFI.id == widget.id &&
        gFFI.ffiModel.isPeerWindows &&
        gFFI.ffiModel.pi.isSet.value &&
        !gFFI.ffiModel.waitForFirstImage.value &&
        !inputModel.isPhysicalMouse.value &&
        !inputModel.relativeMouseMode.value &&
        inputModel.keyboardPerm &&
        !inputModel.isViewOnly &&
        !inputModel.isViewCamera &&
        !isSpecialHoldDragActive;

  late final _glide = RuangGlide(
    allowed: () => _trackpadAllowed() && !gFFI.ffiModel.touchMode,
    move: (delta) => gFFI.cursorModel.updatePan(delta, Offset.zero, false),
  );

  late final _adaptive = AdaptiveDisplay(
    monitor: _activeMonitor,
    project: gFFI.canvasModel.setTabletViewport,
    request: (display, target) => bind.sessionChangeResolution(
      sessionId: sessionId,
      display: display,
      width: target.width,
      height: target.height,
    ),
  );

  final _sync = RuangSync();
  bool _room = false, _localBusy = false;
  bool _autoKeyboard = true, _follow = true, _rotatePair = false;
  bool _fastTaps = true, _smoothScroll = true;
  bool _assistSelection = true;
  final _selection = RuangSelection();
  bool _fitChosen = false, _canResize = false;
  Completer<void>? _readingApps;
  int _roomGeneration = 0;
  bool _barPaused = false, _shielded = false;
  int _roomDisplay = -1;
  bool _barOnTop = false;
  bool _checkingChatKey = false;
  bool _restoring = false;
  late final RuangPreferences _prefs;
  late final RuangIdleCover _idleCover;
  late final void Function(PointerEvent) _idleTouchRoute = _roomTouch;
  late final bool Function(KeyEvent) _idleKeyRoute = _roomKey;
  late final RuangVirtualStage _stage=RuangVirtualStage(
    scope: () {
      final pi = gFFI.ffiModel.pi;
      final rect = pi.getDisplayRect(pi.currentDisplay);
      return (widget.id, sessionId, _roomGeneration, rect?.topLeft);
    },
    monitor:(){
      if(!_room || !mounted || _barPaused || !_allowed ||
          _adaptive.mode==FitMode.resolution || _appFit.enabled || _pairs.isNotEmpty) return null;
      final screen=_activeMonitor();
      if(screen==null || !screen.virtual || !_link.canResizeStage)return null;
      final pi=gFFI.ffiModel.pi;
      final target=pi.getDisplayRect(screen.index);
      if(target==null || target.left<0 || target.top<0)return null;
      for(final d in pi.displays) {
        if(!d.isVirtualDisplayResolution && d.x+d.width>target.left)return null;
      }
      return screen;
    },
    request:(index,target) async {
      final display=_activeMonitor();
      if(display==null || !display.virtual || display.index!=index || !_link.canResizeStage) {
        throw const FormatException('Virtual display unavailable');
      }
      final reply=await _link.request('stage_resize',{'display':index,
        'fromW':display.current.width,'fromH':display.current.height,
        'w':target.width,'h':target.height});
      if(reply==null)throw const FormatException('Stage request declined');
    });
  final _composeText = TextEditingController();
  Timer? _resumeProbe, _calloutTimer;
  bool _callout = false;
  VoidCallback? _closeLocal;
  final _meter = RuangFrameMeter();
  final _glassQuality = RuangGlassQualityController();
  late final TimingsCallback _glassTimingsCallback = _observeGlassTimings;
  final _roomClock = Stopwatch();
  bool _waitingFront = false, _frontDirty = false, _resumeDelayed = false;
  bool _ecoPreview = false, _autoGlass = true;
  int _roomFrames = 0;
  Timer? _frontRetry;
  String? _autoComposedField;
  final _localShield = RuangLocalShield();
  Timer? _barRelease, _lastPickTimer, _afterPasteTimer;
  String? _lastPick;
  _RuangSource? _source;
  RuangField? _pasteField;
  bool _showAfterPaste = false;
  int _captureSerial = 0;
  final _minimizedTokens = <String>{};
  late final RuangQuickApps _quick;
  List<RuangChord> _favorites = [];
  late final RuangLink _link;
  late final RuangAppFit _appFit;
  late final RuangNavigation _nav;
  late final RuangTyping _typing;
  late final RuangMaterials _materials;
  late final RuangImagePaste _png;
  bool _quickTools = true;
  late final RuangQuality _quality;
  Worker? _roomWorker;
  Timer? _rotation;
  Orientation? _tabletOrientation;
  final _pairs = <int, _RuangPair>{};
  ({RuangView view, Rect screen, int index})? _bookmark;
  void Function(int)? _afterPresentation;
  late RuangRoomSnapshot _roomSnapshot;

  void _roomUpdate([VoidCallback? action]) {
    if (mounted) setState(action ?? () {});
  }

  void _syncRuang() {
    if (!mounted) return;
    if (gFFI.closed || gFFI.id != widget.id) {
      if (_room) _invalidateRoom();
      return;
    }
    if (_room) _checkRoom();
    _sync.update(_adaptive, gFFI.ffiModel.pi.platformAdditions['ruang_layout']);
  }

  AdaptiveMonitor? _activeMonitor() {
    final model = gFFI.ffiModel;
    final pi = model.pi;
    final d = pi.tryGetDisplayIfNotAllDisplay();
    if (!mounted ||
        gFFI.closed ||
        gFFI.id != widget.id ||
        !model.isPeerWindows ||
        !model.keyboard ||
        model.viewOnly ||
        !pi.isSet.value ||
        model.waitForFirstImage.value ||
        d == null ||
        d.width <= 0 ||
        d.height <= 0) {
      return null;
    }
    return AdaptiveMonitor(
      index: pi.currentDisplay,
      count: pi.displays.length,
      current: (width: d.width, height: d.height),
      virtual: d.isVirtualDisplayResolution,
      modes: [
        for (final mode in pi.resolutions)
          (width: mode.width, height: mode.height),
      ],
    );
  }

  final TextEditingController _textController =
      TextEditingController(text: initText);

  _RemotePageState(String id) {
    initSharedStates(id);
    gFFI.chatModel.voiceCallStatus.value = VoiceCallStatus.notStarted;
    gFFI.dialogManager.loadMobileActionsOverlayVisible();
  }

  void _observeGlassTimings(List<FrameTiming> timings) {
    if (!_room || !mounted) return;
    for (final timing in timings) {
      _glassQuality.observeFrame(timing.totalSpan);
    }
  }

  void _glassQualityChanged() {
    if (mounted && _room) _roomUpdate();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addTimingsCallback(_glassTimingsCallback);
    _glassQuality.addListener(_glassQualityChanged);
    gFFI.ffiModel.updateEventListener(sessionId, widget.id);
    gFFI.start(
      widget.id,
      loginMethod: widget.loginMethod,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      gFFI.dialogManager
          .showLoading(translate('Connecting...'), onCancel: closeConnection);
    });
    WakelockManager.enable(_uniqueKey);
    _physicalFocusNode.requestFocus();
    HardwareKeyboard.instance.addHandler(_handleLocalKeyEvent);
    gFFI.inputModel.listenToMouse(true);
    gFFI.qualityMonitorModel.checkShowQualityMonitor(sessionId);
    keyboardSubscription =
        keyboardVisibilityController.onChange.listen(onSoftKeyboardChanged);
    gFFI.chatModel
        .changeCurrentKey(MessageKey(widget.id, ChatModel.clientModeID));
    _blockableOverlayState.applyFfi(gFFI);
    gFFI.imageModel.addCallbackOnFirstImage((String peerId) {
      gFFI.recordingModel
          .updateStatus(bind.sessionGetIsRecording(sessionId: gFFI.sessionId));
      if (gFFI.recordingModel.start) {
        showToast(translate('Automatically record outgoing sessions'));
      }
      _disableAndroidSoftKeyboard(
          isKeyboardVisible: keyboardVisibilityController.isVisible);
      // Seed shortcut action callbacks once the session is ready, so that
      // global keyboard shortcuts work even if the user never opens the
      // toolbar menu. The returned list is intentionally discarded — the
      // side effect of registering callbacks (inside toolbarControls) is
      // what we want here.
      if (mounted) {
        if (isIOS && peerId == widget.id) {
          if (gFFI.ffiModel.isPeerWindows && !_room) _startRoom();
          _syncRuang();
        }
        toolbarControls(context, widget.id, gFFI);
        // Mobile has no DesktopTabController, so tab-switch shortcuts will
        // log a no-handler debug line if a user binds one.
        registerSessionShortcutActions(gFFI);
        _registerMobileChatShortcut();
        registerToolbarShortcuts(context, widget.id, gFFI);
      }
    });
    WidgetsBinding.instance.addObserver(this);
    if (isMobile) gFFI.ffiModel.addListener(_adaptive.validate);
    if (isIOS) gFFI.ffiModel.addListener(_syncRuang);

    inputModel.keyboardInputAllowed = true;

    // Wayland sessions may use clipboard-based text input on the controlled side.
    // Require explicit user confirmation before allowing soft-keyboard and
    // clipboard-assisted text input. Physical keyboard events are not gated here.
    _waylandKeyboardGateWorker = ever(gFFI.ffiModel.pi.isSet, (bool isSet) {
      if (isSet) {
        _initWaylandKeyboardGateIfNeeded();
      }
    });
    if (gFFI.ffiModel.pi.isSet.value) {
      _initWaylandKeyboardGateIfNeeded();
    }
  }

  @override
  Future<void> dispose() async {
    WidgetsBinding.instance.removeTimingsCallback(_glassTimingsCallback);
    _glassQuality.removeListener(_glassQualityChanged);
    _glassQuality.dispose();
    if (_room) _endRoom();
    _composeText.dispose();
    _selection.dispose();
    _editing.dispose();
    _interactionPrefs.dispose();
    _showBar.dispose();
    if (isIOS) gFFI.ffiModel.removeListener(_syncRuang);
    if (isIOS) _glide.dispose();
    if (isMobile) {
      gFFI.ffiModel.removeListener(_adaptive.validate);
      _adaptive.dispose();
    }
    HardwareKeyboard.instance.removeHandler(_handleLocalKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    // Close the session up-front. `gFFI.close()` below only calls `sessionClose`
    // after several awaits (canvas save, image update, the `enable_soft_keyboard`
    // platform call), so if the app is backgrounded while this page is disposing,
    // dispose can be suspended before reaching it and the connection is never torn
    // down. The reconnect then re-attaches to the leaked session and is stuck on
    // "Connecting...". Dispatching it here makes teardown happen synchronously on
    // pop; the `sessionClose` in `gFFI.close()` becomes a no-op once removed.
    unawaited(bind.sessionClose(sessionId: sessionId));
    // https://github.com/flutter/flutter/issues/64935
    super.dispose();
    gFFI.dialogManager.hideMobileActionsOverlay(store: false);
    gFFI.inputModel.listenToMouse(false);
    gFFI.imageModel.disposeImage();
    gFFI.cursorModel.disposeImages();
    await gFFI.invokeMethod("enable_soft_keyboard", true);
    _mobileFocusNode.dispose();
    _physicalFocusNode.dispose();
    clearWaylandKeyboardPromptSuppressedForConnection(sessionId.toString());
    _waylandKeyboardGateWorker?.dispose();
    inputModel.keyboardInputAllowed = true;
    await gFFI.close();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    gFFI.dialogManager.dismissAll();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: SystemUiOverlay.values);
    WakelockManager.disable(_uniqueKey);
    await keyboardSubscription.cancel();
    removeSharedStates(widget.id);
    // `on_voice_call_closed` should be called when the connection is ended.
    // The inner logic of `on_voice_call_closed` will check if the voice call is active.
    // Only one client is considered here for now.
    gFFI.chatModel.onVoiceCallClosed("End connection");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isIOS && state != AppLifecycleState.resumed) _glide.stop();
    if (_room) _roomLifecycle(state);
    if (isMobile) _adaptive.pause((_room && _shielded) || state != AppLifecycleState.resumed);
    if (!_room && state == AppLifecycleState.resumed) {
      trySyncClipboard();
    }
  }

  @override
  void didChangeMetrics() {
    if (!mounted || !_room || !_showEdit || _roomBlocked ||
        !_mobileFocusNode.hasFocus) return;
    gFFI.cursorModel.syncRuangKeyboardInsets();
  }

  // For client side
  // When switching from other app to this app, try to sync clipboard.
  void trySyncClipboard() {
    gFFI.invokeMethod("try_sync_clipboard");
  }

  bool _shouldGateKeyboardForWayland() {
    if (!(isAndroid || isIOS)) return false;
    final pi = gFFI.ffiModel.pi;
    return pi.platform == kPeerPlatformLinux && pi.isWayland;
  }

  void _initWaylandKeyboardGateIfNeeded() {
    if (!mounted) return;
    if (_waylandKeyboardGateInitialized) return;
    if (!_shouldGateKeyboardForWayland()) return;

    _waylandKeyboardGateInitialized = true;

    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (!shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = true;
      return;
    }

    inputModel.keyboardInputAllowed = false;

    // Ensure soft keyboard is not active before user confirms.
    _showEdit = false;
    gFFI.invokeMethod("enable_soft_keyboard", false);
    _mobileFocusNode.unfocus();
    _physicalFocusNode.requestFocus();
    setState(() {});
  }

  // to-do: It should be better to use transparent color instead of the bgColor.
  // But for now, the transparent color will cause the canvas to be white.
  // I'm sure that the white color is caused by the Overlay widget in BlockableOverlay.
  // But I don't know why and how to fix it.
  Widget emptyOverlay(Color bgColor) => BlockableOverlay(
        /// the Overlay key will be set with _blockableOverlayState in BlockableOverlay
        /// see override build() in [BlockableOverlay]
        state: _blockableOverlayState,
        underlying: Container(
          color: bgColor,
        ),
      );

  void onSoftKeyboardChanged(bool visible) {
    if (!mounted || (_room && _localBusy)) return;
    if (_room && !_showGestureHelp && !gFFI.chatModel.inputNode.hasFocus &&
        gFFI.chatModel.chatWindowOverlayEntry == null) {
      if (!_showEdit) return;
      if (visible) {
        _roomKeyboardReported = true;
        gFFI.cursorModel.syncRuangKeyboardInsets();
        _roomUpdate();
      } else if (_roomKeyboardReported) {
        // A local sheet's final hide event may arrive during the next request.
        _hideRoomKeyboard();
      }
      return;
    }
    if (_room && !visible && _showEdit) {
      _typing.dismiss();
      _timer?.cancel();
      _showEdit = false;
    }
    if (!visible) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      // [pi.version.isNotEmpty] -> check ready or not, avoid login without soft-keyboard
      if (gFFI.chatModel.chatWindowOverlayEntry == null &&
          gFFI.ffiModel.pi.version.isNotEmpty) {
        gFFI.invokeMethod("enable_soft_keyboard", false);
      }

      // Workaround for iOS: physical keyboard input fails after virtual keyboard is hidden
      // https://github.com/flutter/flutter/issues/39900
      // https://github.com/rustdesk/rustdesk/discussions/11843#discussioncomment-13499698 - Virtual keyboard issue
      if (isIOS) {
        _iosKeyboardWorkaroundTimer?.cancel();
        _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 100), () {
          if (!mounted || (_room && (_roomBlocked || _showEdit)) ||
              gFFI.chatModel.inputNode.hasFocus ||
              gFFI.dialogManager.existing(_RuangOverlay.tag)) return;
          _physicalFocusNode.unfocus();
          _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 50), () {
            if (!mounted || (_room && (_roomBlocked || _showEdit)) ||
                gFFI.chatModel.inputNode.hasFocus ||
                gFFI.dialogManager.existing(_RuangOverlay.tag)) return;
            _physicalFocusNode.requestFocus();
          });
        });
      }
    } else {
      _iosKeyboardWorkaroundTimer?.cancel();
      _iosKeyboardWorkaroundTimer = null;
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        if (!mounted || (_room && (_roomBlocked || !_showEdit))) return;
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        if (isIOS && gFFI.dialogManager.existing(_RuangOverlay.tag)) return;
        _mobileFocusNode.requestFocus();
      });
    }
    // update for Scaffold
    setState(() {});
  }

  void _handleIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    var i = newValue.length - 1;
    for (; i >= 0 && newValue[i] != '1'; --i) {}
    var j = oldValue.length - 1;
    for (; j >= 0 && oldValue[j] != '1'; --j) {}
    if (i < j) j = i;
    var subNewValue = newValue.substring(j + 1);
    var subOldValue = oldValue.substring(j + 1);

    // get common prefix of subNewValue and subOldValue
    var common = 0;
    for (;
        common < subOldValue.length &&
            common < subNewValue.length &&
            subNewValue[common] == subOldValue[common];
        ++common) {}

    // get newStr from subNewValue
    var newStr = "";
    if (subNewValue.length > common) {
      newStr = subNewValue.substring(common);
    }

    // Set the value to the old value and early return if is still composing. (1 && 2)
    // 1. The composing range is valid
    // 2. The new string is shorter than the composing range.
    if (_textController.value.isComposingRangeValid) {
      final composingLength = _textController.value.composing.end -
          _textController.value.composing.start;
      if (composingLength > newStr.length) {
        _value = oldValue;
        return;
      }
    }

    // Delete the different part in the old value.
    for (i = 0; i < subOldValue.length - common; ++i) {
      inputModel.inputKey('VK_BACK');
    }

    // Input the new string.
    if (newStr.length > 1) {
      bind.sessionInputString(sessionId: sessionId, value: newStr);
    } else {
      inputChar(newStr);
    }
  }

  void _handleNonIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    if (oldValue.isNotEmpty &&
        newValue.isNotEmpty &&
        oldValue[0] == '1' &&
        newValue[0] != '1') {
      // clipboard
      oldValue = '';
    }
    // This length-only diff assumes the IME appends at the end. If an IME
    // leaves the caret inside paired punctuation, later insertions can replay
    // the closing symbol: "()" -> "(a)" sends ")" instead of "a". This is a
    // client text-diff issue, independent of the host keyboard layout.
    if (newValue.length == oldValue.length) {
      // ?
    } else if (newValue.length < oldValue.length) {
      final char = 'VK_BACK';
      inputModel.inputKey(char);
    } else {
      final content = newValue.substring(oldValue.length);
      if (content.length > 1) {
        if (oldValue != '' &&
            content.length == 2 &&
            (content == '""' ||
                content == '()' ||
                content == '[]' ||
                content == '<>' ||
                content == "{}" ||
                content == '”“' ||
                content == '《》' ||
                content == '（）' ||
                content == '【】')) {
          // can not only input content[0], because when input ], [ are also auo insert, which cause ] never be input
          bind.sessionInputString(sessionId: sessionId, value: content);
          _openKeyboardUnlocked();
          return;
        }
        bind.sessionInputString(sessionId: sessionId, value: content);
      } else {
        inputChar(content);
      }
    }
  }

  // handle mobile virtual keyboard
  void handleSoftKeyboardInput(String newValue) {
    if (_room) _idleCover.activity();
    if (!inputModel.keyboardInputAllowed || _roomBlocked ||
        (_room && (!_allowed || !_showEdit))) {
      return;
    }
    if (_room && _typing.identifying) _typing.dismiss();
    if (isIOS) {
      _handleIOSSoftKeyboardInput(newValue);
    } else {
      _handleNonIOSSoftKeyboardInput(newValue);
    }
  }

  void inputChar(String char) {
    if (!inputModel.keyboardInputAllowed) {
      return;
    }
    if (char == '\n') {
      // The software Return key in a verified chat mirrors New line.
      // Keep terminal, search boxes and physical keyboards on their own path.
      final field = _room ? _typing.current : null;
      if (_room && (_typing.identifying ||
          (field?.verified == true && _link.supports(2) && _chatName(field!) == null))) return;
      if (field != null && _chatEnabled(field)) {
        unawaited(_chatKey(field, submit: false));
        return;
      }
      char = 'VK_RETURN';
    } else if (char == ' ') {
      char = 'VK_SPACE';
    }
    inputModel.inputKey(char);
  }

  void openKeyboard() {
    if (_room) {
      _showRoomKeyboard();
      return;
    }
    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = false;
      showWaylandKeyboardInputWarningDialog(
        id: widget.id,
        connectionId: sessionId.toString(),
        ffi: gFFI,
        onEnable: () async {
          _openKeyboardUnlocked();
        },
      );
      return;
    }
    _openKeyboardUnlocked();
  }

  void _openKeyboardUnlocked() {
    if (_room) _iosKeyboardWorkaroundTimer?.cancel();
    inputModel.keyboardInputAllowed = true;
    gFFI.invokeMethod("enable_soft_keyboard", true);
    // destroy first, so that our _value trick can work
    _value = initText;
    _textController.text = _value;
    setState(() => _showEdit = false);
    _timer?.cancel();
    _timer = Timer(kMobileDelaySoftKeyboard, () {
      if (!mounted || _roomBlocked || (_room && !_allowed)) return;
      // show now, and sleep a while to requestFocus to
      // make sure edit ready, so that keyboard won't show/hide/show/hide happen
      setState(() => _showEdit = true);
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        if (!mounted || _roomBlocked || (_room && !_allowed)) return;
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        if (isIOS && gFFI.dialogManager.existing(_RuangOverlay.tag)) return;
        _mobileFocusNode.requestFocus();
      });
    });
  }

  bool _canUseRuangKeys() =>
      isMobile &&
      _activeMonitor() != null &&
      !inputModel.isViewCamera &&
      inputModel.keyboardInputAllowed &&
      !bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: 'allow_swap_key');

  Widget _bottomWidget() {
    if (_showGestureHelp) return getGestureHelp();
    // Ruang renders its own capsule inside the viewport. Keep the legacy
    // iOS dock out of the tree while that capsule is active.
    if (_room) return const SizedBox.shrink();
    if (!_showBar.value || gFFI.ffiModel.pi.displays.isEmpty) return Offstage();
    if (isIOS) return _iosDock();
    if (!_showRuangKeys) return getBottomAppBar();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      RuangKeys(
        canSend: _canUseRuangKeys,
        onKey: (key) => bind.sessionInputKey(
          sessionId: sessionId,
          name: key.name,
          down: false,
          press: true,
          alt: key.alt,
          ctrl: key.ctrl,
          shift: key.shift,
          command: false,
        ),
      ),
      getBottomAppBar(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final keyboardIsVisible =
        keyboardVisibilityController.isVisible && _showEdit;
    final showActionButton =
        !_showBar.value || keyboardIsVisible || _showGestureHelp;
    final hidden = isIOS && !_showBar.value && !_showGestureHelp;

    return WillPopScope(
      onWillPop: () async {
        _disconnect();
        return false;
      },
      child: _withGlide(Scaffold(
          // workaround for https://github.com/rustdesk/rustdesk/issues/3131
          floatingActionButtonLocation: keyboardIsVisible
              ? FABLocation(FloatingActionButtonLocation.endFloat, 0, -35)
              : null,
          floatingActionButton: !showActionButton || (_room && hidden)
              ? null
              : hidden && !keyboardIsVisible
                  ? IconButton(
                      tooltip: dockLabel('Show controls', 'Tampilkan kontrol'),
                      onPressed: () => setState(() => _showBar.value = true),
                      icon: const DecoratedBox(
                        decoration: ShapeDecoration(
                          color: Color(0x94242933),
                          shape: StadiumBorder(),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(Icons.expand_less, color: Colors.white),
                        ),
                      ),
                    )
                  : FloatingActionButton(
                  mini: !keyboardIsVisible,
                  tooltip: !isIOS
                      ? null
                      : keyboardIsVisible
                          ? dockLabel('Hide keyboard', 'Tutup keyboard')
                          : dockLabel('Show controls', 'Tampilkan kontrol'),
                  shape: isIOS
                      ? const StadiumBorder(
                          side: BorderSide(color: Color(0xff4d5164)))
                      : null,
                  child: Icon(
                    (keyboardIsVisible || _showGestureHelp)
                        ? Icons.expand_more
                        : Icons.expand_less,
                    color: Colors.white,
                  ),
                  backgroundColor: isIOS ? const Color(0xff242933) : MyTheme.accent,
                  onPressed: () {
                    setState(() {
                      if (keyboardIsVisible) {
                        _showEdit = false;
                        gFFI.invokeMethod("enable_soft_keyboard", false);
                        _mobileFocusNode.unfocus();
                        _physicalFocusNode.requestFocus();
                      } else if (_showGestureHelp) {
                        _showGestureHelp = false;
                      } else {
                        _showBar.value = true;
                      }
                    });
                  }),
          bottomNavigationBar: ValueListenableBuilder<bool>(
              valueListenable: _showBar,
              builder: (context, visible, _) {
                final hidden = isIOS && !visible && !_showGestureHelp;
                if (hidden) return const SizedBox.shrink();
                return Obx(() => Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        gFFI.ffiModel.pi.isSet.isTrue &&
                                gFFI.ffiModel.waitForFirstImage.isTrue
                            ? emptyOverlay(MyTheme.canvasColor)
                            : () {
                                gFFI.ffiModel.tryShowAndroidActionsOverlay();
                                return Offstage();
                              }(),
                        _bottomWidget(),
                        gFFI.ffiModel.pi.isSet.isFalse
                            ? emptyOverlay(MyTheme.canvasColor)
                            : Offstage(),
                      ],
                    ));
              }),
          body: _withRoom(Obx(
            () => getRawPointerAndKeyBody(Overlay(
              initialEntries: [
                OverlayEntry(builder: (context) {
                  return Container(
                    color: kColorCanvas,
                    child: isWebDesktop
                        ? getBodyForDesktopWithListener()
                        : ValueListenableBuilder<bool>(
                            valueListenable: _showBar,
                            builder: (context, visible, _) =>
                                ValueListenableBuilder<bool>(
                              valueListenable: _editing,
                              builder: (context, _, child) =>
                                  _room
                                      ? ListenableBuilder(
                                          listenable: _interactionPrefs,
                                          builder: (_, __) => _mobileViewport(
                                              context, visible, child))
                                      : _mobileViewport(context, visible, child),
                            ),
                          ),
                  );
                })
              ],
            )),
          )))),
    );
  }

  // Overlay keeps its initial entry when the scaffold rebuilds. Listen to
  // the dock here too so a hide/show immediately changes the actual canvas.
  Widget _mobileViewport(BuildContext context, bool visible, Widget? child) {
    final windows = isIOS && Provider.of<FfiModel>(context).isPeerWindows;
    final fullscreen = windows && !visible;
    return SafeArea(
      top: !fullscreen,
      bottom: !fullscreen,
      left: !fullscreen,
      right: !fullscreen,
      child: LayoutBuilder(builder: (ctx, constraints) {
        final area = constraints.biggest;
        final view = View.of(ctx);
        final keyboard = view.viewInsets.bottom > 0;
        // The keyboard can make a portrait canvas wider than it is tall.
        final size = windows ? MediaQuery.sizeOf(ctx) : area;
        final orientation = size.width > size.height
            ? Orientation.landscape
            : Orientation.portrait;
        if (windows && !keyboard && area.isFinite && !area.isEmpty) {
          if (_room) {
            _onTabletOrientation(orientation);
            if (fullscreen) _appFit.observe(area);
          }
          final canvas = gFFI.canvasModel;
          if (area != canvas.mobileCanvasSize) {
            canvas.mobileCanvasSize = area;
            if (visible && _adaptive.mode == FitMode.off) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted ||
                    !_showBar.value ||
                    _activeMonitor() == null ||
                    _adaptive.mode != FitMode.off ||
                    canvas.mobileCanvasSize != area ||
                    view.viewInsets.bottom > 0) return;
                canvas.updateViewStyle();
              });
            }
          }
        }
        if (isMobile) {
          _adaptive.observe(area, keyboard: keyboard, fullscreen: fullscreen);
        }
        if (_currentOrientation != orientation) {
          Timer(const Duration(milliseconds: 200), () {
            if (!mounted || (windows && view.viewInsets.bottom > 0)) {
              return;
            }
            gFFI.dialogManager
                .resetMobileActionsOverlay(ffi: gFFI);
            _currentOrientation = orientation;
            gFFI.canvasModel.updateViewStyle();
          });
        }
        return Container(
          color: MyTheme.canvasColor,
          child: withKeyHelpTools(
              inputModel.isPhysicalMouse.value
                  ? getBodyForMobile()
                  : RawTouchGestureDetectorRegion(
                      ruangFastTaps: _room && windows && _fastTaps &&
                          !inputModel.relativeMouseMode.value &&
                          !isSpecialHoldDragActive,
                      ruangSmoothScroll: _room && windows && _smoothScroll,
                      ruangSelection: _room && windows && _assistSelection
                          ? _selection
                          : null,
                      ruangLoupe:_room && windows && _prefs.enabled('loupe'),
                      onThreeFinger:_room && windows && _prefs.enabled('gestures') ? _three : null,
                      ruangNavigation: _room && windows ? _nav : null,
                      onPrimaryClick: _room && windows ? _primary : null,
                      child: getBodyForMobile(),
                      ffi: gFFI,
                      trackpadAllowed: windows ? _trackpadAllowed : null,
                      onMousePan: isIOS
                          ? _glide.cursorMoved
                          : null,
                    )),
        );
      }),
    );
  }

  Widget _withGlide(Widget child) => isIOS ? _glide.listen(child) : child;

  bool _handleLocalKeyEvent(KeyEvent event) => !_roomBlocked && handleMobileLocalKeyEvent(event,
      remoteFocused: _physicalFocusNode.hasPrimaryFocus, inputModel: inputModel);

  Widget getRawPointerAndKeyBody(Widget child) {
    final ffiModel = Provider.of<FfiModel>(context);
    return RawPointerMouseRegion(
      onPrimaryClick: _room ? _primary : null,
      cursor: ffiModel.keyboard ? SystemMouseCursors.none : MouseCursor.defer,
      inputModel: inputModel,
      // Disable RawKeyFocusScope before the connecting is established.
      // The "Delete" key on the soft keyboard may be grabbed when inputting the password dialog.
      child: gFFI.ffiModel.pi.isSet.isTrue
          ? RawKeyFocusScope(
              focusNode: _physicalFocusNode,
              inputModel: inputModel,
              child: child)
          : child,
    );
  }

  Widget _iosDock() {
    final model = Provider.of<FfiModel>(context);
    final canType = !model.viewOnly && model.keyboard;
    final display = bind.mainGetBuildinOption(
            key: kOptionHideToolbarDisplaySettings) !=
        'Y';
    final pointer = canType &&
        !model.isPeerAndroid &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) !=
            'Y';
    return RuangDock(
      host: model.pi.hostname,
      touch: model.touchMode,
      coding: _showRuangKeys,
      canSend: _canUseRuangKeys,
      onKey: (key) => bind.sessionInputKey(
        sessionId: sessionId,
        name: key.name,
        down: false,
        press: true,
        alt: key.alt,
        ctrl: key.ctrl,
        shift: key.shift,
        command: false,
      ),
      onCoding: () => setState(() => _showRuangKeys = !_showRuangKeys),
      onClose: _disconnect,
      onChat: () => onPressedTextChat(widget.id),
      onMore: () {
        setState(() => _showEdit = false);
        showActions(widget.id);
      },
      onKeyboard: canType ? openKeyboard : null,
      onMobileActions: canType && model.isPeerAndroid
          ? () => gFFI.dialogManager.toggleMobileActionsOverlay(ffi: gFFI)
          : null,
      onPointer: pointer ? _showPointer : null,
      onDisplay: !display
          ? null
          : () {
              setState(() => _showEdit = false);
              showOptions(context, widget.id, gFFI.dialogManager,
                  adaptive: _adaptive, onSwitch: _room ? _nav.switchTo : null);
            },
      onFit: !display || _activeMonitor() == null
          ? null
          : () {
              setState(() => _showEdit = false);
              _showRuangOptions(gFFI.dialogManager, _adaptive);
            },
      onHide: model.waitForFirstImage.isTrue
          ? null
          : () {
              if (inputModel.relativeMouseMode.value) {
                inputModel.setRelativeMouseMode(false);
              }
              setState(() => _showBar.value = false);
            },
    );
  }

  void _showPointer() {
    if (gFFI.dialogManager.existing(_RuangOverlay.tag)) return;
    final model = gFFI.ffiModel;
    final mouse = model.virtualMouseMode;
    final input = inputModel;
    gFFI.dialogManager.show((refresh, dismiss, _) {
      return _RuangOverlay(
        onCancel: () => dismiss(),
        content: ListenableBuilder(
          listenable: mouse,
          builder: (_, __) => Obx(() => RuangPointer(
                touch: model.touchMode,
                onTouch: (touch) {
                  if (touch == model.touchMode) return;
                  model.toggleTouchMode();
                  if (model.touchMode) input.setRelativeMouseMode(false);
                  bind.mainSetLocalOption(
                      key: kOptionTouchMode, value: model.touchMode ? 'Y' : 'N');
                  refresh(() {});
                },
                glide: model.isPeerWindows ? _glide.enabled : null,
                onGlide: (enabled) => refresh(() => _glide.enabled = enabled),
                virtualMouse: mouse.showVirtualMouse,
                onVirtualMouse: () async {
                  await mouse.toggleVirtualMouse();
                  if (mounted && !mouse.showVirtualMouse) {
                    input.setRelativeMouseMode(false);
                  }
                },
                joystick: mouse.showVirtualJoystick,
                onJoystick: () async {
                  await mouse.toggleVirtualJoystick();
                  if (mounted && !mouse.showVirtualJoystick) {
                    input.setRelativeMouseMode(false);
                  }
                },
                relative: input.relativeMouseMode.value,
                onRelative: (enabled) => input.setRelativeMouseMode(enabled),
                scale: mouse.virtualMouseScale,
                onScale: mouse.setVirtualMouseScale,
                close: () => dismiss(),
              )),
        ),
      );
    }, tag: _RuangOverlay.tag, clickMaskDismiss: true, backDismiss: true);
  }

  Widget getBottomAppBar() {
    final ffiModel = Provider.of<FfiModel>(context);
    return BottomAppBar(
      elevation: 10,
      color: MyTheme.accent,
      child: Row(
        mainAxisSize: MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
              children: <Widget>[
                    IconButton(
                      color: Colors.white,
                      icon: Icon(Icons.clear),
                      onPressed: () {
                        clientClose(sessionId, gFFI);
                      },
                    ),
                    if (bind.mainGetBuildinOption(
                            key: kOptionHideToolbarDisplaySettings) !=
                        'Y') ...[
                      IconButton(
                        color: Colors.white,
                        icon: Icon(Icons.tv),
                        onPressed: () {
                          setState(() => _showEdit = false);
                          showOptions(context, widget.id, gFFI.dialogManager,
                              adaptive: isMobile ? _adaptive : null);
                        },
                      ),
                      if (isMobile &&
                          MediaQuery.sizeOf(context).width >= 700 &&
                          _activeMonitor() != null)
                        IconButton(
                          tooltip: 'Ruang',
                          color: Colors.white,
                          icon: const Icon(Icons.tablet_mac_rounded),
                          onPressed: () {
                            setState(() => _showEdit = false);
                            _showRuangOptions(gFFI.dialogManager, _adaptive);
                          },
                        ),
                    ],
                  ] +
                  (isWebDesktop || ffiModel.viewOnly || !ffiModel.keyboard
                      ? []
                      : gFFI.ffiModel.isPeerAndroid
                          ? [
                              IconButton(
                                  color: Colors.white,
                                  icon: Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              IconButton(
                                color: Colors.white,
                                icon: const Icon(Icons.build),
                                onPressed: () => gFFI.dialogManager
                                    .toggleMobileActionsOverlay(ffi: gFFI),
                              )
                            ]
                          : [
                              IconButton(
                                  color: Colors.white,
                                  icon: Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              if (bind.mainGetBuildinOption(
                                      key: kOptionHideToolbarKeyboardSettings) !=
                                  'Y')
                                IconButton(
                                  color: Colors.white,
                                  icon: Icon(gFFI.ffiModel.touchMode
                                      ? Icons.touch_app
                                      : Icons.mouse),
                                  onPressed: () => setState(
                                      () => _showGestureHelp = !_showGestureHelp),
                                ),
                            ]) +
                  (isWeb
                      ? []
                      : <Widget>[
                          futureBuilder(
                              future: gFFI.invokeMethod(
                                  "get_value", "KEY_IS_SUPPORT_VOICE_CALL"),
                              hasData: (isSupportVoiceCall) => IconButton(
                                    color: Colors.white,
                                    icon: isAndroid && isSupportVoiceCall
                                        ? SvgPicture.asset('assets/chat.svg',
                                            colorFilter: ColorFilter.mode(
                                                Colors.white, BlendMode.srcIn))
                                        : Icon(Icons.message),
                                    onPressed: () =>
                                        isAndroid && isSupportVoiceCall
                                            ? showChatOptions(widget.id)
                                            : onPressedTextChat(widget.id),
                                  ))
                        ]) +
                  [
                    IconButton(
                      color: Colors.white,
                      icon: Icon(Icons.more_vert),
                      onPressed: () {
                        setState(() => _showEdit = false);
                        showActions(widget.id);
                      },
                    ),
                  ]),
          if (isMobile &&
              MediaQuery.sizeOf(context).width >= 520 &&
              _canUseRuangKeys())
            IconButton(
              tooltip: 'Ruang · Ctrl+P / Ctrl+S',
              color: Colors.white,
              icon: Icon(_showRuangKeys ? Icons.code_off : Icons.code),
              onPressed: () => setState(() => _showRuangKeys = !_showRuangKeys),
            ),
          Obx(() => IconButton(
                color: Colors.white,
                icon: Icon(Icons.expand_more),
                onPressed: gFFI.ffiModel.waitForFirstImage.isTrue
                    ? null
                    : () {
                        if (isIOS && inputModel.relativeMouseMode.value) {
                          inputModel.setRelativeMouseMode(false);
                        }
                        setState(() => _showBar.value = false);
                      },
              )),
        ],
      ),
    );
  }

  bool get showCursorPaint =>
      !gFFI.ffiModel.isPeerAndroid &&
      !gFFI.canvasModel.cursorEmbedded &&
      !gFFI.inputModel.relativeMouseMode.value;

  Widget _mouseControls(Widget controls) => isIOS
      ? RuangMouseControls(barVisible: _showBar, child: controls)
      : controls;

  // The key bar sits above the canvas, outside its gesture region: a touch on the bar must not
  // also reach the canvas recognizers, which would send it to the remote as a mouse event.
  // The cursor and the touch-mode virtual mouse stay above the bar, as they were inside the canvas
  // stack. The mouse-mode virtual mouse stays inside the region: see getBodyForMobile.
  Widget withKeyHelpTools(Widget body) => Stack(children: [
        Positioned.fill(child: body),
        Obx(() {
          final chatKeyboardRequested =
              gFFI.chatModel.softKeyboardRequested.value;
          if (_room && !_showGestureHelp && !chatKeyboardRequested) {
            return const SizedBox.shrink();
          }
          return KeyHelpTools(
              keyboardIsVisible: keyboardVisibilityController.isVisible &&
                  (_showEdit || chatKeyboardRequested),
              showGestureHelp: _showGestureHelp);
        }),
        if (showCursorPaint) CursorPaint(widget.id),
        if (gFFI.ffiModel.touchMode) _mouseControls(FloatingMouse(ffi: gFFI)),
      ]);

  Widget getBodyForMobile() {
    return Container(
        color: MyTheme.canvasColor,
        child: Stack(children: () {
          final paints = [
            ImagePaint(ffiModel: gFFI.ffiModel),
            Positioned(
              top: 10,
              right: 10,
              child: QualityMonitor(gFFI.qualityMonitorModel),
            ),
            SizedBox(
              width: 0,
              height: 0,
              child: _room || !_showEdit
                  ? Container()
                  : TextFormField(
                      keyboardAppearance: isIOS
                          ? MediaQuery.platformBrightnessOf(context)
                          : null,
                      textInputAction: TextInputAction.newline,
                      autocorrect: false,
                      // Flutter 3.16.9 Android.
                      // `enableSuggestions` causes secure keyboard to be shown.
                      // https://github.com/flutter/flutter/issues/139143
                      // https://github.com/flutter/flutter/issues/146540
                      // enableSuggestions: false,
                      autofocus: true,
                      focusNode: _mobileFocusNode,
                      maxLines: null,
                      controller: _textController,
                      // trick way to make backspace work always
                      keyboardType: TextInputType.multiline,
                      // `onChanged` may be called depending on the input method if this widget is wrapped in
                      // `Focus(onKeyEvent: ..., child: ...)`
                      // For `Backspace` button in the soft keyboard:
                      // en/fr input method:
                      //      1. The button will not trigger `onKeyEvent` if the text field is not empty.
                      //      2. The button will trigger `onKeyEvent` if the text field is empty.
                      // ko/zh/ja input method: the button will trigger `onKeyEvent`
                      //                     and the event will not popup if `KeyEventResult.handled` is returned.
                      onChanged: handleSoftKeyboardInput,
                    ).workaroundFreezeLinuxMint(),
            ),
          ];
          // Holding a virtual button while another finger drags needs both pointers in the canvas
          // recognizers (isSpecialHoldDragActive), so these stay inside the gesture region.
          if (!gFFI.ffiModel.touchMode) {
            paints.add(_mouseControls(FloatingMouseWidgets(ffi: gFFI)));
          }
          return paints;
        }()));
  }

  Widget getBodyForDesktopWithListener() {
    final ffiModel = Provider.of<FfiModel>(context);
    var paints = <Widget>[ImagePaint(ffiModel: ffiModel)];
    if (showCursorPaint) {
      final cursor = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: 'show-remote-cursor');
      if (ffiModel.keyboard || cursor) {
        paints.add(CursorPaint(widget.id));
      }
    }
    return Container(
        color: MyTheme.canvasColor, child: Stack(children: paints));
  }

  List<TTextMenu> _getMobileActionMenus() {
    if (gFFI.ffiModel.pi.platform != kPeerPlatformAndroid ||
        !gFFI.ffiModel.keyboard) {
      return [];
    }
    final enabled = versionCmp(gFFI.ffiModel.pi.version, '1.2.7') >= 0;
    if (!enabled) return [];
    return [
      TTextMenu(
        child: Text(translate('Back')),
        onPressed: () => gFFI.inputModel.onMobileBack(),
      ),
      TTextMenu(
        child: Text(translate('Home')),
        onPressed: () => gFFI.inputModel.onMobileHome(),
      ),
      TTextMenu(
        child: Text(translate('Apps')),
        onPressed: () => gFFI.inputModel.onMobileApps(),
      ),
      TTextMenu(
        child: Text(translate('Volume up')),
        onPressed: () => gFFI.inputModel.onMobileVolumeUp(),
      ),
      TTextMenu(
        child: Text(translate('Volume down')),
        onPressed: () => gFFI.inputModel.onMobileVolumeDown(),
      ),
      TTextMenu(
        child: Text(translate('Power')),
        onPressed: () => gFFI.inputModel.onMobilePower(),
      ),
    ];
  }

  void showActions(String id) async {
    final size = MediaQuery.of(context).size;
    final x = 120.0;
    final y = size.height;
    final mobileActionMenus = _getMobileActionMenus();
    final menus = toolbarControls(context, id, gFFI);

    final List<PopupMenuEntry<int>> more = [
      ...mobileActionMenus
          .asMap()
          .entries
          .map((e) =>
              PopupMenuItem<int>(child: e.value.getChild(), value: e.key))
          .toList(),
      if (mobileActionMenus.isNotEmpty) PopupMenuDivider(),
      ...menus
          .asMap()
          .entries
          .map((e) => PopupMenuItem<int>(
              child: e.value.getChild(),
              value: e.key + mobileActionMenus.length))
          .toList(),
    ];
    () async {
      var index = await showMenu(
        context: context,
        position: RelativeRect.fromLTRB(x, y, x, y),
        items: more,
        elevation: 8,
      );
      if (index != null) {
        if (index < mobileActionMenus.length) {
          mobileActionMenus[index].onPressed?.call();
        } else if (index < mobileActionMenus.length + more.length) {
          menus[index - mobileActionMenus.length].onPressed?.call();
        }
      }
    }();
  }

  void _registerMobileChatShortcut() {
    if (!isMobile) return;
    gFFI.shortcutModel.register(kShortcutActionToggleChat,
        () => onPressedTextChat(widget.id, requestSoftKeyboard: false));
  }

  onPressedTextChat(String id, {bool requestSoftKeyboard = true}) {
    if (gFFI.chatModel.chatWindowOverlayEntry == null) {
      setState(() => _showEdit = false);
    }
    gFFI.chatModel.changeCurrentKey(MessageKey(id, ChatModel.clientModeID));
    gFFI.chatModel.toggleChatOverlay(requestSoftKeyboard: requestSoftKeyboard);
  }

  showChatOptions(String id) async {
    onPressVoiceCall() => bind.sessionRequestVoiceCall(sessionId: sessionId);
    onPressEndVoiceCall() => bind.sessionCloseVoiceCall(sessionId: sessionId);

    makeTextMenu(String label, Widget icon, VoidCallback onPressed,
            {TextStyle? labelStyle}) =>
        TTextMenu(
          child: Text(translate(label), style: labelStyle),
          trailingIcon: Transform.scale(
            scale: (isDesktop || isWebDesktop) ? 0.8 : 1,
            child: IgnorePointer(
              child: IconButton(
                onPressed: null,
                icon: icon,
              ),
            ),
          ),
          onPressed: onPressed,
        );

    final isInVoice = [
      VoiceCallStatus.waitingForResponse,
      VoiceCallStatus.connected
    ].contains(gFFI.chatModel.voiceCallStatus.value);
    if (!isInVoice &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarVoiceCall) == 'Y') {
      onPressedTextChat(id);
      return;
    }
    final menus = [
      makeTextMenu('Text chat', Icon(Icons.message, color: MyTheme.accent),
          () => onPressedTextChat(widget.id)),
      isInVoice
          ? makeTextMenu(
              'End voice call',
              SvgPicture.asset(
                'assets/call_wait.svg',
                colorFilter:
                    ColorFilter.mode(Colors.redAccent, BlendMode.srcIn),
              ),
              onPressEndVoiceCall,
              labelStyle: TextStyle(color: Colors.redAccent))
          : makeTextMenu(
              'Voice call',
              SvgPicture.asset(
                'assets/call_wait.svg',
                colorFilter: ColorFilter.mode(MyTheme.accent, BlendMode.srcIn),
              ),
              onPressVoiceCall),
    ];

    final menuItems = menus
        .asMap()
        .entries
        .map((e) => PopupMenuItem<int>(child: e.value.getChild(), value: e.key))
        .toList();
    Future.delayed(Duration.zero, () async {
      final size = MediaQuery.of(context).size;
      final x = 120.0;
      final y = size.height;
      var index = await showMenu(
        context: context,
        position: RelativeRect.fromLTRB(x, y, x, y),
        items: menuItems,
        elevation: 8,
      );
      if (index != null && index < menus.length) {
        menus[index].onPressed?.call();
      }
    });
  }

  /// aka changeTouchMode
  BottomAppBar getGestureHelp() {
    return BottomAppBar(
        child: SingleChildScrollView(
            controller: ScrollController(),
            padding: EdgeInsets.symmetric(vertical: 10),
            child: GestureHelp(
              touchMode: gFFI.ffiModel.touchMode,
              glide: isIOS && gFFI.ffiModel.isPeerWindows ? _glide : null,
              onTouchModeChange: (t) {
                gFFI.ffiModel.toggleTouchMode();
                final v = gFFI.ffiModel.touchMode ? 'Y' : 'N';
                bind.mainSetLocalOption(key: kOptionTouchMode, value: v);
              },
              virtualMouseMode: gFFI.ffiModel.virtualMouseMode,
              inputModel: gFFI.inputModel,
            )));
  }

  // * Currently mobile does not enable map mode
  // void changePhysicalKeyboardInputMode() async {
  //   var current = await bind.sessionGetKeyboardMode(id: widget.id) ?? "legacy";
  //   gFFI.dialogManager.show((setState, close) {
  //     void setMode(String? v) async {
  //       await bind.sessionSetKeyboardMode(id: widget.id, value: v ?? "");
  //       setState(() => current = v ?? '');
  //       Future.delayed(Duration(milliseconds: 300), close);
  //     }
  //
  //     return CustomAlertDialog(
  //         title: Text(translate('Physical Keyboard Input Mode')),
  //         content: Column(mainAxisSize: MainAxisSize.min, children: [
  //           getRadio('Legacy mode', 'legacy', current, setMode),
  //           getRadio('Map mode', 'map', current, setMode),
  //         ]));
  //   }, clickMaskDismiss: true);
  // }
}

class KeyHelpTools extends StatefulWidget {
  final bool keyboardIsVisible;
  final bool showGestureHelp;

  /// need to show by external request, etc [keyboardIsVisible] or [changeTouchMode]
  bool get requestShow => keyboardIsVisible || showGestureHelp;

  KeyHelpTools(
      {required this.keyboardIsVisible, required this.showGestureHelp});

  @override
  State<KeyHelpTools> createState() => _KeyHelpToolsState();
}

class _KeyHelpToolsState extends State<KeyHelpTools> {
  var _more = true;
  var _fn = false;
  var _pin = false;
  final _keyboardVisibilityController = KeyboardVisibilityController();
  final _key = GlobalKey();

  InputModel get inputModel => gFFI.inputModel;

  Widget wrap(String text, void Function() onPressed,
      {bool? active, IconData? icon}) {
    return TextButton(
        style: TextButton.styleFrom(
          minimumSize: Size(0, 0),
          padding: EdgeInsets.symmetric(vertical: 10, horizontal: 9.75),
          //adds padding inside the button
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          //limits the touch area to the button area
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5.0),
          ),
          backgroundColor: active == true ? MyTheme.accent80 : null,
        ),
        child: icon != null
            ? Icon(icon, size: 14, color: Colors.white)
            : Text(translate(text),
                style: TextStyle(color: Colors.white, fontSize: 11)),
        onPressed: onPressed);
  }

  _updateRect() {
    RenderObject? renderObject = _key.currentContext?.findRenderObject();
    if (renderObject == null) {
      return;
    }
    if (renderObject is RenderBox) {
      final size = renderObject.size;
      Offset pos = renderObject.localToGlobal(Offset.zero);
      gFFI.cursorModel.keyHelpToolsVisibilityChanged(
          Rect.fromLTWH(pos.dx, pos.dy, size.width, size.height),
          widget.keyboardIsVisible);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = HardwareKeyboard.instance;
    // Keep touch selections visible without physical modifiers opening the bar.
    final hasTouchModifier = (inputModel.ctrl && !keyboard.isControlPressed) ||
        (inputModel.alt && !keyboard.isAltPressed) ||
        (inputModel.shift && !keyboard.isShiftPressed) ||
        (inputModel.command && !keyboard.isMetaPressed);
    if (!_pin && !hasTouchModifier && !widget.requestShow) {
      gFFI.cursorModel
          .keyHelpToolsVisibilityChanged(null, widget.keyboardIsVisible);
      return Offstage();
    }
    final size = MediaQuery.of(context).size;

    final pi = gFFI.ffiModel.pi;
    final isMac = pi.platform == kPeerPlatformMacOS;
    final isWin = pi.platform == kPeerPlatformWindows;
    final isLinux = pi.platform == kPeerPlatformLinux;
    final modifiers = <Widget>[
      wrap('Ctrl ', () {
        setState(() => inputModel.ctrl = !inputModel.ctrl);
      }, active: inputModel.ctrl),
      wrap(' Alt ', () {
        setState(() => inputModel.alt = !inputModel.alt);
      }, active: inputModel.alt),
      wrap('Shift', () {
        setState(() => inputModel.shift = !inputModel.shift);
      }, active: inputModel.shift),
      wrap(isMac ? ' Cmd ' : ' Win ', () {
        setState(() => inputModel.command = !inputModel.command);
      }, active: inputModel.command),
    ];
    final keys = <Widget>[
      wrap(
          ' Fn ',
          () => setState(
                () {
                  _fn = !_fn;
                  if (_fn) {
                    _more = false;
                  }
                },
              ),
          active: _fn),
      wrap(
          '',
          () => setState(
                () => _pin = !_pin,
              ),
          active: _pin,
          icon: Icons.push_pin),
      wrap(
          ' ... ',
          () => setState(
                () {
                  _more = !_more;
                  if (_more) {
                    _fn = false;
                  }
                },
              ),
          active: _more),
    ];
    final fn = <Widget>[
      SizedBox(width: 9999),
    ];
    for (var i = 1; i <= 12; ++i) {
      final name = 'F$i';
      fn.add(wrap(name, () {
        inputModel.inputKey('VK_$name');
      }));
    }
    final more = <Widget>[
      SizedBox(width: 9999),
      wrap('Esc', () {
        inputModel.inputKey('VK_ESCAPE');
      }),
      wrap('Tab', () {
        inputModel.inputKey('VK_TAB');
      }),
      wrap('Home', () {
        inputModel.inputKey('VK_HOME');
      }),
      wrap('End', () {
        inputModel.inputKey('VK_END');
      }),
      wrap('Ins', () {
        inputModel.inputKey('VK_INSERT');
      }),
      wrap('Del', () {
        inputModel.inputKey('VK_DELETE');
      }),
      wrap('PgUp', () {
        inputModel.inputKey('VK_PRIOR');
      }),
      wrap('PgDn', () {
        inputModel.inputKey('VK_NEXT');
      }),
      // to-do: support PrtScr on Mac
      if (isWin || isLinux)
        wrap('PrtScr', () {
          inputModel.inputKey('VK_SNAPSHOT');
        }),
      if (isWin || isLinux)
        wrap('ScrollLock', () {
          inputModel.inputKey('VK_SCROLL');
        }),
      if (isWin || isLinux)
        wrap('Pause', () {
          inputModel.inputKey('VK_PAUSE');
        }),
      if (isWin || isLinux)
        // Maybe it's better to call it "Menu"
        // https://en.wikipedia.org/wiki/Menu_key
        wrap('Menu', () {
          inputModel.inputKey('Apps');
        }),
      wrap('Enter', () {
        inputModel.inputKey('VK_ENTER');
      }),
      SizedBox(width: 9999),
      wrap('', () {
        inputModel.inputKey('VK_LEFT');
      }, icon: Icons.keyboard_arrow_left),
      wrap('', () {
        inputModel.inputKey('VK_UP');
      }, icon: Icons.keyboard_arrow_up),
      wrap('', () {
        inputModel.inputKey('VK_DOWN');
      }, icon: Icons.keyboard_arrow_down),
      wrap('', () {
        inputModel.inputKey('VK_RIGHT');
      }, icon: Icons.keyboard_arrow_right),
      wrap(isMac ? 'Cmd+C' : 'Ctrl+C', () {
        sendPrompt(isMac, 'VK_C');
      }),
      wrap(isMac ? 'Cmd+V' : 'Ctrl+V', () {
        sendPrompt(isMac, 'VK_V');
      }),
      wrap(isMac ? 'Cmd+S' : 'Ctrl+S', () {
        sendPrompt(isMac, 'VK_S');
      }),
    ];
    final space = size.width > 320 ? 4.0 : 2.0;
    // 500 ms is long enough for this widget to be built!
    Future.delayed(Duration(milliseconds: 500), () {
      _updateRect();
    });
    return Container(
        key: _key,
        color: Color(0xAA000000),
        padding: EdgeInsets.only(
            top: _keyboardVisibilityController.isVisible ? 24 : 4, bottom: 8),
        child: Wrap(
          spacing: space,
          runSpacing: space,
          children: <Widget>[SizedBox(width: 9999)] +
              modifiers +
              keys +
              (_fn ? fn : []) +
              (_more ? more : []),
        ));
  }
}

class ImagePaint extends StatelessWidget {
  final FfiModel ffiModel;
  ImagePaint({Key? key, required this.ffiModel}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<ImageModel>(context);
    final c = Provider.of<CanvasModel>(context);
    var s = c.scale;
    if (ffiModel.isPeerLinux) {
      final displays = ffiModel.pi.getCurDisplays();
      if (displays.isNotEmpty) {
        s = s / displays[0].scale;
      }
    }
    final adjust = c.getAdjustY();
    return m.ruangPaint(CustomPaint(
      painter: ImagePainter(
          image: m.image, x: c.x / s, y: (c.y + adjust) / s, scale: s),
    ));
  }
}

class CursorPaint extends StatelessWidget {
  late final String id;
  CursorPaint(this.id);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<CursorModel>(context);
    final c = Provider.of<CanvasModel>(context);
    final ffiModel = Provider.of<FfiModel>(context);
    final s = c.scale;
    double hotx = m.hotx;
    double hoty = m.hoty;
    var image = m.image;
    if (image == null) {
      if (preDefaultCursor.image != null) {
        image = preDefaultCursor.image;
        hotx = preDefaultCursor.image!.width / 2;
        hoty = preDefaultCursor.image!.height / 2;
      }
    }
    if (preForbiddenCursor.image != null &&
        !ffiModel.viewOnly &&
        !ffiModel.keyboard &&
        !ShowRemoteCursorState.find(id).value) {
      image = preForbiddenCursor.image;
      hotx = preForbiddenCursor.image!.width / 2;
      hoty = preForbiddenCursor.image!.height / 2;
    }
    if (image == null) {
      return Offstage();
    }

    final minSize = 12.0;
    double mins =
        minSize / (image.width > image.height ? image.width : image.height);
    double factor = 1.0;
    if (s < mins) {
      factor = s / mins;
    }
    final s2 = s < mins ? mins : s;
    final adjust = c.getAdjustY();
    return CustomPaint(
      painter: ImagePainter(
          image: image,
          x: (m.x - hotx) * factor + c.x / s2,
          y: (m.y - hoty) * factor + (c.y + adjust) / s2,
          scale: s2),
    );
  }
}

// The session owns these overlays. Keep local keys in the panel and
// let the session dialog manager remove it on disconnect.
class _RuangOverlay extends CustomAlertDialog {
  const _RuangOverlay({required super.content, required super.onCancel});
  static const tag = 'ruang-session-panel';

  @override
  Widget build(BuildContext context) =>
      RuangPanel(onCancel: () => onCancel?.call(), child: content);
}

void _showRuangOptions(
    OverlayDialogManager dialogManager, AdaptiveDisplay adaptive) {
  final monitor = adaptive.monitor();
  if (monitor == null || (isIOS && dialogManager.existing(_RuangOverlay.tag))) {
    return;
  }
  dialogManager.show((_, dismiss, context) {
    if (isIOS) {
      return _RuangOverlay(
        onCancel: () => dismiss(),
        content: AdaptiveDisplayOptions(
          ios: true,
          controller: adaptive,
          monitor: monitor,
          close: () => dismiss(),
        ),
      );
    }
    return CustomAlertDialog(
      title: const Text('Ruang'),
      content: AdaptiveDisplayOptions(
        controller: adaptive,
        monitor: monitor,
        close: () => dismiss(),
      ),
    );
  }, tag: isIOS ? _RuangOverlay.tag : null, clickMaskDismiss: true, backDismiss: true)
      .then((_) => _disableAndroidSoftKeyboard());
}

void showOptions(
    BuildContext context, String id, OverlayDialogManager dialogManager,
    {AdaptiveDisplay? adaptive, ValueChanged<int>? onSwitch}) async {
  var displays = <Widget>[];
  final pi = gFFI.ffiModel.pi;
  final image = gFFI.ffiModel.getConnectionImageText();
  if (image != null) {
    displays.add(Padding(padding: const EdgeInsets.only(top: 8), child: image));
  }
  final privacyModeState = PrivacyModeState.find(id);
  if (pi.displays.length > 1 &&
      pi.currentDisplay != kAllDisplayValue &&
      (privacyModeState.isEmpty ||
          allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value))) {
    final cur = pi.currentDisplay;
    final children = <Widget>[];
    final isDarkTheme = MyTheme.currentThemeMode() == ThemeMode.dark;
    final numColorSelected = Colors.white;
    final numColorUnselected = isDarkTheme ? Colors.grey : Colors.black87;
    // We can't use `Theme.of(context).primaryColor` here, the color is:
    // - light theme: 0xff2196f3 (Colors.blue)
    // - dark theme: 0xff212121 (the canvas color?)
    final numBgSelected =
        Theme.of(context).colorScheme.primary.withOpacity(0.6);
    for (var i = 0; i < pi.displays.length; ++i) {
      children.add(InkWell(
          onTap: () {
            if (i == cur) return;
            adaptive?.stop();
            if (onSwitch != null) {
              onSwitch(i);
            } else {
              openMonitorInTheSameTab(i, gFFI, pi);
            }
            gFFI.dialogManager.dismissAll();
          },
          child: Ink(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).hintColor),
                  borderRadius: BorderRadius.circular(2),
                  color: i == cur ? numBgSelected : null),
              child: Center(
                  child: Text((i + 1).toString(),
                      style: TextStyle(
                          color:
                              i == cur ? numColorSelected : numColorUnselected,
                          fontWeight: FontWeight.bold))))));
    }
    displays.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: children,
        )));
  }
  if (displays.isNotEmpty) {
    displays.add(const Divider(color: MyTheme.border));
  }

  List<TRadioMenu<String>> viewStyleRadios =
      await toolbarViewStyle(context, id, gFFI);
  List<TRadioMenu<String>> imageQualityRadios =
      await toolbarImageQuality(context, id, gFFI);
  List<TRadioMenu<String>> codecRadios = await toolbarCodec(context, id, gFFI);
  List<TToggleMenu> cursorToggles = await toolbarCursor(context, id, gFFI);
  List<TToggleMenu> displayToggles =
      await toolbarDisplayToggle(context, id, gFFI);
  if (isMobile) {
    displayToggles.insert(
        0,
        TToggleMenu(
            child: Text(translate('Lock canvas')),
            value: gFFI.canvasModel.locked,
            onChanged: (value) => gFFI.canvasModel.setLocked(value == true)));
  }

  List<TToggleMenu> privacyModeList = [];
  if ((gFFI.ffiModel.pi.features.privacyMode && gFFI.ffiModel.keyboard) ||
      privacyModeState.isNotEmpty) {
    privacyModeList = toolbarPrivacyMode(privacyModeState, context, id, gFFI);
    if (privacyModeList.length == 1) {
      displayToggles.add(privacyModeList[0]);
    }
  }

  dialogManager.show((setState, close, context) {
    var viewStyle =
        (viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : '').obs;
    var imageQuality =
        (imageQualityRadios.isNotEmpty ? imageQualityRadios[0].groupValue : '')
            .obs;
    var codec = (codecRadios.isNotEmpty ? codecRadios[0].groupValue : '').obs;
    final monitor = adaptive?.monitor();
    final radios = [
      if (adaptive != null && monitor != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tablet_mac),
          title: const Text('Ruang'),
          selected: adaptive.mode != FitMode.off,
          subtitle: Text('Monitor ${monitor.index + 1}  ·  '
              '${monitor.current.width} × ${monitor.current.height}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            close();
            _showRuangOptions(dialogManager, adaptive);
          },
        ),
      for (var e in viewStyleRadios)
        Obx(() => getRadio<String>(
            e.child,
            e.value,
            viewStyle.value,
            e.onChanged != null
                ? (v) {
                    adaptive?.stop();
                    e.onChanged?.call(v);
                    if (v != null) viewStyle.value = v;
                  }
                : null)),
      // Show custom scale controls when custom view style is selected
      Obx(() => viewStyle.value == kRemoteViewStyleCustom
          ? MobileCustomScaleControls(ffi: gFFI)
          : const SizedBox.shrink()),
      const Divider(color: MyTheme.border),
      for (var e in imageQualityRadios)
        Obx(() => getRadio<String>(
            e.child,
            e.value,
            imageQuality.value,
            e.onChanged != null
                ? (v) {
                    e.onChanged?.call(v);
                    if (v != null) imageQuality.value = v;
                  }
                : null)),
      const Divider(color: MyTheme.border),
      for (var e in codecRadios)
        Obx(() => getRadio<String>(
            e.child,
            e.value,
            codec.value,
            e.onChanged != null
                ? (v) {
                    e.onChanged?.call(v);
                    if (v != null) codec.value = v;
                  }
                : null)),
      if (codecRadios.isNotEmpty) const Divider(color: MyTheme.border),
    ];
    final rxCursorToggleValues = cursorToggles.map((e) => e.value.obs).toList();
    final cursorTogglesList = cursorToggles
        .asMap()
        .entries
        .map((e) => Obx(() => CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            value: rxCursorToggleValues[e.key].value,
            onChanged: e.value.onChanged != null
                ? (v) {
                    e.value.onChanged?.call(v);
                    if (v != null) rxCursorToggleValues[e.key].value = v;
                  }
                : null,
            title: e.value.child)))
        .toList();

    final rxToggleValues = displayToggles.map((e) => e.value.obs).toList();
    final displayTogglesList = displayToggles
        .asMap()
        .entries
        .map((e) => Obx(() => CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            value: rxToggleValues[e.key].value,
            onChanged: e.value.onChanged != null
                ? (v) {
                    e.value.onChanged?.call(v);
                    if (v != null) rxToggleValues[e.key].value = v;
                  }
                : null,
            title: e.value.child)))
        .toList();
    final toggles = [
      ...cursorTogglesList,
      if (cursorToggles.isNotEmpty) const Divider(color: MyTheme.border),
      ...displayTogglesList,
    ];

    Widget privacyModeWidget = Offstage();
    if (privacyModeList.length > 1) {
      privacyModeWidget = ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: Text(translate('Privacy mode')),
        onTap: () => setPrivacyModeDialog(
            dialogManager, privacyModeList, privacyModeState),
      );
    }

    var popupDialogMenus = List<Widget>.empty(growable: true);
    final resolution = getResolutionMenu(gFFI, id, adaptive: adaptive);
    if (resolution != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: resolution.child,
        onTap: () {
          close();
          resolution.onPressed?.call();
        },
      ));
    }
    final virtualDisplayMenu = getVirtualDisplayMenu(gFFI, id);
    if (virtualDisplayMenu != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: virtualDisplayMenu.child,
        onTap: () {
          close();
          virtualDisplayMenu.onPressed?.call();
        },
      ));
    }
    if (popupDialogMenus.isNotEmpty) {
      popupDialogMenus.add(const Divider(color: MyTheme.border));
    }

    return CustomAlertDialog(
      content: Column(
          mainAxisSize: MainAxisSize.min,
          children: displays +
              radios +
              popupDialogMenus +
              toggles +
              [privacyModeWidget]),
    );
  }, clickMaskDismiss: true, backDismiss: true).then((value) {
    _disableAndroidSoftKeyboard();
  });
}

TTextMenu? getVirtualDisplayMenu(FFI ffi, String id) {
  if (!showVirtualDisplayMenu(ffi)) {
    return null;
  }
  return TTextMenu(
    child: Text(translate("Virtual display")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = getVirtualDisplayMenuChildren(ffi, id, close);
        return CustomAlertDialog(
          title: Text(translate('Virtual display')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        _disableAndroidSoftKeyboard();
      });
    },
  );
}

TTextMenu? getResolutionMenu(FFI ffi, String id, {AdaptiveDisplay? adaptive}) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final resolutions = pi.resolutions;
  final display = pi.tryGetDisplayIfNotAllDisplay(display: pi.currentDisplay);

  final visible =
      ffiModel.keyboard && (resolutions.length > 1) && display != null;
  if (!visible) return null;

  return TTextMenu(
    child: Text(translate("Resolution")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = resolutions
            .map((e) => getRadio<String>(
                  Text('${e.width}x${e.height}'),
                  '${e.width}x${e.height}',
                  '${display.width}x${display.height}',
                  (value) {
                    close();
                    adaptive?.stop(restore: false);
                    bind.sessionChangeResolution(
                      sessionId: ffi.sessionId,
                      display: pi.currentDisplay,
                      width: e.width,
                      height: e.height,
                    );
                  },
                ))
            .toList();
        return CustomAlertDialog(
          title: Text(translate('Resolution')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        _disableAndroidSoftKeyboard();
      });
    },
  );
}

void sendPrompt(bool isMac, String key) {
  final old = isMac ? gFFI.inputModel.command : gFFI.inputModel.ctrl;
  if (isMac) {
    gFFI.inputModel.command = true;
  } else {
    gFFI.inputModel.ctrl = true;
  }
  gFFI.inputModel.inputKey(key);
  if (isMac) {
    gFFI.inputModel.command = old;
  } else {
    gFFI.inputModel.ctrl = old;
  }
}

class FABLocation extends FloatingActionButtonLocation {
  FloatingActionButtonLocation location;
  double offsetX;
  double offsetY;
  FABLocation(this.location, this.offsetX, this.offsetY);

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final offset = location.getOffset(scaffoldGeometry);
    return Offset(offset.dx + offsetX, offset.dy + offsetY);
  }
}
