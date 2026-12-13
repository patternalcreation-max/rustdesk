import 'dart:ui' show ClipOp;

import 'package:flutter/material.dart';

import '../../models/tablet_viewport.dart';
import 'adaptive_display.dart';

class RuangDisplay extends StatefulWidget {
  const RuangDisplay({
    super.key,
    required this.controller,
    required this.monitor,
    required this.close,
    required this.label,
  });

  final AdaptiveDisplay controller;
  final AdaptiveMonitor monitor;
  final VoidCallback close;
  final String Function(String, String) label;

  @override
  State<RuangDisplay> createState() => _RuangDisplayState();
}

class _RuangDisplayState extends State<RuangDisplay> {
  late FitMode mode = widget.controller.mode;
  late int inches = widget.controller.inches;
  late bool? portrait = widget.controller.portrait;
  late int percent = widget.controller.textPercent;

  void apply() {
    widget.controller.select(
      mode,
      widget.monitor,
      inches: inches,
      portrait: portrait,
      percent: percent,
    );
    widget.close();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    final monitor = widget.monitor;
    final adaptive = mode == FitMode.resolution;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final buttonText = theme.textTheme.labelLarge;
    final surface = dark ? const Color(0xff14171f) : Colors.white;
    final group = dark ? const Color(0xff212631) : const Color(0xfff4f5fa);
    final ink = dark ? Colors.white : const Color(0xff191c29);
    final secondary = dark ? const Color(0xffb5bbcc) : const Color(0xff555d70);
    const primary = Color(0xff635beb);
    final accent = dark ? const Color(0xffa9a5ff) : const Color(0xff5146ce);
    final caption = TextStyle(fontSize: 14, height: 1.35, color: secondary);
    final scale = MediaQuery.of(context).textScaler.scale(14) / 14;

    Widget option(FitMode value, IconData icon, String text) {
      final selected = mode == value;
      final color = selected ? accent : ink;
      return Semantics(
        selected: selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        child: Material(
          borderRadius: BorderRadius.circular(12),
          color: selected ? accent.withAlpha(26) : Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => mode = value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: selected ? accent : secondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                          fontSize: 16,
                          color: color,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_rounded, color: accent, size: 22),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget segments<T>(
        String title, Map<T, String> choices, T value, ValueChanged<T> change) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: caption.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Material(
              color: group,
              borderRadius: BorderRadius.circular(13),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: LayoutBuilder(builder: (_, constraints) {
                  final stacked =
                      constraints.maxWidth < choices.length * 82 * scale;
                  Widget item(T key) {
                    final selected = key == value;
                    return Semantics(
                      selected: selected,
                      inMutuallyExclusiveGroup: true,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: selected ? surface : null,
                          foregroundColor: selected ? accent : ink,
                          minimumSize: const Size(44, 44),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          textStyle: buttonText?.copyWith(
                              fontSize: 14,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500),
                        ),
                        onPressed: () => setState(() => change(key)),
                        child: Text(choices[key]!, textAlign: TextAlign.center),
                      ),
                    );
                  }

                  return stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [for (final key in choices.keys) item(key)])
                      : Row(children: [
                          for (final key in choices.keys)
                            Expanded(child: item(key))
                        ]);
                }),
              ),
            ),
          ],
        ),
      );
    }

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        option(FitMode.off, Icons.desktop_windows_outlined,
            label('Standard view', 'Tampilan biasa')),
        option(FitMode.center, Icons.center_focus_strong,
            label('Ruang workspace', 'Area kerja Ruang')),
        if (monitor.virtual || monitor.modes.length > 1)
          option(FitMode.resolution, Icons.aspect_ratio_rounded,
              label('Adaptive resolution', 'Resolusi adaptif')),
        if (mode == FitMode.center) ...[
          segments('iPad Pro', const {11: '11″', 13: '13″'}, inches,
              (n) => inches = n),
          segments<bool?>(
              label('Orientation', 'Orientasi'),
              {
                null: label('Auto', 'Otomatis'),
                false: label('Landscape', 'Mendatar'),
                true: label('Portrait', 'Tegak'),
              },
              portrait,
              (p) => portrait = p),
        ] else if (adaptive)
          segments(
              label('Target text size', 'Target ukuran teks'),
              const {80: '80%', 100: '100%', 125: '125%'},
              percent,
              (n) => percent = n),
      ],
    );

    return SizedBox(
      width: 680,
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (_, constraints) {
          // The session updates its viewport during layout on window resize.
          final viewport = widget.controller.viewport;
          final target = adaptive ? monitor.bestFit(viewport, percent) : null;
          final source = target ?? monitor.current;
          final size = Size(source.width.toDouble(), source.height.toDouble());
          final frame = TabletViewport(
            viewport,
            inches: mode == FitMode.center ? inches : null,
            portrait: portrait,
          ).frame(size);

          final help = switch (mode) {
            FitMode.off => label('Use the current RustDesk scaling settings.',
                'Mengikuti pengaturan skala RustDesk saat ini.'),
            FitMode.center => label(
                'Match the Ruang layout on Windows. The monitor resolution stays the same.',
                'Samakan tata letak Ruang di Windows. Resolusi monitor tetap.'),
            FitMode.resolution when target == null => label(
                'This orientation is unavailable. The resolution stays the same.',
                'Orientasi ini belum didukung. Resolusi monitor tetap.'),
            FitMode.resolution when monitor.virtual => label(
                'The virtual display follows the available space.',
                'Resolusi layar virtual mengikuti ruang yang tersedia.'),
            FitMode.resolution => label(
                'Resizing this window switches the PC monitor to the nearest supported resolution.',
                'Saat ukuran jendela berubah, monitor PC beralih ke resolusi terdekat yang didukung.'),
          };
          final title = mode == FitMode.center
              ? label('Workspace', 'Area kerja')
              : label('Target resolution', 'Target resolusi');

          final wide = constraints.maxWidth >= 600 * scale;
          final compact = constraints.maxWidth < 440 * scale;
          final preview = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  'Monitor ${monitor.index + 1}  ·  ${monitor.current.width} × ${monitor.current.height}',
                  textAlign: TextAlign.center,
                  style: caption),
              const SizedBox(height: 14),
              SizedBox(
                height: wide ? 158 : 100,
                width: double.infinity,
                child: CustomPaint(painter: _MonitorPreview(size, frame, dark)),
              ),
              const SizedBox(height: 14),
              if (mode == FitMode.center || target != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                      '$title  ·  ${frame.width.round()} × ${frame.height.round()}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 8),
              Text(help, textAlign: TextAlign.center, style: caption),
            ],
          );
          final cancel = TextButton(
            onPressed: widget.close,
            style: TextButton.styleFrom(
              foregroundColor: accent,
              textStyle: buttonText?.copyWith(fontSize: 16),
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text(label('Cancel', 'Batal')),
          );
          final submit = FilledButton(
            onPressed: apply,
            style: FilledButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              textStyle: buttonText?.copyWith(
                  fontSize: 16, fontWeight: FontWeight.w600),
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(label('Apply', 'Terapkan')),
          );
          final heading = Semantics(
            header: true,
            child: Text(
                compact ? 'Ruang' : label('Ruang display', 'Tampilan Ruang'),
                style: TextStyle(
                    color: ink,
                    fontSize: 18,
                    letterSpacing: -.3,
                    fontWeight: FontWeight.w700)),
          );
          final header = Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 16, 12),
            child: Row(
              children: [
                Expanded(
                    child:
                        Align(alignment: Alignment.centerLeft, child: cancel)),
                if (constraints.maxWidth > 334 * scale) heading,
                Expanded(
                    child:
                        Align(alignment: Alignment.centerRight, child: submit)),
              ],
            ),
          );
          final body = Padding(
            padding: EdgeInsets.all(wide ? 24 : 16),
            child: wide
                ? Row(
                    children: [
                      Expanded(child: preview),
                      const SizedBox(width: 26),
                      Expanded(child: controls),
                    ],
                  )
                : Column(children: [
                    preview,
                    const SizedBox(height: 16),
                    controls,
                  ]),
          );
          if (constraints.maxHeight < 180 * scale) {
            return SingleChildScrollView(
                child: Column(children: [header, body]));
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              header,
              Divider(height: 1, color: ink.withAlpha(24)),
              Flexible(child: SingleChildScrollView(child: body)),
            ],
          );
        }),
      ),
    );
  }
}

