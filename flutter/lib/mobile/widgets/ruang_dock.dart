import 'package:flutter/material.dart';

import 'ruang_keys.dart';

const _ink = Color(0xff14171f);
const _plate = Color(0xff242933);
const _faint = Color(0xffc3c8d7);
const _lavender = Color(0xffc3beff);
const _line = Color(0xff353a46);

String dockLabel(String en, String id) =>
    WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'id'
    ? id
    : en;

/// The coding shortcuts replace the primary actions, keeping the viewport
/// stable. Only the middle strip scrolls in a narrow iPad window.
class RuangDock extends StatelessWidget {
  const RuangDock({
    super.key,
    required this.host,
    required this.touch,
    required this.coding,
    required this.canSend,
    required this.onKey,
    required this.onCoding,
    required this.onClose,
    required this.onChat,
    required this.onMore,
    this.onDisplay,
    this.onFit,
    this.onKeyboard,
    this.onPointer,
    this.onMobileActions,
    this.onHide,
  });

  final String host;
  final bool touch, coding;
  final bool Function() canSend;
  final ValueChanged<RuangKey> onKey;
  final VoidCallback onCoding, onClose, onChat, onMore;
  final VoidCallback? onDisplay,
      onFit,
      onKeyboard,
      onPointer,
      onMobileActions,
      onHide;

  @override
  Widget build(BuildContext context) {
    final codeAvailable = canSend();
    final showKeys = coding && codeAvailable;
    return Material(
      color: _ink,
      child: SafeArea(
        top: false,
        child: Container(
          height: 58,
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: _line)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final wide =
                  bounds.maxWidth >= 740 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 17;
              final hostVisible = !showKeys && bounds.maxWidth >= 940;
              final main = [
                if (onFit != null)
                  _Action(
                    Icons.view_quilt_outlined,
                    'Ruang',
                    onFit,
                    text: wide,
                    prominent: true,
                  ),
                if (onPointer != null)
                  _Action(
                    touch ? Icons.touch_app_outlined : Icons.mouse_outlined,
                    touch ? dockLabel('Touch', 'Sentuh') : 'Mouse',
                    onPointer,
                    text: wide,
                  ),
                if (onMobileActions != null)
                  _Action(
                    Icons.build_outlined,
                    dockLabel('Tools', 'Alat'),
                    onMobileActions,
                  ),
                if (onKeyboard != null)
                  _Action(
                    Icons.keyboard_outlined,
                    dockLabel('Keyboard', 'Ketik'),
                    onKeyboard,
                    text: wide,
                  ),
                if (codeAvailable)
                  _Action(
                    Icons.code_rounded,
                    dockLabel('Code', 'Kode'),
                    onCoding,
                    text: wide,
                  ),
                if (onDisplay != null || codeAvailable || onKeyboard != null)
                  const _Divider(),
                if (onDisplay != null)
                  _Action(
                    Icons.tune_rounded,
                    dockLabel('Display', 'Tampilan'),
                    onDisplay,
                  ),
                _Action(Icons.chat_bubble_outline_rounded, 'Chat', onChat),
                _Action(
                  Icons.more_horiz_rounded,
                  dockLabel('More', 'Lainnya'),
                  onMore,
                ),
              ];
              return Row(
                children: [
                  if (showKeys)
                    _Action(
                      Icons.chevron_left_rounded,
                      dockLabel('Back', 'Kembali'),
                      onCoding,
                      prominent: true,
                    )
                  else ...[
                    _Action(
                      Icons.logout_rounded,
                      dockLabel('Disconnect', 'Putuskan'),
                      onClose,
                      color: const Color(0xffffa6ac),
                    ),
                    if (hostVisible)
                      SizedBox(
                        width: 150,
                        child: Row(
                          children: [
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.desktop_windows_outlined,
                              size: 18,
                              color: _faint,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                host.isEmpty ? 'Ruang' : host,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  const _Divider(),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        key: ValueKey(showKeys),
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: showKeys
                              ? [
                                  for (final key in RuangKey.values)
                                    _Command(key, () {
                                      // Input permission can change after the frame.
                                      if (canSend()) onKey(key);
                                    }),
                                ]
                              : main,
                        ),
                      ),
                    ),
                  ),
                  const _Divider(),
                  _Action(
                    Icons.keyboard_arrow_down_rounded,
                    dockLabel('Hide controls', 'Sembunyikan kontrol'),
                    onHide,
                    prominent: true,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 21,
    color: _line,
    margin: const EdgeInsets.symmetric(horizontal: 6),
  );
}

class _Action extends StatelessWidget {
  const _Action(
    this.icon,
    this.label,
    this.action, {
    this.text = false,
    this.prominent = false,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? action;
  final bool text, prominent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final foreground = color ?? (prominent ? _lavender : _faint);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        button: true,
        enabled: action != null,
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(14),
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minWidth: 44),
              height: 44,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: text ? 12 : 0),
              decoration: BoxDecoration(
                color: prominent ? const Color(0xff312e54) : null,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 22,
                    color: action == null ? Colors.white38 : foreground,
                  ),
                  if (text) ...[
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Command extends StatelessWidget {
  const _Command(this.command, this.onTap);
  final RuangKey command;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = switch (command) {
      RuangKey.palette => dockLabel('Command', 'Perintah'),
      RuangKey.quickOpen => dockLabel('Open', 'Buka'),
      RuangKey.save => dockLabel('Save', 'Simpan'),
      RuangKey.find => dockLabel('Find', 'Cari'),
      RuangKey.undo => dockLabel('Undo', 'Urung'),
      RuangKey.redo => dockLabel('Redo', 'Ulang'),
      RuangKey.switchWindow => dockLabel('Switch', 'Pindah'),
      RuangKey.escape => 'Esc',
    };
    final compact = MediaQuery.textScalerOf(context).scale(14) > 16;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: _plate,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 46,
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(command.icon, color: _lavender, size: 19),
                const SizedBox(width: 8),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!compact && command != RuangKey.escape)
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.2,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      command.label,
                      style: TextStyle(
                        fontSize: compact || command == RuangKey.escape
                            ? 14
                            : 12,
                        height: 1.2,
                        color: _faint,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
