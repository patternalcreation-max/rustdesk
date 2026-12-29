import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'dart:typed_data';
import 'package:uuid/uuid.dart';

typedef RuangReply = Map<String, dynamic>;

/// Session boundaries that scope a verified focus response. The link epoch is
/// read directly from [RuangLink], while navigation and display ownership are
/// supplied by the active session.
typedef RuangFocusContext = ({int inputEpoch, int display});

/// Links UI requests to one live RustDesk session. Never replay a timed-out
/// click, instruction or window selection on another connection.
class RuangLink {
  RuangLink({
    required this.allowed,
    required this.capabilities,
    required this.send,
    this.capabilitiesV2,
    this.allowSnip,
    this.allowPins,
    this.allowFront,
    this.allowPace,
    this.allowStage,
  });
  final bool Function() allowed;
  final int Function() capabilities;
  final int Function()? capabilitiesV2;
  final bool Function()? allowSnip, allowStage, allowPins, allowFront, allowPace;
  bool get canPace => supports(2) && allowPace?.call() == true;
  int? _pace;
  int _paceSerial = 0;

  // A single request selects the idle ceiling. The host already sees
  // authorized input, so gestures do not need a second round trip.
  Future<void> setIdleFps(int fps) async {
    if (!canPace || !const [0, 8, 15].contains(fps) || _pace == fps) return;
    final serial = ++_paceSerial;
    _pace = fps;
    final response = await request('video_pace', {'idle': fps});
    if (serial == _paceSerial && (!canPace || response?['idle'] != fps)) {
      _pace = null;
    }
  }

  bool get canFront => supports(2) && allowFront?.call() == true;
  bool get canPin => canSnip && allowPins?.call() == true;
  final pins = RuangPins();
  bool get canResizeStage => supports(64) && allowStage?.call() == true;
  bool get canSnip => supports(512) && allowSnip?.call() == true;
  final Future<void> Function(String message) send;

  static int _sequence = DateTime.now().microsecondsSinceEpoch;
  final _pending =
      <int, ({String op, Timer timer, Completer<RuangReply?> result})>{};
  int _epoch = 0;
  int get epoch => _epoch;
  bool _disposed = false;
  Future<void> _imageQueue = Future.value();
  bool supports(int mask) =>
      !_disposed && allowed() && (capabilities() & mask) == mask;

  bool get canCompose =>
      supports(1 | 8) && ((capabilitiesV2?.call() ?? 0) & 1) != 0;
  Future<RuangReply?> compose(String text, RuangField field,
      {required bool Function() valid, bool restore = true}) async {
    final start = epoch;
    bool live() => epoch == start && canCompose && valid();
    if (!live() ||
        !field.verified ||
        !RuangDraft.allowed(text, modern: true, terminal: field.terminal)) {
      return null;
    }
    final data = <String, dynamic>{
      'token': field.token,
      'field': field.field,
      'restore': restore,
    };
    if (utf8.encode(jsonEncode(text)).length <= 60000) {
      data['text'] = text;
    } else {
      final upload = const Uuid().v4();
      final bytes = utf8.encode(text);
      for (int p = 0, index = 0; p < bytes.length; p += 45000, ++index) {
        if (!live()) return null;
        final reply = await request('compose_chunk', {
          'upload': upload,
          'index': index,
          'size': bytes.length,
          'data': base64Encode(bytes.sublist(
              p, p + 45000 < bytes.length ? p + 45000 : bytes.length)),
        });
        if (reply?['index'] != index) return null;
      }
      data['upload'] = upload;
    }
    if (!live()) return null;
    final reply = await request('compose_deliver', data);
    return live() && reply?['pasted'] == true ? reply : null;
  }

