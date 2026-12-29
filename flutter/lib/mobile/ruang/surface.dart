import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/adaptive_display.dart';
import 'performance.dart';

class RuangPreferences {
  RuangPreferences(this.read, this.write);
  static bool perPeer(String key) =>
      key == 'restore-pc' || key == 'motion' || key == 'pace' ||
      key == 'pinned-apps' || key.startsWith('chat-');
  factory RuangPreferences.forPeer(
    String id,
    String Function(String) read,
    void Function(String, String) write,
    String Function(String, String) readPeer,
    void Function(String, String, String) writePeer,
  ) =>
      RuangPreferences(
        (key) => perPeer(key) ? readPeer(id, key) : read(key),
        (key, value) =>
            perPeer(key) ? writePeer(id, key, value) : write(key, value),
      );
  final String Function(String) read;
  final void Function(String, String) write;
  final _local = <String, String>{};
  static const defaults = {
    'auto-hide': 'Y',
    'idle': '3500',
    'glass': 'auto',
    'taptic': 'Y',
    'curtain': 'Y',
    'protect-sharing': 'N',
    'hud': 'N',
    'auto-compose': 'Y',
    'restore-pc': 'Y',
    'motion': 'auto',
    'pace': 'adaptive',
    'pinned-apps': '',
    'idle-cover': '0',
    'live-apps': 'Y',
    'chat-Codex': 'Y',
    'chat-Claude': 'Y',
    'chat-ChatGPT': 'Y',
    'chat-Edge': 'N',
    'chat-Chrome': 'N',
    'chat-Cursor': 'N',
    'chat-Gemini': 'N',
    'crop-pad': 'Y',
    'smooth-scroll': 'Y',
    'momentum': 'Y',
    'wheel': '15',
    'zoom': '3',
    'auto-keyboard': 'Y',
    'follow': 'Y',
    'precision': 'N',
    'fast-taps': 'Y',
    'selection-assist': 'Y',
    'quick-tools': 'Y',
    'bar-top': 'N',
    'keys': '',
    'pause-preview': 'N',
    'gestures': 'Y',
    'edges': 'Y',
    'loupe': 'Y',
    'ripple': 'Y',
    'callout': 'Y',
    'native-snip': 'N',
  };
  String get(String key) {
    final v = _local[key] ?? read(key);
    return v.isEmpty ? defaults[key] ?? '' : v;
  }

  bool enabled(String key) => get(key) == 'Y';
  String choice(String key, List<String> options) {
    final v = get(key);
    return options.contains(v) ? v : defaults[key]!;
  }

  int get idleFps => switch (get('pace')) {
    'smooth' => 0,
    'eco' => 8,
    _ => 15,
  };
  Duration get idleCover => Duration(minutes: int.parse(
      choice('idle-cover', const ['0', '1', '3', '5'])));
  Duration get idle => Duration(
      milliseconds:
          int.parse(choice('idle', const ['2000', '3500', '6000', '10000'])));
  String get glass => choice('glass', const ['auto', 'dark', 'light', 'solid']);
  void save(String k, String v) {
    _local[k] = v;
    write(k, v);
  }

  bool chat(String? name) =>
      defaults.containsKey('chat-$name') && enabled('chat-$name');
  void reset({bool globalOnly = false}) {
    defaults.forEach((k, v) {
      if (!globalOnly || !perPeer(k)) save(k, v);
    });
  }
}

/// A one-shot iPad cover. Time in the background never counts as interaction.
class RuangIdleCover {
  RuangIdleCover(this.cover);
  final VoidCallback cover;
  Duration _delay = Duration.zero;
  Timer? _timer;
  bool _paused = false, _disposed = false;

  void setDelay(Duration delay) {
    if (_delay == delay) return;
    _delay = delay;
    activity();
  }

  void pause(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    activity();
  }

  void activity() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _paused || _delay <= Duration.zero) return;
    _timer = Timer(_delay, cover);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}

/// A screen cover or an open keyboard menu blocks local actions. Only
/// changes in remote grants and session identity invalidate private drafts.
class RuangInputAccess {
  const RuangInputAccess({required this.granted, required this.blocked});
  final bool granted, blocked;
  bool get canSend => granted && !blocked;

  RuangRoomSnapshot snapshot({
    required Object identity,
    required bool clipboard,
    required int caps,
    required String geometry,
  }) => (
    identity: identity,
    geometry: geometry,
    allowed: granted,
    clipboard: granted && clipboard,
    caps: caps,
  );
}

typedef RuangRoomSnapshot = ({
  Object identity,
  String geometry,
  bool allowed,
  bool clipboard,
  int caps,
});

extension RuangRoomAccess on RuangRoomSnapshot {
  bool losesAccess(RuangRoomSnapshot next) =>
      identity != next.identity ||
      (allowed && !next.allowed) ||
      (clipboard && !next.clipboard) ||
      (caps & ~next.caps) != 0;
}

enum SurfaceMode { reading, active, typing, composer, controls, overview, snip }

