import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The canvas lives in a retained OverlayEntry. Unmount its mouse controls
/// when the toolbar closes so they release buttons and stop intercepting taps.
class RuangMouseControls extends StatelessWidget {
  const RuangMouseControls({
    super.key,
    required this.barVisible,
    required this.child,
  });

  final ValueListenable<bool> barVisible;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: barVisible,
        child: child,
        builder: (_, visible, controls) =>
            visible ? controls! : const SizedBox.shrink(),
      );
}
