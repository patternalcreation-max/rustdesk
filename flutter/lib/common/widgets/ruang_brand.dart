import 'dart:math' as math;
import 'package:flutter/material.dart';

const ruangTeal = Color(0xff00766e);
const ruangMint = Color(0xff83edd0);

class RuangBrand extends StatelessWidget {
  const RuangBrand(
      {super.key,
      this.inverse = false,
      this.compact = false,
      this.buildNumber = const String.fromEnvironment('RUANG_BUILD_NUM')});
  final String buildNumber;
  final bool inverse, compact;

  @override
  Widget build(BuildContext context) {
    final dark = inverse || Theme.of(context).brightness == Brightness.dark;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: compact ? 32 : 42,
        height: compact ? 32 : 42,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(compact ? 10 : 14),
          gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff16ac91), Color(0xff00645c)]),
          border: Border.all(color: const Color(0x4069f3d3)),
        ),
        child: Icon(Icons.space_dashboard_rounded,
            color: Colors.white, size: compact ? 20 : 27),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ruang 2.0',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: compact ? 19 : 26,
                      letterSpacing: -.8,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      color: dark ? Colors.white : const Color(0xff102e32))),
              if (buildNumber.isNotEmpty)
                Text('Build $buildNumber',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: compact ? 11 : 12,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        letterSpacing: .35,
                        color: dark ? ruangMint : ruangTeal)),
            ]),
      ),
    ]);
  }
}

/// Keep the entire form usable as the desktop window is resized.
class RuangDesktopCard extends StatelessWidget {
  const RuangDesktopCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: dark ? const Color(0xff173338) : const Color(0xffe9f6f2),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ruangTeal.withOpacity(.18))),
        child: LayoutBuilder(
            builder: (_, limits) => Stack(
                  children: [
                    if (limits.maxWidth >= 520)
                      PositionedDirectional(
                          start: 370,
                          top: 0,
                          bottom: 0,
                          end: 0,
                          child: const CustomPaint(painter: RuangHorizon())),
                    Align(
                        alignment: AlignmentDirectional.centerStart,
                        heightFactor: 1,
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: child))
                  ],
                )));
  }
}

/// Scales to the dimension of the connection card. No remote screen is sampled.
class RuangHorizon extends CustomPainter {
  const RuangHorizon();

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final paint = Paint();
    canvas.save();
    canvas.clipRect(box);
    canvas.drawRect(
        box,
        paint
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff092c3b), Color(0xff116761), Color(0xff42a78b)],
          ).createShader(box));
    final k = math.min(size.width / 340, size.height / 180);
    canvas.translate((size.width - 340 * k) / 2, (size.height - 180 * k) / 2);
    canvas.scale(k);
    const sun = Offset(200, 83);
    canvas.drawCircle(
        sun,
        152,
        paint
          ..shader = const RadialGradient(
                  colors: [Color(0x607bffdf), Color(0x007bffdf)])
              .createShader(Rect.fromCircle(center: sun, radius: 152)));
    paint.shader = null;
    for (var i = 0; i < 24; i++) {
      final y = i * 5.0;
      final line = Path()
        ..moveTo(-300, 85 + y)
        ..cubicTo(45, -20 + y, 67, 206 + y, 228, 109 + y * .62)
        ..cubicTo(310, 58 + y * .65, 450, 45 + y, 700, 150 + y);
      canvas.drawPath(
          line,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = .75
            ..color = const Color(0x3865efca));
    }
    void device(Rect r, bool tablet) {
      final frame = RRect.fromRectAndRadius(r, const Radius.circular(11));
      canvas.drawShadow(
          Path()..addRRect(frame), const Color(0xff032027), 13, true);
      canvas.drawRRect(
          frame,
          paint
            ..style = PaintingStyle.fill
            ..color = const Color(0xff133f49));
      canvas.drawRRect(
          frame,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.45
            ..color = const Color(0xffacfae2));
      canvas.save();
      canvas.clipRRect(frame.deflate(5));
      canvas.translate(r.left, r.top);
      canvas.scale(r.width / 180, r.height / 110);
      canvas.drawRect(
          const Rect.fromLTWH(0, 0, 180, 110),
          paint
            ..style = PaintingStyle.fill
            ..shader = LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: tablet
                        ? const [Color(0xff7dd6dc), Color(0xfffde3b9)]
                        : const [
                            Color(0xff397c96),
                            Color(0xff81dfcf),
                            Color(0xffffddac)
                          ])
                .createShader(const Rect.fromLTWH(0, 0, 180, 100)));
      paint.shader = null;
      canvas.drawCircle(
          const Offset(122, 39), 16, paint..color = const Color(0xffffedc1));
      for (var i = 0; i < 4; ++i) {
        final y = i * 12.0;
        final path = Path()
          ..moveTo(0, 50 + y)
          ..cubicTo(59, 2 + y * 2, 95, 116 - y, 180, 36 + y)
          ..lineTo(180, 110)
          ..lineTo(0, 110)
          ..close();
        canvas.drawPath(
            path,
            paint
              ..color = const [
                Color(0xff4faf99),
                Color(0xff168982),
                Color(0xff116367),
                Color(0xff0a424f)
              ][i]);
      }
      canvas.restore();
      if (tablet) {
        canvas.drawLine(
            r.bottomCenter + const Offset(-14, -9),
            r.bottomCenter + const Offset(14, -9),
            paint
              ..color = Colors.white
              ..strokeWidth = 1.6
              ..strokeCap = StrokeCap.round);
      }
    }

    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(129, 118, 29, 27), const Radius.circular(4)),
        paint
          ..style = PaintingStyle.fill
          ..color = const Color(0xff8bcdc2));
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(103, 141, 80, 5), const Radius.circular(4)),
        paint..color = const Color(0xffb2f1db));
    device(const Rect.fromLTWH(52, 19, 183, 110), false);
    device(const Rect.fromLTWH(178, 72, 114, 84), true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(RuangHorizon oldDelegate) => false;
}