class RuangSurfaceController extends ChangeNotifier {
  SurfaceMode mode = SurfaceMode.active;
  Timer? _timer;
  void show(SurfaceMode next, {Duration? idle}) {
    _timer?.cancel();
    if (mode != next) {
      mode = next;
      notifyListeners();
    }
    if (idle != null && next == SurfaceMode.active) {
      _timer = Timer(idle, () => show(SurfaceMode.reading));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// A proposed workspace. Never change Windows display configuration on resize.
class RuangStage {
  const RuangStage(this.landscape, this.scale);
  final Size landscape;
  final int scale;
  Size get portrait => landscape.flipped;
  static RuangStage forTablet(Size points, {bool retina = false}) {
    if (points.shortestSide < 780)
      return const RuangStage(Size(1700, 1116), 175);
    final large = points.shortestSide >= 1000;
    if (retina)
      return RuangStage(
          large ? const Size(2752, 2064) : const Size(2420, 1668), 200);
    return RuangStage(
        large ? const Size(2064, 1548) : const Size(1816, 1252), 150);
  }

  Offset origin(Iterable<Rect> monitors) => Offset(
      monitors.fold<double>(
          0,
          (right, monitor) =>
              monitor.isFinite ? math.max(right, monitor.right) : right),
      0);
}

/// Manually resize a pre-existing RustDesk IDD only. A sent request is
/// never considered applied until the same virtual screen reports its size.
class RuangVirtualStage {
  RuangVirtualStage({required this.monitor, required this.request, this.scope});
  final Object? Function()? scope;
  Object? _owner;
  final AdaptiveMonitor? Function() monitor;
  final Future<void> Function(int, DisplayMode) request;
  AdaptiveMonitor? _original;
  DisplayMode? _owned;
  bool busy = false;
  bool get canRestore {
    final current = monitor();
    return current != null &&
        scope?.call() == _owner &&
        current.virtual &&
        current.current == _owned &&
        _original?.matches(current) == true;
  }

  Future<bool> apply(DisplayMode target) async {
    final before = monitor();
    if (busy ||
        before == null ||
        !before.virtual ||
        target.width < 480 ||
        target.height < 480 ||
        target.width > 3840 ||
        target.height > 3840) return false;
    if (before.current == target) return true;
    final owner = scope?.call();
    final original = canRestore ? _original! : before;
    busy = true;
    try {
      try {
        await request(before.index, target)
            .timeout(const Duration(milliseconds: 2600));
      } on Exception {
        // A geometry event can invalidate the link before its receipt arrives.
        // Only an observed target in this same scope can confirm the resize.
      }
      for (int n = 0; n <= 30; n++) {
        final now = monitor();
        if (now == null ||
            scope?.call() != owner ||
            !now.virtual ||
            !before.matches(now)) return false;
        if (now.current == target) {
          _owned = target == original.current ? null : target;
          _original = _owned == null ? null : original;
          _owner = _owned == null ? null : owner;
          return true;
        }
        if (now.current != before.current || n == 30) return false;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return false;
    } on Exception {
      return false;
    } finally {
      busy = false;
    }
  }

  Future<bool> rotate() async {
    final screen = monitor();
    if (screen == null || !screen.virtual) return false;
    return apply((width: screen.current.height, height: screen.current.width));
  }

  Future<bool> restore() async => canRestore && await apply(_original!.current);
}

class RuangNativeBridge {
  static const channel = MethodChannel('ruang/ipad');
  static Future<void> set(String key, bool value) async {
    try {
      await channel.invokeMethod<bool>(key, value);
    } on MissingPluginException {
      // Older runners continue with standard iPadOS input behaviour.
    } on PlatformException {
      debugPrint('Ruang native preference unavailable');
    }
  }
}

class RuangGlass extends StatelessWidget {
  const RuangGlass(
      {super.key,
      required this.child,
      this.style = 'auto',
      this.radius = 26,
      this.opacity = .88,
      this.blur = 15,
      this.quality = RuangGlassQuality.full});
  final Widget child;
  final String style;
  final double radius;
  final double opacity;
  final double blur;
  final RuangGlassQuality quality;
  @override
  Widget build(BuildContext context) {
    final light = style == 'light' ||
        (style == 'auto' && Theme.of(context).brightness == Brightness.light);
    final solid = style == 'solid' ||
        quality == RuangGlassQuality.solid ||
        MediaQuery.highContrastOf(context) ||
        MediaQuery.disableAnimationsOf(context);
    final effectiveBlur =
        quality == RuangGlassQuality.lowBlur ? 5.0 : blur;
    final surface = light ? const Color(0xfff6fcfa) : const Color(0xff102427);
    final ink = light ? const Color(0xff112f33) : const Color(0xfff0f9f7);
    final rounded = BorderRadius.circular(radius);
    final body = Theme(
        data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xff008977),
                brightness: light ? Brightness.light : Brightness.dark),
            listTileTheme: ListTileThemeData(iconColor: ink, textColor: ink),
            textTheme: Theme.of(context)
                .textTheme
                .apply(bodyColor: ink, displayColor: ink),
            disabledColor: ink.withOpacity(.54)),
        child: Material(
            color: surface.withOpacity(solid ? 1 : opacity),
            child: IconTheme(
                data: IconThemeData(color: ink, size: 21),
                child: DefaultTextStyle(
                    style: TextStyle(
                        fontFamily:
                            Theme.of(context).textTheme.bodyMedium?.fontFamily,
                        color: ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600),
                    child: child))));
    return DecoratedBox(
        decoration: BoxDecoration(borderRadius: rounded, boxShadow: const [
          BoxShadow(
              color: Color(0x31052024), blurRadius: 22, offset: Offset(0, 7))
        ]),
        child: ClipRRect(
            borderRadius: rounded,
            child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                    borderRadius: rounded,
                    border: Border.all(
                        color: light ? Colors.black12 : Colors.white24,
                        width: .75)),
                child: solid
                    ? body
                    : BackdropFilter(
                        filter: ImageFilter.blur(
                            sigmaX: effectiveBlur, sigmaY: effectiveBlur),
                        child: body))));
  }
}
