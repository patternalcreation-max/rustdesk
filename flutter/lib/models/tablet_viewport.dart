import 'dart:math' as math;
import 'dart:ui';

/// A session-local bookmark. Coordinates are relative to this monitor, even
/// when its origin is negative or the iPad rotates between visits.
typedef RuangView = ({Offset center, double zoom});

class RuangCanvas {
  const RuangCanvas(this.area, this.image,
      {this.fullscreen = false, this.windowScale = 0, this.zoomCeiling = 3.0});

  final Size area, image;
  final bool fullscreen;
  // A fitted app can exceed the user's manual zoom ceiling.
  final double windowScale, zoomCeiling;
  bool get valid =>
      area.isFinite && !area.isEmpty && image.isFinite && !image.isEmpty;
  double get fit =>
      math.min(area.width / image.width, area.height / image.height);
  double get fill =>
      math.max(area.width / image.width, area.height / image.height);
  double get minimum => fullscreen ? fill : fit;
  double boundScale(double value) =>
      value.clamp(minimum, math.max(windowScale, math.max(zoomCeiling, fill))).toDouble();

  /// One image pixel covers [pixels] physical iPad pixels. When the fit
  /// bounds would change that ratio, don't offer an inaccurate preset.
  RuangView? pixelView(Offset center, double density, double pixels) {
    if (!valid || !center.isFinite || !density.isFinite || density <= 0 ||
        !pixels.isFinite || pixels <= 0) return null;
    final scale = pixels / density;
    if (!scale.isFinite || scale != boundScale(scale)) return null;
    return (center: center, zoom: scale / fit);
  }

  Offset settle(double scale, Offset offset) {
    double axis(double gap, double position) =>
        gap >= 0 ? gap / 2 : position.clamp(gap, 0.0).toDouble();
    return Offset(
      axis(area.width - image.width * scale, offset.dx),
      axis(area.height - image.height * scale, offset.dy),
    );
  }

  RuangView save(double scale, Offset offset) {
    final point = (area.center(Offset.zero) - offset) / scale;
    return (
      center: Offset(point.dx / image.width, point.dy / image.height),
      zoom: scale / fit,
    );
  }

  ({Offset offset, double scale}) restore(RuangView view,
      {bool wholeDesktop = false}) {
    final scale = wholeDesktop ? fit : boundScale(view.zoom * fit);
    final point =
        Offset(view.center.dx * image.width, view.center.dy * image.height);
    final offset = area.center(Offset.zero) - point * scale;
    return (scale: scale, offset: settle(scale, offset));
  }
}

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
