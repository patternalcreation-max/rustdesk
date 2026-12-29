part of '../widgets/ruang_materials.dart';

enum _InkTool { arrow, box, cover }

/// All marks live in crop pixels, independent of iPad scale or rotation.
class _Mark {
  const _Mark(this.tool, this.color, this.start, this.end);
  final _InkTool tool;
  final Color color;
  final Offset start, end;
  List<int> get wire {
    final c = _RuangSnipOverlayState.colors.indexOf(color);
    if (tool == _InkTool.cover) {
      final rect = Rect.fromPoints(start, end);
      return [
        tool.index,
        rect.left.floor(),
        rect.top.floor(),
        rect.right.ceil(),
        rect.bottom.ceil(),
        0
      ];
    }
    return [
      tool.index,
      start.dx.round(),
      start.dy.round(),
      end.dx.round(),
      end.dy.round(),
      c < 0 ? 0 : c
    ];
  }

  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final bounds = Rect.fromPoints(start, end);
    if (tool == _InkTool.cover) {
      // Round outwards. Never retain a translucent edge on an opaque cover.
      canvas.drawRect(
          Rect.fromLTRB(bounds.left.floorToDouble(), bounds.top.floorToDouble(),
              bounds.right.ceilToDouble(), bounds.bottom.ceilToDouble()),
          p
            ..isAntiAlias = false
            ..color = Colors.black
            ..blendMode = BlendMode.src);
      return;
    }
    final w = (size.shortestSide / 120).clamp(2.0, 18.0).toDouble();
    p
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (tool == _InkTool.box) {
      canvas.drawRect(bounds, p);
    } else {
      final d = end - start;
      if (d.distance < 0.5) return;
      final tip =
          d / d.distance * (d.distance * .4).clamp(0.0, w * 4.5).toDouble();
      final wing = Offset(-tip.dy, tip.dx) * .6;
      canvas.drawLine(start, end, p);
      canvas.drawLine(end, end - tip + wing, p);
      canvas.drawLine(end, end - tip - wing, p);
    }
  }
}

void _drawMarks(Canvas canvas, Rect dest, Size source, Iterable<_Mark> marks) {
  if (marks.isEmpty || dest.isEmpty || source.isEmpty) return;
  canvas.save();
  canvas.clipRect(dest);
  canvas.translate(dest.left, dest.top);
  canvas.scale(dest.width / source.width, dest.height / source.height);
  for (final mark in marks) {
    mark.paint(canvas, source);
  }
  canvas.restore();
}

class _RuangSnipOverlay extends StatefulWidget {
  const _RuangSnipOverlay(
      {required this.image,
      required this.source,
      required this.initial,
      required this.onDone,
      required this.onCancel,
      required this.busy,
      required this.message});
  final ui.Image image;
  final Rect source;
  final List<_Mark> initial;
  final ValueChanged<List<_Mark>> onDone;
  final VoidCallback onCancel;
  final bool busy;
  final String? message;
  @override
  State<_RuangSnipOverlay> createState() => _RuangSnipOverlayState();
}

class _RuangSnipOverlayState extends State<_RuangSnipOverlay> {
  static const colors = [
    Color(0xffff503b),
    Color(0xffffcf29),
    Color(0xff00bdc2),
    Colors.white
  ];
  late final marks = List<_Mark>.of(widget.initial);
  final redo = <_Mark>[];
  _InkTool tool = _InkTool.arrow;
  int color = 0;
  int? pointer;
  Offset? start;
  _Mark? pending;
  Rect? began;
  void finish({bool save = false}) {
    final m = pending;
    if (save && m != null && (m.end - m.start).distance >= 1) {
      marks.add(m);
      redo.clear();
    }
    pointer = null;
    pending = null;
    start = null;
    began = null;
  }

  @override
  Widget build(BuildContext context) {
    final l = dockLabel;
    final size = widget.source.size;
    final locked = pointer != null || widget.busy;
    Widget button(_InkTool kind, String title, IconData icon) => IconButton(
        tooltip: title,
        icon: Icon(icon),
        isSelected: tool == kind,
        style: IconButton.styleFrom(
            backgroundColor: tool == kind ? const Color(0xff175e58) : null),
        onPressed: locked ? null : () => setState(() => tool = kind));
    return Column(children: [
      Expanded(child: LayoutBuilder(builder: (context, limits) {
        final fitted =
            applyBoxFit(BoxFit.contain, size, limits.biggest).destination;
        final rect =
            Alignment.center.inscribe(fitted, Offset.zero & limits.biggest);
        Offset pixel(Offset pos) => Offset(
            ((pos.dx - rect.left) * size.width / rect.width)
                .clamp(0.0, size.width)
                .toDouble(),
            ((pos.dy - rect.top) * size.height / rect.height)
                .clamp(0.0, size.height)
                .toDouble());
        return Listener(
            key: const ValueKey('ruang-snip-ink'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (widget.busy ||
                  pointer != null ||
                  marks.length >= 128 ||
                  !rect.contains(e.localPosition)) return;
              setState(() {
                pointer = e.pointer;
                start = pixel(e.localPosition);
                began = rect;
              });
            },
            onPointerMove: (e) {
              if (pointer != e.pointer) return;
              setState(() {
                if (began != rect) {
                  finish();
                  return;
                }
                pending =
                    _Mark(tool, colors[color], start!, pixel(e.localPosition));
              });
            },
            onPointerCancel: (e) {
              if (pointer == e.pointer) setState(() => finish());
            },
            onPointerUp: (e) {
              if (pointer == e.pointer)
                setState(() => finish(save: began == rect));
            },
            child: CustomPaint(
                size: limits.biggest,
                painter: _FramePainter(widget.image, widget.source, null,
                    [...marks, if (pending != null) pending!])));
      })),
      if (widget.message != null)
        _notice(widget.message!)
      else if (marks.length >= 128)
        _notice(l('Undo a mark to add another.',
            'Urungkan satu tanda untuk menambah lagi.')),
      if (widget.busy) const LinearProgressIndicator(),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  button(_InkTool.arrow, l('Arrow', 'Panah'),
                      Icons.north_east_rounded),
                  button(_InkTool.box, l('Rectangle', 'Kotak'),
                      Icons.crop_square_rounded),
                  button(_InkTool.cover, l('Solid cover', 'Tutup area'),
                      Icons.rectangle_rounded),
                  IconButton(
                      tooltip: l('Change color', 'Ganti warna'),
                      icon: Icon(Icons.circle,
                          color: tool == _InkTool.cover
                              ? Colors.black
                              : colors[color]),
                      onPressed: locked || tool == _InkTool.cover
                          ? null
                          : () => setState(
                              () => color = (color + 1) % colors.length)),
                  IconButton(
                      tooltip: l('Undo mark', 'Urungkan tanda'),
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: locked || marks.isEmpty
                          ? null
                          : () => setState(() => redo.add(marks.removeLast()))),
                  IconButton(
                      tooltip: l('Redo mark', 'Ulangi tanda'),
                      icon: const Icon(Icons.redo_rounded),
                      onPressed: locked || redo.isEmpty
                          ? null
                          : () => setState(() => marks.add(redo.removeLast()))),
                ]))),
        TextButton(
            onPressed: locked ? null : widget.onCancel,
            child: Text(l('Cancel', 'Batal'))),
        FilledButton(
            onPressed:
                locked ? null : () => widget.onDone(List.unmodifiable(marks)),
            child: Text(l('Done', 'Selesai'))),
      ])
    ]);
  }
}
