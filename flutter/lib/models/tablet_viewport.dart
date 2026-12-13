import 'dart:math' as math;
import 'dart:ui';

/// Maps the Windows workspace into the usable area below the safe insets.
/// The centered frames intentionally include the Windows taskbar.
class TabletViewport {
  final Size size;
  final int? inches;
  final bool? portrait;

  const TabletViewport(this.size, {this.inches, this.portrait});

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

  ({double x, double y, double scale}) transform(Size display) {
    final area = frame(display);
    final scale = math.min(size.width / area.width, size.height / area.height);
    return (
      x: size.width / 2 - area.center.dx * scale,
      y: size.height / 2 - area.center.dy * scale,
      scale: scale,
    );
  }
}
