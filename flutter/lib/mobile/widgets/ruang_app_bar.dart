import 'package:flutter/gestures.dart'
    show DragStartBehavior, kLongPressTimeout;
import 'package:flutter/material.dart';

import 'ruang_app_icon.dart';
import 'ruang_dock.dart' show dockLabel;
import 'ruang_navigation.dart' show RuangApp;

const _accent = Color(0xffcac6ff);
const _ink = Color(0xff19182e);

class RuangAppTab extends StatelessWidget {
  const RuangAppTab({
    super.key,
    required this.dockedTop,
    required this.onShow,
    this.onNewline,
    this.onSubmit,
  });

  static const double height = RuangAppBar.height;
  final bool dockedTop;
  final VoidCallback? onShow;
  final VoidCallback? onNewline, onSubmit;

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
        child: _Plate(
          builder: (width) => [
            ..._chatKeys(width, onNewline, onSubmit),
            _toggle(width, dockedTop, false, onShow),
          ],
        ),
      );
}

class _Plate extends StatelessWidget {
  const _Plate({required this.builder});
  final List<Widget> Function(double width) builder;

  @override
  Widget build(BuildContext context) => Container(
        height: RuangAppBar.height,
        constraints: const BoxConstraints(maxWidth: 900),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xf3272936), Color(0xf51a1c27)],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
          boxShadow: const [
            BoxShadow(
                color: Colors.black26, blurRadius: 18, offset: Offset(0, 5)),
            BoxShadow(
                color: Colors.black12, blurRadius: 4, offset: Offset(0, 1)),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: LayoutBuilder(
            builder: (_, box) => Row(
              mainAxisSize: MainAxisSize.min,
              children: builder(box.maxWidth),
            ),
          ),
        ),
      );
}

// Both states share the rightmost hit target, including with a keyboard up.
double _toggleWidth(double width) => width >= 340
    ? 80
    : width >= 270
        ? 64
        : 44;

Widget _toggle(double width, bool top, bool expanded, VoidCallback? action) {
  final size = _toggleWidth(width);
  final color = action == null ? Colors.white54 : _accent;
  return Tooltip(
    message: expanded
        ? dockLabel('Hide app bar', 'Sembunyikan bilah aplikasi')
        : dockLabel('Show app bar', 'Tampilkan bilah aplikasi'),
    child: InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(14),
      onTap: action,
      child: SizedBox(
        width: size,
        height: 44,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (size > 44)
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    expanded
                        ? dockLabel('Hide', 'Ciutkan')
                        : dockLabel('Apps', 'Aplikasi'),
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              )
            else if (!expanded)
              Icon(Icons.apps_rounded, size: 19, color: color),
            Icon(
                top == expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 21,
                color: color),
          ],
        ),
      ),
    ),
  );
}

(double, double) _keyWidths(double width) => switch (width) {
      >= 500 => (104, 122),
      >= 350 => (76, 90),
      >= 270 => (64, 76),
      _ => (44, 52),
    };

List<Widget> _chatKeys(
  double width,
  VoidCallback? newline,
  VoidCallback? submit, {
  Object? identity,
  bool locked = false,
}) {
  final (lineWidth, sendWidth) = _keyWidths(width);
  return [
    if (newline != null)
      InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(13),
        onTap: locked ? null : newline,
        child: _keyFace(
          lineWidth,
          Icons.keyboard_return_rounded,
          dockLabel('New line', 'Baris baru'),
          color: locked ? Colors.white54 : Colors.white,
        ),
      ),
    if (submit != null)
      RuangHoldToSend(
        key: ValueKey((identity, locked)),
        width: sendWidth,
        submit: locked ? null : submit,
      ),
  ];
}

Widget _keyFace(double width, IconData icon, String text,
    {required Color color}) {
  final wide = width >= 100;
  return SizedBox(
    width: width,
    height: 44,
    child: Flex(
      direction: wide ? Axis.horizontal : Axis.vertical,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: wide ? 18 : 16, color: color),
        if (wide) const SizedBox(width: 5),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: wide ? 13 : 12,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class RuangHoldToSend extends StatefulWidget {
  const RuangHoldToSend({super.key, required this.width, required this.submit});
  final double width;
  final VoidCallback? submit;

  @override
  State<RuangHoldToSend> createState() => RuangHoldToSendState();
}

class RuangHoldToSendState extends State<RuangHoldToSend>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: kLongPressTimeout,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The gesture recognizer alone authorizes a send. The animation can
        // never trigger an action, even when the system reduces motion.
        onLongPressDown:
            widget.submit == null ? null : (_) => _progress.forward(from: 0),
        onLongPressCancel: _progress.reset,
        onLongPressEnd: (_) => _progress.reset(),
        onLongPress: widget.submit,
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: widget.submit == null ? Colors.white38 : _accent,
                    child: AnimatedBuilder(
                      animation: _progress,
                      builder: (_, child) => FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: _progress.value,
                        child: child,
                      ),
                      child: const ColoredBox(color: Color(0xff8fe3cb)),
                    ),
                  ),
                ),
              ),
            ),
            _keyFace(
              widget.width,
              Icons.arrow_upward_rounded,
              dockLabel('Hold to send', 'Tahan kirim'),
              color: _ink,
            ),
          ],
        ),
      );
}

