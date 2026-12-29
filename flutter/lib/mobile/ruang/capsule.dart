import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/ruang_app_icon.dart';
import '../widgets/ruang_app_bar.dart' show RuangHoldToSend;
import '../widgets/ruang_dock.dart' show dockLabel;
import '../widgets/ruang_edge.dart' show RuangAction, RuangChord;
import '../widgets/ruang_navigation.dart' show RuangApp;
import 'surface.dart';

typedef RuangCaret = void Function(
    RuangChord direction, bool word, bool select);

Widget _button(String tip, IconData icon, VoidCallback? pressed,
        {Key? key, Color? color, VoidCallback? hold}) =>
    Tooltip(
        message: tip,
        child: InkWell(
            key: key,
            customBorder: const CircleBorder(),
            overlayColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed)) {
                return const Color(0x5521c7b4);
              }
              if (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused)) {
                return const Color(0x2421c7b4);
              }
              return Colors.transparent;
            }),
            splashFactory: NoSplash.splashFactory,
            onTap: pressed,
            onLongPress: hold,
            child: SizedBox.square(
                dimension: 44,
                child:
                    Icon(icon, color: pressed == null ? Colors.grey : color))));

class RuangLivingCapsule extends StatefulWidget {
  const RuangLivingCapsule(
      {super.key,
      required this.apps,
      required this.active,
      required this.keyboard,
      required this.onPick,
      required this.onAction,
      required this.onChord,
      required this.onCompose,
      required this.onControls,
      required this.onCaret,
      required this.onDock,
      required this.onTop,
      this.onInteraction,
      this.onSubmit,
      this.chatIdentity,
      this.onNewline,
      this.onPin,
      this.onCopy,
      this.onSnip,
      this.idle,
      this.style = 'auto',
      this.haptics = true,
      this.canType = true,
      this.canPaste = true,
      this.canApps = true,
      this.onRefresh,
      this.showKeys = true,
      this.favorites = const []});
  final List<RuangApp> apps;
  final String? active;
  final Object? chatIdentity;
  final bool keyboard, onTop, haptics, canType, canPaste, canApps, showKeys;
  final List<RuangChord> favorites;
  final ValueChanged<RuangApp> onPick;
  final ValueChanged<RuangApp>? onPin;
  final ValueChanged<RuangAction> onAction;
  final ValueChanged<RuangChord> onChord;
  final VoidCallback onCompose, onControls;
  final VoidCallback? onCopy, onSnip, onRefresh, onSubmit, onNewline;
  final RuangCaret onCaret;
  final ValueChanged<bool> onDock;
  final ValueChanged<bool>? onInteraction;
  final Duration? idle;
  final String style;

  @override
  State<RuangLivingCapsule> createState() => _LivingState();
}

class _LivingState extends State<RuangLivingCapsule> {
  final surface = RuangSurfaceController();
  final fingers = <int>{};
  void _arm() =>
      surface.show(widget.keyboard ? SurfaceMode.typing : SurfaceMode.active,
          idle: fingers.isEmpty ? widget.idle : null);
  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(RuangLivingCapsule old) {
    super.didUpdateWidget(old);
    if (old.keyboard != widget.keyboard ||
        old.idle != widget.idle ||
        old.active != widget.active) _arm();
  }

  @override
  void dispose() {
    surface.dispose();
    super.dispose();
  }

  void _end(PointerEvent e) {
    fingers.remove(e.pointer);
    if (fingers.isEmpty) {
      widget.onInteraction?.call(false);
      if (surface.mode != SurfaceMode.reading) _arm();
    }
  }

  void _wake() {
    if (widget.haptics) unawaited(HapticFeedback.selectionClick());
    _arm();
    widget.onRefresh?.call();
  }

