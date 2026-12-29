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

/// A dismissed local strip may expose a PC shortcut or the desktop to
/// the second contact of a double tap. Protect only its last touch target.
/// No timer or gesture detector is added to the desktop input path.
class RuangLocalShield extends ChangeNotifier {
  Rect? _rect;
  Rect? get rect => _rect;
  Timer? _timer;

  Widget watch(BuildContext stack, Widget child) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerUp: (event) {
      if (!stack.mounted) return;
      final box = stack.findRenderObject();
      if (box is! RenderBox || !box.attached) return;
      _rect = Rect.fromCenter(
        center: box.globalToLocal(event.position), width: 48, height: 48,
      );
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 315), () {
        _rect = null;
        notifyListeners();
      });
      notifyListeners();
    },
    child: child,
  );

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

enum RuangAction {
  keyboard,
  monitors,
  apps,
  backToInput,
  copyToPad,
  drafts,
  paste,
  capture,
  cropOnPad,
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
  down('↓', 'VK_DOWN'),
  backTab('Shift Tab', 'VK_TAB', shift: true),
  selectAll('Ctrl A', 'VK_A', ctrl: true);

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
    this.canCropOnPad = false,
    this.protectSnip,
    this.canTransfer = false,
    this.canPaste = false,
    this.canCopyToPad = false,
    this.collapsed = false,
    this.onCollapse,
    this.canReturn = false,
    this.pair = false,
    this.onActivity,
    this.quickTools = false,
    this.bottomReserve = 0,
  });
  final ValueChanged<RuangAction> onAction;
  final Widget Function(Widget button)? protectSnip;
  final ValueChanged<RuangChord> onChord;
  final List<RuangChord> favorites;
  final String position;
  final bool? automatic;
  final ValueChanged<String>? onPosition;
  final VoidCallback? onActivity;
  final bool quickTools, canCopyToPad, collapsed;
  final ValueChanged<bool>? onCollapse;
  final double bottomReserve;
  final bool canType,
      keyboard,
      hasApps,
      multiple,
      canCapture,
      canCropOnPad,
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
      _minimized = false,
      _pinned = false,
      _dim = false,
      _left = false;
  double _y = .66;
  double? _dragX;
  void _collapse(bool value) {
    setState(() => _minimized = value);
    widget.onCollapse?.call(value);
  }
  // A tap also cancels the competing pan recognizer. Only an actual
  // completed drag should persist a changed rail position.
  void _cancelSnap() {
    if (_dragX != null) setState(() => _dragX = null);
    _later();
  }

  void _snap() {
    setState(() => _dragX = null);
    widget.onPosition?.call(
      '${_left ? 'L' : 'R'},${_y.toStringAsFixed(4)}',
    );
    _later();
  }
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _minimized = widget.collapsed;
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

  // Hiding the keyboard or closing More can move the PC shot button.
  // Keep the second tap at its old coordinates off the remote desktop.
  Widget _snipButton(Widget button) =>
      widget.canCapture ? widget.protectSnip?.call(button) ?? button : button;

  void _choose(RuangAction action) {
    widget.onActivity?.call();
    if (!_pinned || action != RuangAction.keyboard) _close();
    widget.onAction(action);
  }

  void _shortcut(RuangChord key) {
    if (!widget.canType) return;
    widget.onActivity?.call();
    if (_open) _close();
    widget.onChord(key);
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

  Widget _quickTools(BuildContext context, BoxConstraints c, int columns) {
    final l = dockLabel;
    const cell = 55.0, size = 44.0;
    final dense = c.maxHeight < 146;
    final gap = dense ? 1.0 : 3.0, pad = dense ? 3.0 : 4.0;
    final width = cell * columns + gap * (columns - 1);
    final crossDevice = widget.canPaste || widget.canCopyToPad;
    final rows = ((crossDevice ? 11 : 9) / columns).ceil();
    final slots = 1 + rows * columns - (crossDevice ? 11 : 9);
    final gripWidth = slots * cell + (slots - 1) * gap;
    final height = size * rows + gap * (rows - 1) + 2 * pad;
    final travel = c.maxHeight - height;

    Widget button(
      String label,
      String tooltip,
      VoidCallback? action, {
      IconData? icon,
      bool tinted = false,
    }) {
      final color = action == null ? Colors.white30 : Colors.white;
      final radius = BorderRadius.circular(11);
      return Tooltip(
        message: tooltip,
        child: Ink(
          width: cell,
          height: size,
          decoration: BoxDecoration(
            color: tinted ? const Color(0xff343743) : Colors.transparent,
            borderRadius: radius,
          ),
          child: InkWell(
            onTap: action,
            canRequestFocus: false,
            borderRadius: radius,
            highlightColor: _violet.withAlpha(65),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) Icon(icon, size: 19, color: color),
                if (label.isNotEmpty)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: icon == null ? 15 : 10,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    // Only this handle can move the panel. An imprecise tap on a key must
    // never move either the panel or the remote cursor.
    final grip = Semantics(
      label: l('Collapse shortcuts', 'Ciutkan pintasan'),
      hint: l('Drag to move', 'Seret untuk memindahkan'),
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          widget.onActivity?.call();
          _collapse(true);
          _later();
        },
        onPanStart: (_) => widget.onActivity?.call(),
        onPanUpdate: (d) {
          final box = context.findRenderObject();
          if (box is! RenderBox) return;
          final p = box.globalToLocal(d.globalPosition);
          setState(() {
            _left = p.dx < c.maxWidth / 2;
            _dragX = (p.dx - pad - gripWidth / 2)
                .clamp(0.0, c.maxWidth - width - 2 * pad).toDouble();
            if (travel > 0) {
              _y = ((p.dy - pad - size / 2) / travel).clamp(0.0, 1.0).toDouble();
            }
          });
        },
        onPanEnd: (_) => _snap(),
        onPanCancel: _cancelSnap,
        child: SizedBox(
          width: gripWidth,
          height: size,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.drag_handle_rounded, size: 20, color: _violet),
              Icon(
                _left ? Icons.chevron_left : Icons.chevron_right,
                size: 16,
                color: Colors.white54,
              ),
            ],
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned(
          top: _y * travel,
          left: _dragX?.clamp(0.0, c.maxWidth - width - 2 * pad).toDouble() ??
              (_left ? 0 : c.maxWidth - width - 2 * pad),
          width: width + 2 * pad,
          child: TextFieldTapRegion(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              child: _panel(
                Padding(
                  padding: EdgeInsets.all(pad),
                  child: Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      grip,
                      button('Esc', 'Esc', () => _shortcut(RuangChord.esc)),
                      button('Tab', 'Tab', () => _shortcut(RuangChord.tab)),
                      button(
                        crossDevice ? l('Copy PC', 'Salin PC') : 'Copy',
                        l('Copy on PC (Ctrl+C)', 'Salin di PC (Ctrl+C)'),
                        () => _shortcut(RuangChord.copy),
                        icon: Icons.content_copy_rounded,
                        tinted: true,
                      ),
                      button(
                        l('Paste PC', 'Tempel PC'),
                        l('Paste on PC (Ctrl+V)', 'Tempel di PC (Ctrl+V)'),
                        () => _shortcut(RuangChord.paste),
                        icon: Icons.content_paste_rounded,
                        tinted: true,
                      ),
                      button(
                        'Undo',
                        'Undo (Ctrl+Z)',
                        () => _shortcut(RuangChord.undo),
                        icon: Icons.undo_rounded,
                      ),
                      _snipButton(button(
                        l('Screenshot PC', 'Screenshot PC'),
                        l('Screenshot PC (PrtSc)', 'Screenshot PC (PrtSc)'),
                        widget.canCapture
                            ? () => _choose(RuangAction.capture)
                            : null,
                        icon: Icons.photo_camera_outlined,
                      )),
                      button(
                        '',
                        widget.keyboard
                            ? l('Hide keyboard', 'Tutup keyboard')
                            : l('Show keyboard', 'Buka keyboard'),
                        () => _choose(RuangAction.keyboard),
                        icon: widget.keyboard
                            ? Icons.keyboard_hide_outlined
                            : Icons.keyboard_outlined,
                      ),
                      if (crossDevice) ...[
                        button(
                          l('To iPad', 'Ke iPad'),
                          l('Copy selection to iPad', 'Salin pilihan ke iPad'),
                          widget.canCopyToPad
                              ? () => _choose(RuangAction.copyToPad)
                              : null,
                          icon: Icons.file_download_outlined,
                          tinted: true,
                        ),
                        button(
                          l('From iPad', 'Dari iPad'),
                          l('Paste from iPad', 'Tempel dari iPad'),
                          widget.canPaste
                              ? () => _choose(RuangAction.paste)
                              : null,
                          icon: Icons.file_upload_outlined,
                          tinted: true,
                        ),
                      ],
                      button(
                        '',
                        l('More tools', 'Alat lainnya'),
                        () {
                          widget.onActivity?.call();
                          setState(() {
                            _menu = _open = true;
                            _dim = false;
                          });
                        },
                        icon: Icons.more_horiz_rounded,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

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
                if (widget.quickTools && widget.canType)
                  Wrap(
                    alignment: WrapAlignment.spaceEvenly,
                    children: [
                      for (final chord in const [
                        RuangChord.backTab,
                        RuangChord.newline,
                        RuangChord.selectAll,
                      ])
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: _violet,
                            minimumSize: const Size(44, 44),
                          ),
                          onPressed: () => _shortcut(chord),
                          child: Text(chord.title),
                        ),
                    ],
                  ),
                if (widget.canCopyToPad)
                  row(
                    Icons.file_download_outlined,
                    l('Copy selection to iPad', 'Salin pilihan ke iPad'),
                    RuangAction.copyToPad,
                  ),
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
                _snipButton(row(
                  Icons.photo_camera_outlined,
                  l('Screenshot PC (PrtSc)', 'Screenshot PC (PrtSc)'),
                  RuangAction.capture,
                  enabled: widget.canCapture,
                )),
                if (widget.canCropOnPad)
                  row(
                    Icons.crop_rounded,
                    l('Crop on iPad', 'Potong di iPad'),
                    RuangAction.cropOnPad,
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
      minimum: EdgeInsets.fromLTRB(5, 5, 5, math.max(5.0, widget.bottomReserve)),
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 54 || c.maxHeight < 44)
            return const SizedBox.shrink();
          final count = widget.canPaste || widget.canCopyToPad ? 11 : 9;
          final maxRows = c.maxHeight >= 140 && c.maxHeight < 146
              ? 3
              : ((c.maxHeight - 5) / 47).floor();
          final columns = maxRows > 0 ? (count / maxRows).ceil() : count;
          final quick = widget.quickTools && widget.canType &&
              columns <= 4 && c.maxWidth >= columns * 58 + 5;
          if (quick && !_open && !_minimized) {
            return _quickTools(context, c, columns);
          }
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
                left: _dragX?.clamp(0.0, c.maxWidth - 44).toDouble() ??
                    (_left ? 0 : c.maxWidth - 44),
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
                              onTap: quick && _minimized && !_open
                                  ? () {
                                      widget.onActivity?.call();
                                      _collapse(false);
                                    }
                                  : _toggle,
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
                                  _dragX = (p.dx - 22)
                                      .clamp(0.0, c.maxWidth - 44).toDouble();
                                  _y = ((p.dy - anchor) / travel)
                                      .clamp(0.0, 1.0)
                                      .toDouble();
                                });
                              },
                              onPanEnd: (_) => _snap(),
                              onPanCancel: _cancelSnap,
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
