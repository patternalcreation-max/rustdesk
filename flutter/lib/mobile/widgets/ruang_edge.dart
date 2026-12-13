import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'ruang_dock.dart' show dockLabel;

/// Restore hardware focus only after ExcludeFocus has re-enabled its subtree.
/// A second overlay may have opened while waiting for the next frame.
class RuangInputGate extends StatefulWidget {
  const RuangInputGate({
    super.key,
    required this.blocked,
    required this.onResume,
    required this.child,
  });
  final bool blocked;
  final VoidCallback onResume;
  final Widget child;

  @override
  State<RuangInputGate> createState() => _RuangInputGateState();
}

class _RuangInputGateState extends State<RuangInputGate> {
  @override
  void didUpdateWidget(RuangInputGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blocked && !widget.blocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.blocked) widget.onResume();
      });
    }
  }

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: widget.blocked,
    child: IgnorePointer(ignoring: widget.blocked, child: widget.child),
  );
}

enum RuangAction {
  keyboard,
  monitors,
  apps,
  backToInput,
  drafts,
  paste,
  capture,
  drop,
  layout,
  controls,
  disconnect,
  settings,
}

enum RuangChord {
  esc('Esc', 'VK_ESCAPE'),
  tab('Tab', 'VK_TAB'),
  newline('Shift ↵', 'VK_RETURN', shift: true),
  paste('Ctrl V', 'VK_V', ctrl: true),
  undo('Ctrl Z', 'VK_Z', ctrl: true),
  switchApp('Alt Tab', 'VK_TAB', alt: true),
  save('Ctrl S', 'VK_S', ctrl: true),
  palette('Ctrl Shift P', 'VK_P', ctrl: true, shift: true),
  file('Ctrl P', 'VK_P', ctrl: true),
  find('Ctrl F', 'VK_F', ctrl: true),
  copy('Ctrl C', 'VK_C', ctrl: true),
  redo('Ctrl Y', 'VK_Y', ctrl: true),
  left('←', 'VK_LEFT'),
  right('→', 'VK_RIGHT'),
  up('↑', 'VK_UP'),
  down('↓', 'VK_DOWN');

  const RuangChord(
    this.title,
    this.key, {
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
  });
  final String title, key;
  final bool ctrl, shift, alt;
  static List<RuangChord> parse(String stored) {
    final entries = stored.split(',').toSet();
    final result = [
      for (final name in entries)
        for (final item in values)
          if (item.name == name) item,
    ];
    return result.isEmpty ? values.take(6).toList() : result.take(6).toList();
  }
}

const _violet = Color(0xffc7c4ff),
    _surface = Color(0xf5191c26),
    _line = Color(0xff414657);

class RuangEdge extends StatefulWidget {
  const RuangEdge({
    super.key,
    required this.onAction,
    required this.onChord,
    required this.canType,
    required this.keyboard,
    required this.favorites,
    this.automatic,
    this.position = '',
    this.onPosition,
    this.hasApps = false,
    this.multiple = false,
    this.canCapture = false,
    this.canTransfer = false,
    this.canPaste = false,
    this.canReturn = false,
    this.pair = false,
    this.onActivity,
  });
  final ValueChanged<RuangAction> onAction;
  final ValueChanged<RuangChord> onChord;
  final List<RuangChord> favorites;
  final String position;
  final bool? automatic;
  final ValueChanged<String>? onPosition;
  final VoidCallback? onActivity;
  final bool canType,
      keyboard,
      hasApps,
      multiple,
      canCapture,
      canTransfer,
      canPaste,
      canReturn,
      pair;
  @override
  State<RuangEdge> createState() => _RuangEdgeState();
}

