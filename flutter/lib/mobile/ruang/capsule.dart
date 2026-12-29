import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/ruang_app_icon.dart';
import '../widgets/ruang_app_bar.dart' show RuangHoldToSend;
import '../widgets/ruang_dock.dart' show dockLabel;
import '../widgets/ruang_edge.dart' show RuangAction, RuangChord;
import '../widgets/ruang_navigation.dart' show RuangApp;
import '../widgets/ruang_quick_apps.dart' show RuangAppSlot;
import 'hold_menu.dart';
import 'performance.dart';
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
      this.onUnpinSlot,
      this.onCopy,
      this.onSnip,
      this.idle,
      this.style = 'auto',
      this.slots,
      this.pendingToken,
      this.glassQuality = RuangGlassQuality.full,
      this.holdEntries,
      this.onHoldAction,
      this.haptics = true,
      this.canType = true,
      this.canPaste = true,
      this.canApps = true,
      this.onRefresh,
      this.showKeys = true,
      this.favorites = const []});
  final List<RuangApp> apps;
  final List<RuangAppSlot>? slots;
  final String? active;
  final String? pendingToken;
  final Object? chatIdentity;
  final bool keyboard, onTop, haptics, canType, canPaste, canApps, showKeys;
  final List<RuangChord> favorites;
  final ValueChanged<RuangApp> onPick;
  final ValueChanged<RuangApp>? onPin;
  final ValueChanged<int>? onUnpinSlot;
  final ValueChanged<RuangAction> onAction;
  final ValueChanged<RuangChord> onChord;
  final VoidCallback onCompose, onControls;
  final VoidCallback? onCopy, onSnip, onRefresh, onSubmit, onNewline;
  final RuangCaret onCaret;
  final ValueChanged<bool> onDock;
  final ValueChanged<bool>? onInteraction;
  final Duration? idle;
  final String style;
  final RuangGlassQuality glassQuality;
  final List<RuangHoldMenuEntry>? holdEntries;
  final ValueChanged<RuangHoldMenuEntry>? onHoldAction;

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
    if (i < 0) return;
    widget.onPick(widget.apps[(i + (v < 0 ? 1 : -1)) % widget.apps.length]);
  }

  void _dispatchHold(RuangHoldMenuEntry entry) {
    final w = widget;
    if (w.onHoldAction != null) {
      w.onHoldAction!(entry);
      return;
    }
    switch (entry.id) {
      case 'copy-pc':
        if (w.canType) w.onChord(RuangChord.copy);
      case 'compose':
        if (w.canType) w.onCompose();
      case kRuangScreenshotPcActionId:
      case 'snip':
        w.onSnip?.call();
      case 'copy-pad':
        w.onCopy?.call();
      case 'paste-pc':
        if (w.canType) w.onChord(RuangChord.paste);
      case 'more':
        w.onControls();
      default:
        w.onAction(entry.action);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final l = dockLabel;
    final current = w.apps.where((a) => a.token == w.active).firstOrNull;
    final seal = _button(l('Session controls', 'Kontrol sesi'),
        Icons.shield_outlined, w.onControls,
        key: const Key('ruang-live'), color: const Color(0xffce8523));
    final slots = w.slots ??
        [
          for (var i = 0; i < 4; i++)
            RuangAppSlot(index: i, app: i < w.apps.length ? w.apps[i] : null)
        ];
    final holdEntries = w.holdEntries ??
        <RuangHoldMenuEntry>[
          RuangHoldMenuEntry(
              id: 'copy-pc',
              label: l('Copy PC', 'Salin PC'),
              icon: Icons.copy_rounded,
              action: RuangAction.copyToPad,
              enabled: w.canType),
          RuangHoldMenuEntry(
              id: 'paste-pc',
              label: l('Paste PC', 'Tempel PC'),
              icon: Icons.content_paste_rounded,
              action: RuangAction.paste,
              enabled: w.canType && w.canPaste),
          RuangHoldMenuEntry(
              id: 'keyboard',
              label: l('Keyboard', 'Keyboard'),
              icon: Icons.keyboard_rounded,
              action: RuangAction.keyboard,
              enabled: w.canType),
          RuangHoldMenuEntry(
              id: 'apps',
              label: l('Apps', 'Aplikasi'),
              icon: Icons.grid_view_rounded,
              action: RuangAction.apps,
              enabled: w.canApps),
          RuangHoldMenuEntry(
              id: 'compose',
              label: l('Compose', 'Tulis'),
              icon: Icons.edit_note_rounded,
              action: RuangAction.backToInput,
              enabled: w.canType),
          if (w.onSnip != null)
            RuangHoldMenuEntry(
                id: kRuangScreenshotPcActionId,
                label: l('Screenshot PC', 'Screenshot PC'),
                icon: Icons.content_cut_rounded,
                action: RuangAction.capture),
          if (w.onCopy != null)
            RuangHoldMenuEntry(
                id: 'copy-pad',
                label: l('Copy to iPad', 'Salin ke iPad'),
                icon: Icons.tablet_mac_rounded,
                action: RuangAction.copyToPad),
          RuangHoldMenuEntry(
              id: 'more',
              label: l('More', 'Lainnya'),
              icon: Icons.more_horiz_rounded,
              action: RuangAction.controls),
        ];
    final keys = <Widget>[
      if (!w.keyboard)
        InkWell(
            onTap: w.canType ? () => w.onChord(RuangChord.esc) : null,
            child: const SizedBox.square(
                dimension: 44, child: Center(child: Text('Esc')))),
      _button(l('Undo', 'Urungkan'), Icons.undo_rounded,
          w.canType ? () => w.onChord(RuangChord.undo) : null),
    ];
    final favorites = <Widget>[
      if (w.keyboard)
        for (final k in w.favorites.where((e) => !const {
              RuangChord.esc,
              RuangChord.tab,
              RuangChord.undo,
              RuangChord.copy,
              RuangChord.paste
            }.contains(e)))
          InkWell(
              onTap: () => w.onChord(k),
              child: Padding(
                  padding: const EdgeInsets.all(12), child: Text(k.title))),
    ];

    Widget tile(RuangApp app) {
      final selected = app.token == w.active;
      final pending = app.token == w.pendingToken;
      return Semantics(
          label: pending ? '${app.label}, opening' : app.label,
          liveRegion: pending,
          selected: selected,
          button: true,
          child: Tooltip(
              message: app.label,
              child: InkWell(
                  key: ValueKey('ruang-app-${app.token}'),
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => w.onPick(app),
                  onLongPress: w.onPin == null ? null : () => w.onPin!(app),
                  child: Ink(
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          color: selected ? const Color(0x3912bc92) : null),
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: Stack(alignment: Alignment.center, children: [
                        ruangAppIcon(app.label),
                        if (pending)
                          Positioned.fill(
                              child: Align(
                                  alignment: Alignment.centerRight,
                                  child: SizedBox.square(
                                      key: ValueKey(
                                          'ruang-pending-${app.token}'),
                                      dimension: 18,
                                      child: const CircularProgressIndicator(
                                          value: .72, strokeWidth: 2))))
                      ])))));
    }

    Widget slotTile(RuangAppSlot slot) {
      final app = slot.app;
      if (app == null) {
        return SizedBox(
            key: ValueKey('ruang-slot-${slot.index}'),
            width: 52,
            height: 44,
            child: Semantics(
                button: slot.isPlaceholder && w.onUnpinSlot != null,
                enabled: slot.isPlaceholder && w.onUnpinSlot != null,
                label: slot.isPlaceholder
                    ? (w.onUnpinSlot == null
                        ? 'Pinned app ${slot.index + 1} unavailable'
                        : 'Pinned app ${slot.index + 1} unavailable. Hold to remove')
                    : 'Empty app slot ${slot.index + 1}',
                child: InkWell(
                    onLongPress: slot.isPlaceholder && w.onUnpinSlot != null
                        ? () => w.onUnpinSlot!(slot.index)
                        : null,
                    child: const Icon(Icons.desktop_windows_outlined,
                        color: Colors.grey))));
      }
      return SizedBox(
          key: ValueKey('ruang-slot-${slot.index}'),
          width: 52,
          child: tile(app));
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
                                  quality: w.glassQuality,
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
                      quality: w.glassQuality,
                      opacity: .80,
                      blur: 10,
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 4),
                          child: LayoutBuilder(builder: (context, box) {
                            final accessory = RuangTypingAccessoryBar(
                                onCaret: w.onCaret, onChord: w.onChord);
                            final background = RuangHoldMenu(
                                entries: holdEntries,
                                onSelect: _dispatchHold,
                                onDismiss: () {},
                                child: const SizedBox.expand());
                            final center = w.keyboard
                                ? accessory
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                        for (final slot in slots.take(4))
                                          slotTile(slot),
                                      ]);
                            final core =
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              if (w.showKeys) ...keys,
                              _button(
                                  l('Compose', 'Tulis'),
                                  Icons.edit_note_rounded,
                                  w.canType ? w.onCompose : null,
                                  key: const Key('ruang-compose')),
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
                              _button(
                                  l('Keyboard', 'Keyboard'),
                                  w.keyboard
                                      ? Icons.keyboard_hide_rounded
                                      : Icons.keyboard_rounded,
                                  w.canType
                                      ? () => w.onAction(RuangAction.keyboard)
                                      : null),
                              _button(l('More', 'Lainnya'),
                                  Icons.more_horiz_rounded, w.onControls,
                                  hold: () =>
                                      surface.show(SurfaceMode.reading)),
                              ...favorites,
                            ]);
                            final row = SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minWidth: box.maxWidth.isFinite
                                          ? box.maxWidth
                                          : 0,
                                    ),
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (w.canApps)
                                            _button(
                                                l('Windows', 'Jendela'),
                                                Icons.grid_view_rounded,
                                                () => w.onAction(
                                                    RuangAction.apps)),
                                          seal,
                                          center,
                                          const SizedBox(width: 28),
                                          KeyedSubtree(
                                              key: const Key(
                                                  'ruang-capsule-empty'),
                                              child: SizedBox(
                                                  width: 48,
                                                  height: 52,
                                                  child: background)),
                                          const SizedBox(width: 28),
                                          core,
                                        ])));
                            return row;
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
