import 'dart:math' as math;
import 'dart:ui';

/// RustDesk reports Windows origins and extents in the same physical pixels.
/// Apply exactly one scale to the entire desktop, never one per card.
class RuangDisplayMap {
  RuangDisplayMap(this.screens, Size area)
      : bounds = screens.values.reduce((a, b) => a.expandToInclude(b)) {
    scale = math.min(area.width / bounds.width, area.height / bounds.height);
    origin = area.center(Offset.zero) - bounds.center * scale;
  }

  final Map<int, Rect> screens;
  final Rect bounds;
  late final double scale;
  late final Offset origin;

  Rect card(int index) {
    final r = screens[index]!;
    return (origin + r.topLeft * scale) & (r.size * scale);
  }

  int? mapPoint(Offset point) {
    for (final index in screens.keys) {
      if (card(index).contains(point)) return index;
    }
    return null;
  }

  static int? neighbor(Map<int, Rect> screens, int current, bool left) {
    final source = screens[current];
    if (source == null) return null;
    int? best;
    var distance = double.infinity;
    for (final item in screens.entries) {
      final r = item.value;
      if (r.top >= source.bottom || r.bottom <= source.top) continue;
      final gap = left ? source.left - r.right : r.left - source.right;
      if (gap >= 0 && gap < distance) {
        best = item.key;
        distance = gap;
      }
    }
    return best;
  }
}

class RuangMotion {
  RuangMotion({
    required this.pinch,
    required this.scale,
    required this.offset,
    required this.area,
    required this.image,
    double? minimum,
  }) : minimum = minimum ??
            math.min(area.width / image.width, area.height / image.height);

  final bool pinch;
  final Size area, image;
  final Offset offset;
  final double minimum;
  double scale;
  double _travel = 0;

  bool get showMap => pinch && scale <= .88 * minimum;

  int? next(Map<int, Rect> screens, int current) {
    if (pinch || _travel.abs() < 56) return null;
    final left = _travel > 0;
    final gap = area.width - image.width * scale;
    if (left ? offset.dx < -.5 : offset.dx > gap + .5) return null;
    return RuangDisplayMap.neighbor(screens, current, left);
  }

  void add(double factor, Offset delta) {
    if (pinch) {
      scale *= factor;
    } else {
      _travel += delta.dx;
    }
  }
}