class _RuangEdgeState extends State<RuangEdge> {
  bool _open = false,
      _menu = false,
      _pinned = false,
      _dim = false,
      _left = false;
  double _y = .66;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    final parts = widget.position.split(',');
    _left = parts.first == 'L';
    if (parts.length == 2) {
      final n = double.tryParse(parts.last);
      if (n != null && n.isFinite) _y = n.clamp(0.0, 1.0).toDouble();
    }
    _later();
  }

  void _later() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted && !_open) setState(() => _dim = true);
    });
  }

  void _close() {
    setState(() {
      _menu = false;
      _open = false;
      _dim = false;
    });
    _later();
  }

  void _toggle() {
    widget.onActivity?.call();
    if (_open) {
      _close();
      return;
    }
    setState(() {
      _open = true;
      _dim = false;
    });
  }

  void _choose(RuangAction action) {
    widget.onActivity?.call();
    if (!_pinned || action != RuangAction.keyboard) _close();
    widget.onAction(action);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _icon(
    IconData icon,
    String label,
    VoidCallback? fn, {
    bool active = false,
  }) => IconButton(
    tooltip: label,
    onPressed: fn,
    visualDensity: VisualDensity.standard,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    iconSize: 21,
    color: active ? _violet : Colors.white,
    disabledColor: Colors.white30,
    icon: Icon(icon),
  );

  Widget _panel(Widget child) => Material(
    elevation: 9,
    color: _surface,
    shadowColor: Colors.black54,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(21),
      side: const BorderSide(color: _line, width: .7),
    ),
    child: child,
  );

  Widget _bar(double available) {
    final l = dockLabel;
    final controls = <Widget>[
      _icon(
        Icons.monitor_outlined,
        l('Monitors', 'Monitor'),
        () => _choose(RuangAction.monitors),
      ),
      if (widget.hasApps)
        _icon(
          Icons.grid_view_rounded,
          l('Windows', 'Jendela'),
          () => _choose(RuangAction.apps),
        ),
      if (widget.canReturn)
        _icon(
          Icons.keyboard_return_rounded,
          l('Return to input', 'Kembali ke input'),
          () => _choose(RuangAction.backToInput),
        ),
      for (final key in widget.favorites)
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white30,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: !widget.canType
              ? null
              : () {
                  widget.onActivity?.call();
                  widget.onChord(key);
                  if (!_pinned) _close();
                },
          child: Text(key.title),
        ),
    ];
    return _panel(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: false,
              child: Row(mainAxisSize: MainAxisSize.min, children: controls),
            ),
          ),
          _icon(
            _pinned ? Icons.push_pin : Icons.push_pin_outlined,
            l('Pin shortcuts', 'Sematkan pintasan'),
            () => setState(() => _pinned = !_pinned),
            active: _pinned,
          ),
          _icon(
            Icons.more_horiz_rounded,
            l('More tools', 'Alat lainnya'),
            () => setState(() => _menu = true),
            active: true,
          ),
        ],
      ),
    );
  }

  Widget _actions(double available, double height) {
    final l = dockLabel;
    Widget row(
      IconData icon,
      String label,
      RuangAction action, {
      bool enabled = true,
    }) {
      return TextButton.icon(
        style: TextButton.styleFrom(
          alignment: Alignment.centerLeft,
          minimumSize: const Size(double.infinity, 46),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          foregroundColor: action == RuangAction.disconnect
              ? const Color(0xffffa59f)
              : Colors.white,
          disabledForegroundColor: Colors.white38,
        ),
        onPressed: enabled ? () => _choose(action) : null,
        icon: Icon(icon, size: 19),
        label: Text(label),
      );
    }

    return _panel(
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: height,
          maxWidth: math.min(available, 306.0),
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _icon(
                      Icons.chevron_left_rounded,
                      l('Shortcuts', 'Pintasan'),
                      () => setState(() => _menu = false),
                    ),
                    const Expanded(
                      child: Text(
                        'Ruang',
                        style: TextStyle(
                          color: _violet,
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    _icon(Icons.close, l('Close', 'Tutup'), _close),
                  ],
                ),
                if (widget.canType)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 9),
                    child: Text(
                      widget.automatic == null
                          ? l(
                              'Manual keyboard · Connect to Ruang 77+ on the PC for automatic opening.',
                              'Keyboard manual · Gunakan Ruang 77+ di PC agar terbuka otomatis.',
                            )
                          : widget.automatic!
                          ? l(
                              'Automatic keyboard on supported fields',
                              'Keyboard otomatis di kolom yang didukung',
                            )
                          : l('Manual keyboard', 'Keyboard manual'),
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xffc4c7d6),
                        height: 1.35,
                      ),
                    ),
                  ),
                const Divider(height: 10, color: _line),
                row(
                  Icons.edit_note_rounded,
                  l('Prompt drafts', 'Draf prompt'),
                  RuangAction.drafts,
                  enabled: widget.canType,
                ),
                row(
                  Icons.content_paste_rounded,
                  l('Paste from iPad', 'Tempel dari iPad'),
                  RuangAction.paste,
                  enabled: widget.canPaste,
                ),
                row(
                  Icons.crop_rounded,
                  l('Capture area', 'Potong layar'),
                  RuangAction.capture,
                  enabled: widget.canCapture,
                ),
                row(
                  Icons.ios_share,
                  l('Send file', 'Kirim berkas'),
                  RuangAction.drop,
                  enabled: widget.canTransfer,
                ),
                if (widget.pair)
                  row(
                    Icons.vertical_split_outlined,
                    l('Arrange windows', 'Atur jendela'),
                    RuangAction.layout,
                  ),
                const Divider(color: _line, height: 12),
                row(
                  Icons.tune_rounded,
                  l('Shortcuts & gestures', 'Pintasan & gestur'),
                  RuangAction.settings,
                ),
                row(
                  Icons.space_dashboard_outlined,
                  l('Full toolbar', 'Toolbar lengkap'),
                  RuangAction.controls,
                ),
                row(
                  Icons.logout_rounded,
                  l('Disconnect', 'Akhiri sesi'),
                  RuangAction.disconnect,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = dockLabel;
    return SafeArea(
      minimum: const EdgeInsets.all(5),
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 54 || c.maxHeight < 44)
            return const SizedBox.shrink();
          final direct = widget.canType && c.maxHeight >= 92;
          final height = direct ? 89.0 : 44.0;
          final travel = math.max(c.maxHeight - height, 1.0);
          final space = math.max(0.0, c.maxWidth - 54);
          final y = _y * travel;
          final anchor = direct ? 67.0 : 22.0;
          final keyboard = widget.keyboard;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (_open && space >= 132)
                Positioned(
                  left: _left ? 52 : null,
                  right: _left ? null : 52,
                  top: _menu
                      ? 0
                      : math.max(
                          0.0,
                          math.min(c.maxHeight - 48, y + anchor - 24),
                        ),
                  bottom: _menu ? 0 : null,
                  child: Align(
                    alignment: Alignment(_left ? -1 : 1, _y * 2 - 1),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: space),
                      child: _menu ? _actions(space, c.maxHeight) : _bar(space),
                    ),
                  ),
                ),
              Positioned(
                top: y,
                left: _left ? 0 : null,
                right: _left ? null : 0,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: _dim && !_open && !keyboard ? .58 : 1,
                  child: SizedBox(
                    width: 44,
                    height: height,
                    child: _panel(
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (direct) ...[
                            SizedBox.square(
                              dimension: 44,
                              child: _icon(
                                keyboard
                                    ? Icons.keyboard_hide_outlined
                                    : Icons.keyboard_outlined,
                                keyboard
                                    ? l('Hide keyboard', 'Tutup keyboard')
                                    : l('Show keyboard', 'Buka keyboard'),
                                () => _choose(RuangAction.keyboard),
                                active: keyboard,
                              ),
                            ),
                            const Divider(
                              height: 1,
                              thickness: 1,
                              indent: 9,
                              endIndent: 9,
                              color: _line,
                            ),
                          ],
                          Semantics(
                            button: true,
                            label: _open
                                ? l('Hide shortcuts', 'Tutup pintasan')
                                : l('Show shortcuts', 'Buka pintasan'),
                            hint: l('Drag to move', 'Seret untuk memindahkan'),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _toggle,
                              onLongPress: widget.canType
                                  ? () => _choose(RuangAction.keyboard)
                                  : null,
                              onPanStart: (_) {
                                widget.onActivity?.call();
                                _timer?.cancel();
                                setState(() => _dim = false);
                              },
                              onPanUpdate: (d) {
                                final box = context.findRenderObject();
                                if (box is! RenderBox) return;
                                final p = box.globalToLocal(d.globalPosition);
                                setState(() {
                                  _left = p.dx < c.maxWidth / 2;
                                  _y = ((p.dy - anchor) / travel)
                                      .clamp(0.0, 1.0)
                                      .toDouble();
                                });
                              },
                              onPanEnd: (_) {
                                widget.onPosition?.call(
                                  '${_left ? 'L' : 'R'},${_y.toStringAsFixed(4)}',
                                );
                                _later();
                              },
                              onPanCancel: _later,
                              child: SizedBox.square(
                                dimension: 44,
                                child: Center(
                                  child: Icon(
                                    _open
                                        ? Icons.close_rounded
                                        : _left
                                        ? Icons.chevron_right
                                        : Icons.chevron_left,
                                    color: _open ? _violet : Colors.white,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
