import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/models/ruang_presentation.dart';
import 'package:flutter_test/flutter_test.dart';

class _PresentationState {
  RuangPresentation? target;
  Object? pendingApp;
  int linkEpoch = 1;
  int inputEpoch = 1;
  int display = 0;
  bool valid = true;

  RuangPresentationGuard guard({
    required RuangPresentation target,
    required Object app,
    String? token,
  }) =>
      RuangPresentationGuard(
        target: target,
        token: token ?? target.token,
        display: target.display,
        linkEpoch: linkEpoch,
        inputEpoch: inputEpoch,
        readLinkEpoch: () => linkEpoch,
        readInputEpoch: () => inputEpoch,
        readDisplay: () => display,
        pendingMatches: () => identical(pendingApp, app),
        valid: () => valid,
      );
}

void main() {
  testWidgets('presentation exposes its token and acknowledges after paint',
      (tester) async {
    var acknowledged = 0;
    final target = RuangPresentation(0, 'app-a', () => acknowledged++);

    await tester.pumpWidget(target.wrap(const SizedBox.expand()));

    expect(target.token, 'app-a');
    expect(acknowledged, 1);
  });

  testWidgets('input stays blocked until the matching target paints',
      (tester) async {
    final state = _PresentationState();
    final app = Object();
    state.pendingApp = app;
    var inputBlocked = true;
    late RuangPresentation target;
    late RuangPresentationGuard guard;
    target = RuangPresentation(0, 'app-a', () {
      if (guard.matches(state.target)) inputBlocked = false;
    });
    guard = state.guard(target: target, app: app);
    state.target = target;

    await tester.pumpWidget(
      Offstage(offstage: true, child: target.wrap(const SizedBox.expand())),
    );
    expect(inputBlocked, isTrue);

    await tester.pumpWidget(target.wrap(const SizedBox.expand()));
    expect(inputBlocked, isFalse);
  });

  test('matching pending app completes and a different app is rejected', () {
    final state = _PresentationState();
    final appA = Object();
    final appB = Object();
    final target = RuangPresentation(0, 'app-a', () {});
    final guard = state.guard(target: target, app: appA);
    state.target = target;

    state.pendingApp = appA;
    expect(guard.matches(state.target), isTrue);
    state.pendingApp = appB;
    expect(guard.matches(state.target), isFalse);
  });

  test('A to B to A replacement rejects the stale callback', () {
    final state = _PresentationState();
    final appA = Object();
    final appB = Object();
    var acknowledged = 0;

    late RuangPresentationGuard guardA1;
    final targetA1 = RuangPresentation(0, 'app-a', () {
      if (guardA1.matches(state.target)) acknowledged++;
    });
    guardA1 = state.guard(target: targetA1, app: appA);
    state
      ..pendingApp = appA
      ..target = targetA1;

    final targetB = RuangPresentation(0, 'app-b', () {});
    final guardB = state.guard(target: targetB, app: appB);
    state
      ..pendingApp = appB
      ..target = targetB;

    late RuangPresentationGuard guardA2;
    final targetA2 = RuangPresentation(0, 'app-a', () {
      if (guardA2.matches(state.target)) acknowledged++;
    });
    guardA2 = state.guard(target: targetA2, app: appA);
    state
      ..pendingApp = appA
      ..target = targetA2;

    targetA1.present();
    expect(acknowledged, 0);
    expect(guardB.matches(state.target), isFalse);
    targetA2.present();
    expect(acknowledged, 1);
  });

  test('token, epoch, display, and target mismatches reject completion', () {
    final state = _PresentationState();
    final app = Object();
    final target = RuangPresentation(0, 'app-a', () {});
    final guard = state.guard(target: target, app: app);
    state
      ..pendingApp = app
      ..target = target;
    expect(guard.matches(state.target), isTrue);

    state.linkEpoch++;
    expect(guard.matches(state.target), isFalse);
    state.linkEpoch--;
    state.inputEpoch++;
    expect(guard.matches(state.target), isFalse);
    state.inputEpoch--;
    state.display = 1;
    expect(guard.matches(state.target), isFalse);
    state.display = 0;
    final tokenMismatch = state.guard(target: target, app: app, token: 'app-b');
    expect(tokenMismatch.matches(state.target), isFalse);
    final wrongToken = RuangPresentation(0, 'app-b', () {});
    expect(guard.matches(wrongToken), isFalse);
    state.target = null;
    expect(guard.matches(state.target), isFalse);
  });

  test('timeout cleanup restores only its still-installed failed target', () {
    final state = _PresentationState();
    final app = Object();
    final previous = RuangPresentation(0, 'previous', () {});
    final failed = RuangPresentation(0, 'app-a', () {});
    final newer = RuangPresentation(0, 'app-b', () {});
    final guard = state.guard(target: failed, app: app);

    expect(
      guard.restoreOnFailure(
        installed: failed,
        previous: previous,
        success: false,
      ),
      same(previous),
    );
    expect(
      guard.restoreOnFailure(
        installed: newer,
        previous: previous,
        success: false,
      ),
      same(newer),
    );
    expect(
      guard.restoreOnFailure(
        installed: failed,
        previous: previous,
        success: true,
      ),
      same(failed),
    );
  });

  test('stale cleanup leaves a newer target frame barrier intact', () {
    final state = _PresentationState();
    final app = Object();
    final failed = RuangPresentation(0, 'app-a', () {});
    final newer = RuangPresentation(0, 'app-b', () {});
    final previous = RuangPresentation(0, 'previous', () {});
    final guard = state.guard(target: failed, app: app);
    var installs = 0;
    var frameBarrierIntact = true;

    guard.restoreIfNeeded(
      installed: newer,
      previous: previous,
      success: false,
      install: (_) {
        installs++;
        frameBarrierIntact = false;
      },
    );

    expect(installs, 0);
    expect(frameBarrierIntact, isTrue);
  });
}
