import 'package:flutter/widgets.dart';

/// Each selection owns a distinct instance, including A → B → A. This painter
/// runs after the image child, so a decoded frame or an offstage build alone
/// cannot enable remote input.
class RuangPresentation extends CustomPainter {
  RuangPresentation(this.display, this.token, this.present);

  final int display;
  final String token;
  final VoidCallback present;
  bool _scheduled = false;

  Widget wrap(Widget child) =>
      _scheduled ? child : CustomPaint(foregroundPainter: this, child: child);

  @override
  void paint(Canvas canvas, Size size) {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => present());
  }

  @override
  bool shouldRepaint(RuangPresentation oldDelegate) => this != oldDelegate;
}
