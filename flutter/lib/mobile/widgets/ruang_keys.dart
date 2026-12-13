import 'package:flutter/material.dart';

enum RuangKey {
  palette('VK_P', 'Ctrl+Shift+P', Icons.terminal, ctrl: true, shift: true),
  quickOpen('VK_P', 'Ctrl+P', Icons.folder_open, ctrl: true),
  save('VK_S', 'Ctrl+S', Icons.save_outlined, ctrl: true),
  find('VK_F', 'Ctrl+F', Icons.search, ctrl: true),
  undo('VK_Z', 'Ctrl+Z', Icons.undo, ctrl: true),
  redo('VK_Y', 'Ctrl+Y', Icons.redo, ctrl: true),
  switchWindow('VK_TAB', 'Alt+Tab', Icons.flip_to_front, alt: true),
  escape('VK_ESCAPE', 'Esc', Icons.close);

  const RuangKey(this.name, this.label, this.icon,
      {this.ctrl = false, this.shift = false, this.alt = false});

  final String name;
  final String label;
  final IconData icon;
  final bool ctrl;
  final bool shift;
  final bool alt;
}

class RuangKeys extends StatelessWidget {
  const RuangKeys({super.key, required this.canSend, required this.onKey});

  final bool Function() canSend;
  final ValueChanged<RuangKey> onKey;

  @override
  Widget build(BuildContext context) {
    if (!canSend()) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: SizedBox(
        height: 48,
        child: Center(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                for (final key in RuangKey.values)
                  TextButton.icon(
                    icon: Icon(key.icon, size: 18),
                    label: Text(key.label, maxLines: 1),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: () {
                      // A permission change can arrive between build and tap.
                      if (canSend()) onKey(key);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