class RuangAppBar extends StatelessWidget {
  const RuangAppBar({
    super.key,
    required this.apps,
    required this.onSelect,
    required this.onApps,
    required this.onHide,
    this.activeToken,
    this.pendingToken,
    this.onLayout,
    this.onKeyboard,
    this.nextDisplay,
    this.onSwitchDisplay,
    this.fitted = false,
    this.busy = false,
    this.onInteraction,
    this.onDock,
    this.onDrag,
    this.onDragCancel,
    this.onNewline,
    this.onSubmit,
    this.chatIdentity,
    this.dockedTop = false,
  });

  static const double height = 54;
  final List<RuangApp> apps;
  final String? activeToken, pendingToken;
  final ValueChanged<RuangApp> onSelect;
  final VoidCallback onApps, onHide;
  final VoidCallback? onLayout, onKeyboard;
  final int? nextDisplay;
  final VoidCallback? onSwitchDisplay;
  final bool fitted, busy;
  final ValueChanged<bool>? onInteraction, onDock;
  final ValueChanged<double>? onDrag;
  final VoidCallback? onDragCancel, onNewline, onSubmit;
  final Object? chatIdentity;
  final bool dockedTop;

  static final _number = RegExp(r' [0-9]+$');

  @override
  Widget build(BuildContext context) {
    final locked = busy || pendingToken != null;
    final monitor = nextDisplay;
    // Windows supplies "Chrome 1", "Chrome 2", etc. Only hide the number
    // when there is a single instance. Always select by the original token.
    final names = [for (final app in apps) app.label.replaceFirst(_number, '')];
    final seen = <String>{};
    final repeated = {
      for (final name in names)
        if (!seen.add(name)) name,
    };
    final tools = [
      if (onLayout != null)
        _button(
          Icons.fit_screen_rounded,
          dockLabel('Window size', 'Ukuran jendela'),
          locked ? null : onLayout,
          selected: fitted,
        ),
      if (onKeyboard != null)
        _button(
          Icons.keyboard_rounded,
          dockLabel('Keyboard', 'Ketik'),
          locked ? null : onKeyboard,
        ),
    ];
    return _DockSurface(
      onInteraction: onInteraction,
      child: _Plate(
        builder: (width) {
          final (lineWidth, sendWidth) = _keyWidths(width);
          final free = width -
              _toggleWidth(width) -
              (onNewline == null ? 0 : lineWidth) -
              (onSubmit == null ? 0 : sendWidth);
          final pinApps = free >= 88;
          final pinMonitor = monitor != null && free >= 160;
          final grip = onDock != null && free >= (monitor == null ? 172 : 242);
          final iconsOnly = onSubmit != null &&
              free - (pinMonitor ? 88 : 0) - (grip ? 44 : 0) < 159;
          final compact = free <
              135 +
                  44 * (1 + tools.length + (grip ? 1 : 0)) +
                  (monitor == null ? 0 : 88);
          final allApps = _button(
            Icons.apps_rounded,
            dockLabel('All apps', 'Semua aplikasi'),
            locked ? null : onApps,
          );
          final switcher = monitor == null
              ? null
              : MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: _button(
                    Icons.desktop_windows_outlined,
                    dockLabel(
                      'Switch to monitor ${monitor + 1}',
                      'Pindah ke monitor ${monitor + 1}',
                    ),
                    locked ? null : onSwitchDisplay,
                    text: 'M${monitor + 1}',
                  ),
                );
          return [
            if (grip)
              _DockGrip(
                top: dockedTop,
                onDock: locked ? null : onDock,
                onDrag: onDrag,
                onDragCancel: onDragCancel,
              ),
            if (pinApps) allApps,
            if (pinMonitor && switcher != null) switcher,
            Flexible(
              child: SingleChildScrollView(
                // Scroll to a promoted MRU, but keep the scroll position
                // when only its short-lived action token changes.
                key: ValueKey<String?>(apps.isEmpty
                    ? null
                    : apps.first.windowId ?? apps.first.token),
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!pinApps) allApps,
                    for (int i = 0; i < apps.length; i++)
                      _button(
                        Icons.web_asset_rounded,
                        '${apps[i].label} · Monitor ${apps[i].display + 1}',
                        locked ? null : () => onSelect(apps[i]),
                        app: apps[i],
                        text: repeated.contains(names[i])
                            ? apps[i].label
                            : iconsOnly
                                ? null
                                : names[i],
                        selected: apps[i].token == activeToken,
                        opening: apps[i].token == pendingToken,
                      ),
                    if (!pinMonitor && switcher != null) switcher,
                    if (compact) ...tools,
                  ],
                ),
              ),
            ),
            if (!compact) ...tools,
            ..._chatKeys(width, onNewline, onSubmit,
                identity: chatIdentity, locked: locked),
            _toggle(width, dockedTop, true, locked ? null : onHide),
          ];
        },
      ),
    );
  }

  Widget _button(
    IconData icon,
    String label,
    VoidCallback? action, {
    RuangApp? app,
    String? text,
    bool selected = false,
    bool opening = false,
  }) {
    final foreground = opening
        ? Colors.white
        : selected
            ? const Color(0xff18172e)
            : action == null
                ? Colors.white54
                : const Color(0xffe6e7f3);
    final background = opening
        ? const Color(0xff4d4a93)
        : selected
            ? const Color(0xffc6c1ff)
            : text == null && app == null
                ? Colors.transparent
                : Colors.white10;
    if (app?.minimized == true) {
      label += dockLabel(' · Minimized', ' · Diminimalkan');
    }
    final title =
        opening ? dockLabel('Opening $label', 'Membuka $label') : label;
    return Semantics(
      key: app == null ? null : ValueKey(app.token),
      label: title,
      button: true,
      liveRegion: opening,
      selected: selected,
      enabled: action != null,
      child: Tooltip(
        message: title,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            canRequestFocus: false,
            onTap: action,
            borderRadius: BorderRadius.circular(16),
            child: ExcludeSemantics(
              child: Container(
                height: 44,
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                child: Ink(
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: text == null ? 0 : 11,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (opening)
                          const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        else if (app != null)
                          ruangAppIcon(app.label, color: foreground)
                        else
                          Icon(
                            icon,
                            size: text == null ? 22 : 18,
                            color: foreground,
                          ),
                        if (app?.minimized == true)
                          Icon(Icons.minimize_rounded,
                              size: 14, color: foreground),
                        if (text != null) ...[
                          const SizedBox(width: 7),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 156),
                            child: Text(
                              text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: foreground,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockGrip extends StatefulWidget {
  const _DockGrip({
    required this.top,
    required this.onDock,
    required this.onDrag,
    required this.onDragCancel,
  });
  final bool top;
  final ValueChanged<bool>? onDock;
  final ValueChanged<double>? onDrag;
  final VoidCallback? onDragCancel;

  @override
  State<_DockGrip> createState() => _DockGripState();
}

class _DockGripState extends State<_DockGrip> {
  double _dy = 0;

  @override
  Widget build(BuildContext context) {
    final dock = widget.onDock;
    return Semantics(
      button: true,
      label: widget.top
          ? dockLabel('Move bar down', 'Pindah ke bawah')
          : dockLabel('Move bar up', 'Pindah ke atas'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: dock == null ? null : () => dock(!widget.top),
        onVerticalDragStart: (_) => _dy = 0,
        onVerticalDragUpdate: dock == null
            ? null
            : (event) {
                _dy += event.delta.dy;
                widget.onDrag?.call(event.delta.dy);
              },
        onVerticalDragCancel: widget.onDragCancel,
        onVerticalDragEnd: (_) {
          if (_dy.abs() >= 12 && dock != null) {
            dock(_dy < 0);
          } else {
            widget.onDragCancel?.call();
          }
        },
        child: const SizedBox.square(
          dimension: 44,
          child: Icon(Icons.drag_indicator_rounded, size: 21, color: _accent),
        ),
      ),
    );
  }
}

/// Keep the exact token under a finger stable through a horizontal fling.
class _DockSurface extends StatefulWidget {
  const _DockSurface({required this.child, required this.onInteraction});
  final Widget child;
  final ValueChanged<bool>? onInteraction;

  @override
  State<_DockSurface> createState() => _DockSurfaceState();
}

class _DockSurfaceState extends State<_DockSurface> {
  final _contacts = <int>{};
  bool _scrolling = false, _active = false;

  void _sync() {
    final active = _contacts.isNotEmpty || _scrolling;
    if (_active == active) return;
    _active = active;
    widget.onInteraction?.call(active);
  }

  void _release(PointerEvent event) {
    _contacts.remove(event.pointer);
    _sync();
  }

  @override
  void dispose() {
    if (_active) {
      final notify = widget.onInteraction;
      WidgetsBinding.instance.addPostFrameCallback((_) => notify?.call(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            _contacts.add(event.pointer);
            _sync();
          },
          onPointerUp: _release,
          onPointerCancel: _release,
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (event is ScrollStartNotification) _scrolling = true;
              if (event is ScrollEndNotification) _scrolling = false;
              _sync();
              return false;
            },
            child: widget.child,
          ),
        ),
      );
}
