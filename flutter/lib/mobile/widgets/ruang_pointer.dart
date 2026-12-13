import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ruang_dock.dart' show dockLabel;

class RuangPanel extends StatelessWidget {
  const RuangPanel({super.key, required this.child, required this.onCancel});
  final Widget child;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: FocusScope(
        onKeyEvent: (_, event) {
          if (event.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          if (event is KeyDownEvent) onCancel();
          return KeyEventResult.handled;
        },
        // Autofocus inside a new scope so the remote canvas cannot keep it.
        child: Focus(autofocus: true, skipTraversal: true, child: child),
      ),
    ),
  );
}

class RuangPointer extends StatelessWidget {
  const RuangPointer({
    super.key,
    required this.touch,
    required this.onTouch,
    required this.glide,
    required this.onGlide,
    required this.virtualMouse,
    required this.onVirtualMouse,
    required this.joystick,
    required this.onJoystick,
    required this.relative,
    required this.onRelative,
    required this.scale,
    required this.onScale,
    required this.close,
  });

  final bool touch, virtualMouse, joystick, relative;
  final bool? glide;
  final double scale;
  final ValueChanged<bool> onTouch, onGlide, onRelative;
  final ValueChanged<double> onScale;
  final VoidCallback onVirtualMouse, onJoystick, close;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xff191c29);
    final muted = dark ? const Color(0xffb6bed0) : const Color(0xff525b71);
    final accent = dark ? const Color(0xffb6b1ff) : const Color(0xff5146ce);
    final surface = dark ? const Color(0xff212631) : const Color(0xfff4f5fa);
    final accentFill = dark ? const Color(0xff38335e) : const Color(0xffe7e5ff);
    final radius = BorderRadius.circular(14);

    Widget mode(bool selectedTouch, String label, IconData icon) {
      final active = selectedTouch == touch;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: Material(
            color: active ? accentFill : Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              onTap: () {
                if (!active) onTouch(selectedTouch);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 4,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 21, color: active ? accent : muted),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: active ? accent : muted,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget toggle(
      String title,
      bool value,
      ValueChanged<bool> onChanged, {
      String? detail,
    }) => MergeSemantics(
      child: InkWell(
        borderRadius: radius,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    if (detail != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          detail,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              CupertinoSwitch(
                value: value,
                activeColor: const Color(0xff635beb),
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );

    final gestures = [
      (dockLabel('Tap', 'Ketuk'), dockLabel('Left click', 'Klik kiri')),
      (
        glide != null
            ? dockLabel('Two-finger tap', 'Ketuk dua jari')
            : dockLabel('Hold', 'Tekan lama'),
        dockLabel('Right click', 'Klik kanan'),
      ),
      (
        touch
            ? dockLabel('Swipe', 'Geser')
            : dockLabel('Double tap and move', 'Ketuk dua kali lalu geser'),
        dockLabel('Drag', 'Seret'),
      ),
      (
        glide != null
            ? dockLabel('Two fingers sideways', 'Dua jari ke samping')
            : dockLabel('Two fingers', 'Dua jari'),
        dockLabel('Pan view', 'Geser layar'),
      ),
      (
        glide != null
            ? dockLabel('Two fingers up or down', 'Dua jari naik turun')
            : dockLabel('Three fingers up or down', 'Tiga jari naik atau turun'),
        dockLabel('Scroll', 'Gulir'),
      ),
      (dockLabel('Pinch', 'Cubit'), 'Zoom'),
    ];
    return Container(
      width: 480,
      decoration: BoxDecoration(
        color: dark ? const Color(0xff14171f) : Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Material(
        color: Colors.transparent,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      dockLabel('Pointer & gestures', 'Kursor & gestur'),
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: dockLabel('Done', 'Selesai'),
                    onPressed: close,
                    icon: Icon(Icons.close_rounded, color: muted),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    mode(false, 'Mouse', Icons.mouse_outlined),
                    mode(
                      true,
                      dockLabel('Touch', 'Sentuh'),
                      Icons.touch_app_outlined,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!touch && glide != null)
                toggle(
                  'Glide',
                  glide!,
                  onGlide,
                  detail: dockLabel(
                    'Flick to coast. Touch again to stop.',
                    'Geser cepat lalu lepas. Sentuh lagi untuk berhenti.',
                  ),
                ),
              toggle(
                dockLabel('Virtual mouse', 'Mouse virtual'),
                virtualMouse,
                (_) => onVirtualMouse(),
                detail: dockLabel(
                  'Hides with the toolbar.',
                  'Ikut tersembunyi saat bar ditutup.',
                ),
              ),
              if (virtualMouse && touch) ...[
                Text(
                  dockLabel('Mouse size', 'Ukuran mouse'),
                  style: TextStyle(color: ink),
                ),
                Slider(
                  value: scale.clamp(0.8, 1.8).toDouble(),
                  min: .8,
                  max: 1.8,
                  divisions: 10,
                  label: '${(scale * 100).round()}%',
                  activeColor: accent,
                  onChanged: onScale,
                ),
              ],
              if (virtualMouse && !touch) ...[
                toggle(
                  dockLabel('Virtual joystick', 'Joystick virtual'),
                  joystick,
                  (_) => onJoystick(),
                ),
                if (joystick)
                  toggle(
                    dockLabel('Relative mouse mode', 'Mode mouse relatif'),
                    relative,
                    onRelative,
                  ),
              ],
              const SizedBox(height: 8),
              Material(
                color: surface,
                borderRadius: radius,
                child: Theme(
                  data: Theme.of(
                    context,
                  ).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    title: Text(
                      dockLabel('Gesture guide', 'Panduan gestur'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    iconColor: accent,
                    collapsedIconColor: muted,
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    children: [
                      for (final (gesture, action) in gestures)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  gesture,
                                  style: TextStyle(color: muted, fontSize: 14),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  action,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