  void _cycle(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 130 || widget.apps.isEmpty) return;
    final i = widget.apps.indexWhere((a) => a.token == widget.active);
    widget.onPick(widget.apps[(i + (v < 0 ? 1 : -1)) % widget.apps.length]);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final l = dockLabel;
    final current = w.apps.where((a) => a.token == w.active).firstOrNull;
    final seal = _button(l('Session controls', 'Kontrol sesi'),
        Icons.shield_outlined, w.onControls,
        key: const Key('ruang-live'), color: const Color(0xffce8523));
    final keys = [
      if (!w.keyboard)
        InkWell(
            onTap: w.canType ? () => w.onChord(RuangChord.esc) : null,
            child: const SizedBox.square(
                dimension: 44, child: Center(child: Text('Esc')))),
      _button(l('Undo', 'Urungkan'), Icons.undo_rounded,
          w.canType ? () => w.onChord(RuangChord.undo) : null),
      _button(l('Copy on PC', 'Salin di PC'), Icons.copy_rounded,
          w.canType ? () => w.onChord(RuangChord.copy) : null,
          hold: w.onCopy),
      _button(l('Paste on PC', 'Tempel di PC'), Icons.content_paste_rounded,
          w.canType ? () => w.onChord(RuangChord.paste) : null,
          hold: w.canPaste ? () => w.onAction(RuangAction.paste) : null),
    ];
    Widget tile(RuangApp app) {
      final selected = app.token == w.active;
      return Semantics(
          selected: selected,
          button: true,
          child: Tooltip(
              message: app.label,
              child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => w.onPick(app),
                   onLongPress: w.onPin == null ? null : () => w.onPin!(app),
                  child: Ink(
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          color: selected ? const Color(0x3912bc92) : null),
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        ruangAppIcon(app.label),
                        if (selected) ...[
                          const SizedBox(width: 7),
                          ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 104),
                              child: Text(app.label,
                                  maxLines: 1, overflow: TextOverflow.ellipsis))
                        ],
                      ])))));
    }

    return TextFieldTapRegion(
        child: ListenableBuilder(
            listenable: surface,
            builder: (context, _) {
              final reading = surface.mode == SurfaceMode.reading;
              final body = reading
                  ? GestureDetector(
                      key: const Key('ruang-pill'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _wake,
                      onHorizontalDragEnd: _cycle,
                      child: SizedBox(
                          height: 44,
                          width: 156,
                          child: Center(
                              child: RuangGlass(
                                  style: w.style,
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 13, vertical: 6),
                                      child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.shield_outlined,
                                                size: 15,
                                                color: Color(0xffce8523)),
                                            const SizedBox(width: 7),
                                            Flexible(
                                                child: Text(
                                                    current?.label ?? 'Ruang',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis)),
                                            const SizedBox(width: 7),
                                            const Icon(Icons.more_horiz,
                                                size: 16)
                                          ]))))))
                  : RuangGlass(
                      style: w.style,
                      opacity: .80,
                      blur: 10,
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 4),
                          child: LayoutBuilder(builder: (context, box) {
                            final tiny = box.maxWidth < 485;
                            final items = <Widget>[
                              if (w.canApps)
                                _button(
                                    l('Windows', 'Jendela'),
                                    Icons.grid_view_rounded,
                                    () => w.onAction(RuangAction.apps)),
                              seal,
                              if (!tiny && !w.keyboard)
                                for (final app in w.apps.take(4)) tile(app),
                              if (w.keyboard)
                                RuangTypingAccessoryBar(
                                    onCaret: w.onCaret, onChord: w.onChord),
                              if (!tiny && w.showKeys) ...keys,
                              _button(
                                  l('Compose', 'Tulis'),
                                  Icons.edit_note_rounded,
                                  w.canType ? w.onCompose : null,
                                  key: const Key('ruang-compose')),
                              if (w.onSnip != null)
                                _button(l('Snip', 'Cuplik'),
                                    Icons.content_cut_rounded, w.onSnip),
                              if (w.onCopy != null)
                                _button(l('Copy to iPad', 'Salin ke iPad'),
                                    Icons.tablet_mac_rounded, w.onCopy),
                              _button(
                                  l('Keyboard', 'Keyboard'),
                                  w.keyboard
                                      ? Icons.keyboard_hide_rounded
                                      : Icons.keyboard_rounded,
                                  w.canType
                                      ? () => w.onAction(RuangAction.keyboard)
                                      : null),
                              if (w.onNewline != null)
                                _button(
                                    'Shift ↵',
                                    Icons.subdirectory_arrow_left_rounded,
                                    w.onNewline),
                              if (w.onSubmit != null)
                                RuangHoldToSend(
                                    key: ValueKey(w.chatIdentity),
                                    width: 108,
                                    submit: w.onSubmit),
                              if (tiny && w.showKeys) ...keys,
                              if (w.keyboard)
                                for (final k
                                    in w.favorites.where((e) => !const {
                                          RuangChord.esc,
                                          RuangChord.tab,
                                          RuangChord.undo,
                                          RuangChord.copy,
                                          RuangChord.paste
                                        }.contains(e)))
                                  InkWell(
                                      onTap: () => w.onChord(k),
                                      child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Text(k.title))),
                            ];
                            return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                      child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: items))),
                                  _button(l('More', 'Lainnya'),
                                      Icons.more_horiz_rounded, w.onControls,
                                      hold: () =>
                                          surface.show(SurfaceMode.reading))
                                ]);
                          })));
              return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    fingers.add(event.pointer);
                    w.onInteraction?.call(true);
                    if (!reading) _arm();
                  },
                  onPointerCancel: _end,
                  onPointerUp: _end,
                  child: GestureDetector(
                      onVerticalDragEnd: w.keyboard
                          ? null
                          : (d) {
                              final speed = d.primaryVelocity ?? 0;
                              if (speed.abs() < 120) return;
                              if ((speed < 0) == w.onTop) {
                                surface.show(SurfaceMode.reading);
                              } else {
                                w.onDock(speed < 0);
                              }
                            },
                      child: body));
            }));
  }
}

