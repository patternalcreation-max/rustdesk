import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/common/widgets/gestures.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_glide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final moves = <Offset>[];
  late RuangGlide glide;
  var allowed = true;
  var accepted = true;

  Future<void> show(WidgetTester tester) async {
    moves.clear();
    allowed = accepted = true;
    glide = RuangGlide(allowed: () => allowed, move: moves.add);
    addTearDown(glide.dispose);
    await tester.pumpWidget(glide.listen(RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        CustomTouchGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<CustomTouchGestureRecognizer>(
          () => CustomTouchGestureRecognizer(),
          (recognizer) => recognizer.onOneFingerPanUpdate = (_) {
            if (accepted) glide.cursorMoved();
          },
        ),
      },
      child: const SizedBox.expand(),
    )));
  }

  Future<TestGesture> sweep(WidgetTester tester, {double dx = 22}) async {
    final finger = await tester.startGesture(const Offset(160, 180));
    for (var i = 1; i <= 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      await finger.moveBy(Offset(dx, 0),
          timeStamp: Duration(milliseconds: i * 10));
    }
    expect(moves, isEmpty, reason: 'No extra movement until release');
    return finger;
  }

  const lift = Duration(milliseconds: 62);
  const settle = Duration(milliseconds: 300);

  testWidgets('a fast finger sweep glides, decelerates and stops',
      (tester) async {
    await show(tester);
    final finger = await sweep(tester);
    await finger.up(timeStamp: lift);
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(moves.length, greaterThan(2));
    expect(moves.first.dx, greaterThan(moves.last.dx));
    for (final move in moves) {
      expect(move.dy, closeTo(0, 1e-6));
      expect(move.dx, greaterThan(0));
    }
    expect(moves.fold<double>(0, (sum, d) => sum + d.dx),
        inInclusiveRange(30, 96.01));
    moves.clear();
    await tester.pump(settle);
    expect(moves, isEmpty);
  });

  testWidgets('slow positioning, a pause and blocked gestures do not coast',
      (tester) async {
    await show(tester);
    for (final mode in ['slow', 'pause', 'blocked', 'disabled']) {
      accepted = mode != 'blocked';
      glide.enabled = mode != 'disabled';
      final finger = await sweep(tester, dx: mode == 'slow' ? 4 : 24);
      await finger.up(timeStamp: mode == 'pause' ? settle : lift);
      await tester.pump();
      await tester.pump(settle);
      expect(moves, isEmpty, reason: mode);
    }
  });

  testWidgets('a second finger or a canceled gesture suppresses momentum',
      (tester) async {
    await show(tester);
    final first = await sweep(tester);
    final second = await tester.startGesture(const Offset(40, 60));
    await second.up();
    await first.up(timeStamp: lift);
    await tester.pump();
    await tester.pump(settle);
    final canceled = await sweep(tester);
    await canceled.cancel();
    await tester.pump();
    await tester.pump(settle);
    expect(moves, isEmpty);
  });

  testWidgets('touch and loss of session control interrupt a running glide',
      (tester) async {
    await show(tester);
    for (final end in ['tap', 'permission', 'background']) {
      allowed = true;
      final finger = await sweep(tester, dx: -20);
      await finger.up(timeStamp: lift);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(moves.single.dx, lessThan(0));
      if (end == 'tap') await tester.tapAt(const Offset(380, 420));
      if (end == 'permission') allowed = false;
      if (end == 'background') glide.stop();
      moves.clear();
      await tester.pump(settle);
      expect(moves, isEmpty, reason: end);
    }
  });
}
