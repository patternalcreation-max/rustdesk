import 'dart:math' as math;
import 'dart:ui';

/// Maps the Windows workspace into the usable area below the safe insets.
/// The centered frames intentionally include the Windows taskbar.
class TabletViewport {
  final Size size;
  final int? inches;
  final bool? portrait;
  final bool fullscreen;

  const TabletViewport(
    this.size, {
    this.inches,
    this.portrait,
    this.fullscreen = false,
  });

  Rect frame(Size display) {
    if (inches == null) return Offset.zero & display;
    final panel =
        inches == 11 ? const Size(2420, 1668) : const Size(2752, 2064);
    final target =
        (portrait ?? size.height > size.width) ? panel.flipped : panel;
    final factor = math.min(
      display.width / target.width,
      display.height / target.height,
    );
    final width = (target.width * factor).roundToDouble();
    final height = (target.height * factor).roundToDouble();
    return Rect.fromLTWH(
      ((display.width - width) / 2).floorToDouble(),
      ((display.height - height) / 2).floorToDouble(),
      width,
      height,
    );
  }

  ({double x, double y, double scale, bool anchored}) transform(Size display) {
    final area = frame(display);
    final fit = math.min(size.width / area.width, size.height / area.height);
    // Preserve the complete workspace whenever possible. A shorter or wider
    // window may need a little more zoom to remove the monitor's letterbox.
    final scale = fullscreen
        ? math.max(
            fit,
            math.max(size.width / display.width, size.height / display.height),
          )
        : fit;
    return (
      x: _offset(size.width, area.center.dx, scale, display.width),
      y: _offset(size.height, area.center.dy, scale, display.height),
      scale: scale,
      // Keep a matching Ruang workspace still. A cropped workspace needs
      // cursor panning so the far edge and taskbar remain reachable.
      anchored: inches != null &&
          area.width * scale <= size.width + 1 &&
          area.height * scale <= size.height + 1,
    );
  }

  double _offset(double extent, double center, double scale, double display) {
    final offset = extent / 2 - center * scale;
    if (!fullscreen) return offset;
    // Windows rounds its centered frame to whole pixels, sometimes leaving
    // half a pixel on the uncovered side of an odd-sized monitor.
    return offset
        .clamp(math.min(0.0, extent - display * scale), 0.0)
        .toDouble();
  }
}