class RuangTypingAccessoryBar extends StatefulWidget {
  const RuangTypingAccessoryBar(
      {super.key, required this.onCaret, required this.onChord});
  final RuangCaret onCaret;
  final ValueChanged<RuangChord> onChord;
  @override
  State<RuangTypingAccessoryBar> createState() => _AccessoryState();
}

class _AccessoryState extends State<RuangTypingAccessoryBar> {
  final pointers = <int>{};
  Offset offset = Offset.zero;
  Duration? last;
  void end(PointerEvent e) {
    pointers.remove(e.pointer);
    offset = Offset.zero;
    last = null;
  }

  void move(PointerMoveEvent e) {
    if (pointers.isEmpty || pointers.first != e.pointer) return;
    offset += e.delta;
    final elapsed = last == null ? 0 : (e.timeStamp - last!).inMicroseconds;
    last = e.timeStamp;
    final horizontal = offset.dx.abs() >= offset.dy.abs();
    final delta = horizontal ? offset.dx : offset.dy;
    if (delta.abs() < 11) return;
    final word =
        horizontal && elapsed > 0 && e.delta.dx.abs() * 1000000 / elapsed > 620;
    final key = horizontal
        ? (delta < 0 ? RuangChord.left : RuangChord.right)
        : (delta < 0 ? RuangChord.up : RuangChord.down);
    widget.onCaret(key, word, pointers.length > 1);
    offset = Offset.zero;
  }

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (final k in [RuangChord.esc, RuangChord.tab])
          InkWell(
              onTap: () => widget.onChord(k),
              child: SizedBox(
                  width: 44, height: 44, child: Center(child: Text(k.title)))),
        Semantics(
            label: dockLabel('Move caret', 'Geser kursor teks'),
            child: GestureDetector(
                onPanStart: (_) {},
                onPanUpdate: (_) {},
                child: Listener(
                    onPointerDown: (e) => pointers.add(e.pointer),
                    onPointerMove: move,
                    onPointerUp: end,
                    onPointerCancel: end,
                    child: Container(
                        height: 40,
                        width: 104,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: const Color(0x2388aaa8)),
                        child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.arrow_left_rounded),
                              Flexible(child: FittedBox(child: Text('• • •'))),
                              Icon(Icons.arrow_right_rounded),
                            ]))))),
      ]);
}
