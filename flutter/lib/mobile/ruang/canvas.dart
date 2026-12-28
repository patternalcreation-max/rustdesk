import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/ruang_dock.dart' show dockLabel;
import 'surface.dart';

class RuangBezel extends StatelessWidget {
  const RuangBezel({super.key, required this.onLeft, required this.onRight});
  final VoidCallback onLeft;
  final VoidCallback? onRight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (ctx, box) {
        Widget edge(bool left, VoidCallback fire) {
          double travel = 0;
          return Positioned(
              top: box.maxHeight * .22,
              bottom: box.maxHeight * .22,
              left: left ? 0 : null,
              right: left ? null : 0,
              width: 14,
              child: GestureDetector(
                  // Participate in the horizontal drag arena while letting
                  // taps and vertical scrollbars reach the desktop beneath.
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (_) => travel = 0,
                  onHorizontalDragUpdate: (d) =>
                      travel += d.delta.dx * (left ? 1 : -1),
                  onHorizontalDragEnd: (_) {
                    if (travel > 22) fire();
                  },
                  child: IgnorePointer(
                      child: Center(
                          child: Container(
                              width: 3,
                              height: 45,
                              decoration: BoxDecoration(
                                  color: Colors.white38,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: const [
                                    BoxShadow(
                                        color: Colors.black26, blurRadius: 3)
                                  ]))))));
        }

        return Stack(children: [
          edge(true, onLeft),
          if (onRight != null) edge(false, onRight!)
        ]);
      });
}

class RuangTouchFeedback extends StatefulWidget {
  const RuangTouchFeedback(
      {super.key, required this.child, required this.enabled});
  final Widget child;
  final bool enabled;
  @override
  State<RuangTouchFeedback> createState() => _FeedbackState();
}

class _FeedbackState extends State<RuangTouchFeedback> {
  final mark = ValueNotifier<Offset?>(null);
  Timer? timeout;
  @override
  void dispose() {
    timeout?.cancel();
    mark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
      onPointerDown: (event) {
        if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) return;
        mark.value = event.localPosition;
        timeout?.cancel();
        timeout =
            Timer(const Duration(milliseconds: 160), () => mark.value = null);
      },
      child: Stack(fit: StackFit.expand, children: [
        widget.child,
        IgnorePointer(
            child: ValueListenableBuilder<Offset?>(
                valueListenable: mark,
                builder: (_, p, __) {
                  if (p == null) return const SizedBox.shrink();
                  return Stack(children: [
                    Positioned(
                        left: p.dx - 19,
                        top: p.dy - 19,
                        child: TweenAnimationBuilder<double>(
                            key: ValueKey(p),
                            tween: Tween(begin: 0.0, end: 1.0),
                            duration: const Duration(milliseconds: 160),
                            builder: (_, t, __) => Transform.scale(
                                scale: .6 + t * .4,
                                child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.tealAccent
                                            .withOpacity(.14 * (1 - t)),
                                        border: Border.all(
                                            width: 2,
                                            color: Colors.tealAccent
                                                .withOpacity(.9 * (1 - t))))))))
                  ]);
                }))
      ]));
}

class RuangSelectionCallout extends StatelessWidget {
  const RuangSelectionCallout(
      {super.key,
      required this.onCopy,
      required this.onShare,
      required this.onClose});
  final VoidCallback onCopy, onClose;
  final VoidCallback? onShare;
  @override
  Widget build(BuildContext context) => RuangGlass(
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        TextButton(onPressed: onCopy, child: Text(dockLabel('Copy', 'Salin'))),
        if (onShare != null)
          TextButton(
              onPressed: onShare, child: Text(dockLabel('To iPad', 'Ke iPad'))),
        IconButton(
            onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 18))
      ]));
}
