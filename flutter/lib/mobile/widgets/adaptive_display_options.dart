import 'package:flutter/material.dart';

import 'adaptive_display.dart';
import 'ruang_display.dart';

class AdaptiveDisplayOptions extends StatefulWidget {
  final AdaptiveDisplay controller;
  final AdaptiveMonitor monitor;
  final VoidCallback close;
  final bool ios;

  const AdaptiveDisplayOptions({
    super.key,
    required this.controller,
    required this.monitor,
    required this.close,
    this.ios = false,
  });

  @override
  State<AdaptiveDisplayOptions> createState() => _AdaptiveDisplayOptionsState();
}

class _AdaptiveDisplayOptionsState extends State<AdaptiveDisplayOptions> {
  late FitMode mode = widget.controller.mode;
  late int inches = widget.controller.inches;
  late bool? portrait = widget.controller.portrait;
  late int percent = widget.controller.textPercent;

  String label(String english, String indonesian) =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'id'
          ? indonesian
          : english;

  @override
  Widget build(BuildContext context) {
    if (widget.ios) {
      return RuangDisplay(
        controller: widget.controller,
        monitor: widget.monitor,
        close: widget.close,
        label: label,
      );
    }
    final screen = widget.monitor;
    final target = screen.bestFit(widget.controller.viewport, percent);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final color = theme.colorScheme;

    Widget option(FitMode value, IconData icon, String title) {
      final active = mode == value;
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        selectedTileColor: color.primary.withAlpha(26),
        selected: active,
        leading: Icon(icon),
        title: Text(title),
        trailing: active ? const Icon(Icons.check) : null,
        onTap: () => setState(() => mode = value),
      );
    }

    Widget choice(String title, bool selected, VoidCallback select) =>
        ChoiceChip(
          label: Text(title),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => setState(select),
        );

    return SizedBox(
      width: 360,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          option(
            FitMode.off,
            Icons.desktop_windows_outlined,
            label('Standard view', 'Tampilan biasa'),
          ),
          option(
            FitMode.center,
            Icons.center_focus_strong,
            label('Ruang workspace', 'Area kerja Ruang'),
          ),
          if (screen.virtual || screen.modes.length > 1)
            option(
              FitMode.resolution,
              Icons.aspect_ratio,
              label('Adaptive resolution', 'Resolusi adaptif'),
            ),
          const SizedBox(height: 12),
          if (mode == FitMode.center) ...[
            Text(
              label(
                'Match the layout on Windows. The display resolution stays unchanged.',
                'Samakan dengan tata letak di Windows. Resolusi monitor tetap.',
              ),
              style: text.bodyMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final n in [11, 13])
                  choice('Ruang $n″', inches == n, () => inches = n),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                choice(
                  label('Auto', 'Otomatis'),
                  portrait == null,
                  () => portrait = null,
                ),
                choice('Landscape', portrait == false, () => portrait = false),
                choice('Portrait', portrait == true, () => portrait = true),
              ],
            ),
          ] else if (mode == FitMode.resolution) ...[
            Text(label('Target text size', 'Target ukuran teks'),
                style: text.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final n in [80, 100, 125])
                  choice('$n%', percent == n, () => percent = n),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              target == null
                  ? label(
                      'No compatible orientation. The resolution will stay unchanged.',
                      'Orientasi ini belum didukung. Resolusi monitor tetap.',
                    )
                  : 'Monitor ${screen.index + 1}   ·   ${screen.current.width} × ${screen.current.height}  →  ${target.width} × ${target.height}',
              style: text.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              screen.virtual
                  ? label(
                      'The virtual display follows your available space.',
                      'Resolusi layar virtual mengikuti ruang yang tersedia.',
                    )
                  : label(
                      'Changes the PC monitor to the nearest supported resolution when you resize the window.',
                      'Mengubah resolusi monitor PC ke pilihan terdekat saat ukuran jendela berubah.',
                    ),
              style: text.bodyMedium,
            ),
          ] else
            Text(
              label(
                'Use the regular RustDesk scale settings.',
                'Gunakan pengaturan skala biasa dari RustDesk.',
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: widget.close,
                child: Text(label('Cancel', 'Batal')),
              ),
              FilledButton(
                onPressed: () {
                  widget.controller.select(
                    mode,
                    screen,
                    percent: percent,
                    inches: inches,
                    portrait: portrait,
                  );
                  widget.close();
                },
                child: Text(label('Apply', 'Terapkan')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