  Future<RuangReply?> request(String op, [RuangReply data = const {}]) {
    const masks = {
      'focus': 1,
      'windows': 2,
      'front_wait': 2,
      'video_pace': 2,
      'activate': 2,
      'arrange': 64,
      'adapt': 128 | 64,
      'foreground': 128 | 64,
      'insert': 8,
      'compose_chunk': 1 | 8,
      'compose_deliver': 1 | 8,
      'image': 256,
      'imagepaste': 256,
      'copy': 512,
      'readcopy': 512,
      'snip_capture': 512,
      'snip_pin': 512,
      'snip_open': 512,
      'snip_clear': 512,
      'stage_resize': 64,
    };
    final pin = const {'snip_pin', 'snip_open', 'snip_clear'}.contains(op);
    if (op == 'video_pace' && !canPace) return Future.value();
    if (op == 'front_wait' && !canFront) return Future.value();
    if (pin && !canPin) return Future.value();
    if (op == 'stage_resize' && !canResizeStage) return Future.value();
    if (op == 'snip_capture' && !canSnip) return Future.value();
    final composing = op == 'compose_chunk' || op == 'compose_deliver';
    if (composing && !canCompose) return Future.value();
    final mask = masks[op];
    if (mask == null || !supports(mask) || _pending.length >= 12)
      return Future.value();
    final id = ++_sequence;
    final payload = <String, dynamic>{...data, 'op': op, 'id': id};
    if (utf8.encode(jsonEncode(payload)).length >
        (composing || op == 'insert' || op == 'image' ? 65536 : 1024))
      return Future.value();
    final reply = Completer<RuangReply?>();
    final timer = Timer(
      Duration(
        milliseconds: op == 'front_wait'
            ? 27000
            : op == 'focus'
                ? 700
                : op == 'snip_capture' || pin
                    ? 5000
                    : composing || op == 'insert' || op == 'imagepaste'
                        ? 30000
                        : op == 'image' || op == 'copy' || op == 'readcopy'
                            ? 8000
                            : 2600,
      ),
      () => _finish(id, null),
    );
    _pending[id] = (op: op, timer: timer, result: reply);
    Future<void> dispatch() async {
      if (!_pending.containsKey(id)) return;
      try {
        if (!supports(mask) ||
            (op == 'stage_resize' && !canResizeStage) ||
            (op == 'front_wait' && !canFront) ||
            (op == 'video_pace' && !canPace) ||
            (composing && !canCompose) ||
            (op == 'snip_capture' && !canSnip) ||
            (pin && !canPin)) {
          _finish(id, null);
          return;
        }
        await send(jsonEncode({'k': 'ruang-v1', 'v': payload}));
      } catch (_) {
        _finish(id, null);
      }
    }

    // Preserve the host's strictly increasing ids across asynchronous FFI
    // sends while allowing several chunk acknowledgements in flight.
    if (op == 'image' || op == 'readcopy') {
      _imageQueue = _imageQueue.then((_) => dispatch());
    } else {
      unawaited(dispatch());
    }
    return reply.future;
  }

  void accept(String message) {
    if (_disposed || message.length > 16384 || !allowed()) return;
    try {
      final data = jsonDecode(message);
      if (data is! RuangReply || data['id'] is! int || data['op'] is! String)
        return;
      final id = data['id'] as int;
      final item = _pending[id];
      if (item == null || data['op'] != item.op) return;
      _finish(id, data['ok'] == true ? data : null);
    } on FormatException {
      return;
    }
  }

  void _finish(int id, RuangReply? result) {
    final item = _pending.remove(id);
    if (item == null) return;
    item.timer.cancel();
    item.result.complete(result);
  }

  void invalidate() {
    _paceSerial++;
    _pace = null;
    pins.clear();
    _epoch++;
    for (final id in _pending.keys.toList()) {
      _finish(id, null);
    }
  }

  void dispose() {
    _disposed = true;
    invalidate();
  }
}

typedef RuangPin = ({
  int display,
  String slot,
  int width,
  int height,
  String thumb,
  DateTime until
});

class RuangPins {
  final _entries = <RuangPin>[];
  Timer? _expiry;

  bool add(int display, RuangReply reply, DateTime start) {
    final slot = reply['slot'],
        w = reply['w'],
        h = reply['h'],
        thumb = reply['thumb'];
    if (slot is! String ||
        !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
            .hasMatch(slot) ||
        w is! int ||
        h is! int ||
        w < 1 ||
        h < 1 ||
        w > 8192 ||
        h > 8192 ||
        w * h > 16777216 ||
        thumb is! String ||
        thumb.length > 15000) return false;
    try {
      // Only a single small lossless VP8L image. Reject animated or oversized containers before decoding.
      final bytes = base64Decode(thumb);
      if (bytes.length < 25 || bytes.length > 11000) return false;
      final data = ByteData.sublistView(bytes);
      if (data.getUint32(0) != 0x52494646 ||
          data.getUint32(4, Endian.little) != bytes.length - 8 ||
          data.getUint32(8) != 0x57454250 ||
          data.getUint32(12) != 0x5650384c ||
          bytes[20] != 0x2f) return false;
      final size = data.getUint32(16, Endian.little);
      if (size < 5 || 20 + size + (size & 1) != bytes.length) return false;
      final dims = data.getUint32(21, Endian.little);
      if ((dims & 0x3fff) >= 112 ||
          ((dims >> 14) & 0x3fff) >= 112 ||
          dims >> 29 != 0) return false;
    } on FormatException {
      return false;
    }
    _entries.removeWhere((p) => p.slot == slot);
    _entries.insert(0, (
      display: display,
      slot: slot,
      width: w,
      height: h,
      thumb: thumb,
      until: start.add(const Duration(minutes: 3))
    ));
    if (_entries.length > 8) _entries.removeLast();
    _expiry ??= Timer.periodic(
        const Duration(seconds: 1), (_) => _prune(DateTime.now()));
    return true;
  }