class _MonitorPreview extends CustomPainter {
  const _MonitorPreview(this.source, this.frame, this.dark);

  final Size source;
  final Rect frame;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, source, size).destination,
      Offset.zero & size,
    );
    final scale = bounds.width / source.width;
    final area = Rect.fromLTWH(
      bounds.left + frame.left * scale,
      bounds.top + frame.top * scale,
      frame.width * scale,
      frame.height * scale,
    );
    final paint = Paint();
    final screen = RRect.fromRectAndRadius(bounds, const Radius.circular(8));
    canvas.drawRRect(screen, paint..color = const Color(0xff242b40));
    canvas.save();
    canvas.clipRRect(screen);

    // A tiny editor gives the highlighted viewport a fixed point of reference.
    canvas.translate(bounds.left, bounds.top);
    canvas.scale(bounds.width / 240, bounds.height / 135);
    void bar(double x, double y, double w, double h, int color) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), const Radius.circular(1.5)),
          paint..color = Color(color));
    }

    const muted = 0xff59627d;
    const mint = 0xff57d5b1;
    const violet = 0xffa9a5ff;
    bar(0, 0, 240, 14, 0xff343d57);
    bar(10, 6, 34, 3, muted);
    bar(52, 4, 42, 10, 0xff242b40);
    bar(60, 7, 17, 3, violet);
    bar(0, 14, 53, 114, 0xff1b2235);
    for (var i = 0; i < 7; i++) {
      bar(10, 24.0 + 10 * i, 5, 4, i == 1 ? mint : muted);
      bar(20, 24.0 + 10 * i, const [20.0, 26.0, 14.0][i % 3], 4, muted);
    }
    for (var row = 0; row < 9; row++) {
      final y = 24.0 + row * 10;
      final x = 77.0 + const [0, 8, 16, 8, 0, 0, 8, 8, 0][row];
      bar(62, y, 5, 4, muted);
      if (row == 4 || row == 8) {
        bar(x, y, 6, 4, violet);
      } else {
        bar(x, y, 20, 4, row.isEven ? violet : 0xff79b6ff);
        bar(x + 25, y, 31, 4, 0xffd9dff4);
        bar(x + 61, y, row % 3 * 10 + 12.0, 4, row.isEven ? mint : muted);
      }
    }
    bar(0, 124, 240, 11, 0xff171c2f);
    for (var i = 0; i < 5; i++) {
      bar(96.0 + i * 10, 127, 5, 5, i == 1 ? violet : muted);
    }
    canvas.restore();

    final selection = RRect.fromRectAndRadius(area, const Radius.circular(7));
    canvas.save();
    canvas.clipRRect(screen);
    canvas.clipRect(area, clipOp: ClipOp.difference);
    canvas.drawRect(bounds, paint..color = const Color(0xb3090c14));
    canvas.restore();
    canvas.drawRRect(
        selection,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = dark ? const Color(mint) : const Color(0xff188b77));
  }

  @override
  bool shouldRepaint(_MonitorPreview old) =>
      old.source != source || old.frame != frame || old.dark != dark;
}
