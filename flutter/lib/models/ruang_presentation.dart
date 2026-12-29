import 'package:flutter/widgets.dart';

/// Validates one presentation target against the session state that installed
/// it. The target object is part of the key, so a stale A callback cannot
/// complete a later A selection.
class RuangPresentationGuard {
  RuangPresentationGuard({
    required this.target,
    required this.token,
    required this.display,
    required this.linkEpoch,
    required this.inputEpoch,
    required this.readLinkEpoch,
    required this.readInputEpoch,
    required this.readDisplay,
    required this.pendingMatches,
    required this.valid,
  });

  final RuangPresentation target;
  final String token;
  final int display;
  final int linkEpoch;
  final int inputEpoch;
  final int Function() readLinkEpoch;
  final int Function() readInputEpoch;
  final int Function() readDisplay;
  final bool Function() pendingMatches;
  final bool Function() valid;

  bool matches(RuangPresentation? installed) =>
      identical(installed, target) &&
      target.token == token &&
      target.display == display &&
      readLinkEpoch() == linkEpoch &&
      readInputEpoch() == inputEpoch &&
      readDisplay() == display &&
      pendingMatches() &&
      valid();

  RuangPresentation? restoreOnFailure({
    required RuangPresentation? installed,
    required RuangPresentation? previous,
    required bool success,
  }) =>
      !success && identical(installed, target) ? previous : installed;

  void restoreIfNeeded({
    required RuangPresentation? installed,
    required RuangPresentation? previous,
    required bool success,
    required ValueChanged<RuangPresentation?> install,
  }) {
    final restored = restoreOnFailure(
      installed: installed,
      previous: previous,
      success: success,
    );
    if (!identical(restored, installed)) install(restored);
  }
}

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