  void _prune(DateTime now) {
    _entries.removeWhere((e) => !now.isBefore(e.until));
    if (_entries.isEmpty) clear();
  }

  List<RuangPin> current(int display, DateTime now) {
    _prune(now);
    return _entries.where((e) => e.display == display).toList(growable: false);
  }

  void clear() {
    _expiry?.cancel();
    _expiry = null;
    _entries.clear();
  }
}

class RuangDraft {
  static bool allowed(String text,
      {required bool modern, bool terminal = false}) {
    if (text.isEmpty ||
        text.length > 524288 ||
        text.contains(
            RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u2028\u2029]')))
      return false;
    if ((terminal || !modern) && text.contains(RegExp(r'[\r\n\t\u2028\u2029]')))
      return false;
    return modern || utf8.encode(jsonEncode(text)).length <= 60000;
  }
}

class RuangField {
  final bool keyboardOnly, terminal;
  final String? token, field;
  final Rect? rect;
  final String state;
  RuangField(RuangReply reply)
      : terminal = reply['profile'] == 'terminal',
        keyboardOnly = reply['keyboardOnly'] == true,
        token = validToken(reply['token']),
        field = validToken(reply['field']),
        state = reply['state'] is String ? reply['state'] : 'unknown',
        rect = readBounds(reply);
  bool get editable => state == 'editable';
  bool get verified =>
      editable && !keyboardOnly && field != null && token != null;
  bool get canShowKeyboard =>
      verified || (editable && keyboardOnly && rect != null);
  static String? validToken(dynamic v) =>
      v is String && v.isNotEmpty && v.length <= 128 ? v : null;
  static Rect? readBounds(RuangReply r) {
    final values = [r['x'], r['y'], r['w'], r['h']];
    if (values.any((v) => v is! num || !v.isFinite || v.abs() > 1000000))
      return null;
    final nums = values.cast<num>().map((v) => v.toDouble()).toList();
    if (nums[2] < 0 || nums[3] <= 0) return null;
    return Rect.fromLTWH(nums[0], nums[1], nums[2], nums[3]);
  }
}

/// Whether a local field tap may open the Ruang keyboard. The caller still
/// owns session, preview, and access checks around this small policy gate.
bool ruangShouldShowKeyboard({
  required RuangField field,
  required bool external,
  required bool autoKeyboard,
  required bool previewActive,
}) =>
    autoKeyboard && !external && !previewActive && field.canShowKeyboard;

/// Shared seam for the session keyboard presentation path. The generic state
/// type keeps this helper testable without constructing a platform editor.
void ruangRequestKeyboard<T>({
  required T? Function() currentState,
  required void Function(T state) request,
  required void Function(void Function()) postFrame,
  required bool Function() canRetry,
}) {
  final state = currentState();
  if (state != null) {
    request(state);
  } else {
    postFrame(() {
      if (canRetry()) {
        final retry = currentState();
        if (retry != null) request(retry);
      }
    });
  }
}

/// A click may launch an async UIA probe. Only the latest deliberate click
/// can affect the on-screen keyboard, even if iOS returns hardware state late.
class RuangTyping {
  RuangTyping(
    this.link, {
    required this.hardware,
    required this.ready,
    required this.onFocus,
    this.context,
    this.nowMicros,
  });
  final RuangLink link;
  final Future<bool> Function() hardware;
  final bool Function() ready;
  final void Function(RuangField field, bool external) onFocus;
  final RuangFocusContext Function()? context;
  final int Function()? nowMicros;
  static const _leaseTtlMicros = 350000;
  final _clock = Stopwatch()..start();
  int _lastMicros = 0;
  int _leaseGeneration = 0;
  ({
    String field,
    String token,
    int linkEpoch,
    int inputEpoch,
    int display,
    int expiresMicros,
  })? _lease;
  int _serial = 0;
  bool _clickPending = false;
  RuangField? current;
  RuangField? bookmark;
  RuangField? _identifying;
  bool get identifying =>
      _identifying != null && identical(_identifying, current);

  Future<bool> identify(RuangField field, Future<void> Function() refresh,
      bool Function() active) async {
    final serial = _serial, epoch = link.epoch;
    _identifying = field;
    try {
      await refresh();
      return serial == _serial &&
          epoch == link.epoch &&
          identical(field, current) &&
          ready() &&
          active();
    } finally {
      if (identical(_identifying, field)) _identifying = null;
    }
  }

  void cancel({bool clear = false}) {
    _serial++;
    _clickPending = false;
    invalidateLease();
    current = null;
    if (clear) bookmark = null;
  }

  void dismiss() {
    _serial++;
    _clickPending = false;
    invalidateLease();
  }

  /// Drop only the verified-focus lease. The current field and bookmark stay
  /// available for the caller's existing safety checks.
  void invalidateLease() {
    _leaseGeneration++;
    _lease = null;
  }

  void onAppActivation() => invalidateLease();
  void onForegroundChange() {
    if (!_clickPending) invalidateLease();
  }
  void onFrontWindowChange() {
    if (!_clickPending) invalidateLease();
  }
  void onNavigationSuspension() => invalidateLease();
  void onAccessBlock() => invalidateLease();
  void onLinkEpochChange() => invalidateLease();
  void onDisplayChange() => invalidateLease();

  int _now() {
    final value = nowMicros?.call() ?? _clock.elapsedMicroseconds;
    // Production uses Stopwatch, and the test hook is expected to be
    // monotonic. Clamping protects a lease if a test clock or platform bridge
    // briefly reports an older sample.
    if (value > _lastMicros) _lastMicros = value;
    return _lastMicros;
  }

  RuangFocusContext _focusContext() =>
      context?.call() ?? (inputEpoch: 0, display: 0);

  bool _sameContext(RuangFocusContext a, RuangFocusContext b) =>
      a.inputEpoch == b.inputEpoch && a.display == b.display;

  bool _leaseMatches(RuangField field, RuangFocusContext focus) {
    final lease = _lease;
    return lease != null &&
        lease.field == field.field &&
        lease.token == field.token &&
        lease.linkEpoch == link.epoch &&
        lease.inputEpoch == focus.inputEpoch &&
        lease.display == focus.display &&
        _now() < lease.expiresMicros;
  }

  void _renewLease(
    RuangField field,
    RuangFocusContext focus,
    int generation,
    int serial,
    int epoch,
  ) {
    if (generation != _leaseGeneration ||
        serial != _serial ||
        epoch != link.epoch ||
        (current != null && !identical(field, current)) ||
        !field.verified ||
        !_sameContext(focus, _focusContext())) return;
    final now = _now();
    _lease = (
      field: field.field!,
      token: field.token!,
      linkEpoch: epoch,
      inputEpoch: focus.inputEpoch,
      display: focus.display,
      expiresMicros: now + _leaseTtlMicros,
    );
  }

  Future<void> click() async {
    cancel();
    if (!ready() || !link.supports(1)) return;
    _clickPending = true;
    final serial = _serial, epoch = link.epoch;
    final focus = _focusContext();
    final generation = _leaseGeneration;
    final keyboard = _hardwareAttached();
    try {
      final result = await link.request('focus');
      final external = await keyboard;
      if (result == null ||
          serial != _serial ||
          generation != _leaseGeneration ||
          epoch != link.epoch ||
          !ready() ||
          !link.supports(1) ||
          !_sameContext(focus, _focusContext())) return;
      final target = RuangField(result);
      current = target;
      if (target.verified) bookmark = target;
      if (target.state == 'protected' || target.keyboardOnly) bookmark = null;
      _renewLease(target, focus, generation, serial, epoch);
      onFocus(target, external);
    } finally {
      _clickPending = false;
    }
  }

  Future<bool> _hardwareAttached() async {
    try {
      return await hardware().timeout(const Duration(milliseconds: 220));
    } catch (_) {
      // iPadOS can still choose its input method for a verified edit.
      return false;
    }
  }

  Future<bool> stillFocused(RuangField? previous) async {
    if (previous == null ||
        !previous.verified ||
        (current != null && !identical(previous, current)) ||
        !link.supports(1))
      return false;
    final focus = _focusContext();
    if (_leaseMatches(previous, focus)) return true;
    final serial = _serial, epoch = link.epoch;
    final generation = ++_leaseGeneration;
    final result = await link.request('focus', {'field': previous.field});
    if (result == null ||
        serial != _serial ||
        generation != _leaseGeneration ||
        epoch != link.epoch ||
        !link.supports(1) ||
        !_sameContext(focus, _focusContext()) ||
        (current != null && !identical(previous, current))) return false;
    final now = RuangField(result);
    final matched = now.verified &&
        now.field == previous.field &&
        now.token == previous.token;
    if (matched) _renewLease(previous, focus, generation, serial, epoch);
    return matched;
  }
}
