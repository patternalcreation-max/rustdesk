import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_navigation.dart';
import 'package:flutter_hbb/mobile/widgets/ruang_quick_apps.dart';

void main() {
  const a = RuangApp(token: 'a', label: 'Codex 1', display: 0);
  const b = RuangApp(token: 'b', label: 'Chrome 1', display: 0);
  const c = RuangApp(token: 'c', label: 'Chrome 2', display: 0);
  test('Observed front leads, other windows keep their recent order', () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'b');
    expect(bar.apps, [b, a, c]);
    bar.populate([c, a, b], 'c');
    expect(bar.apps, [c, b, a]);
    expect(bar.active, 'c');
    bar.foreground('a');
    expect(bar.apps, [a, c, b]);
    bar.populate([b, c, a], 'elsewhere');
    expect(bar.active, isNull);
    expect(bar.apps, [a, c, b]);
    bar.populate([a, b], 'a');
    expect(bar.begin(c), isFalse);
    expect(bar.begin(b), isTrue);
    expect(bar.begin(a), isFalse);
    expect(bar.pending, 'b');
    bar.complete(b, false);
    expect(bar.active, isNull);
    expect(bar.pending, isNull);
    expect(bar.apps, [a, b]);
    expect(bar.begin(b), isTrue);
    expect(bar.apps, [a, b]);
    bar.complete(b, true);
    expect(bar.apps, [b, a]);
    expect(bar.active, 'b');
    bar.dispose();
  });

  test('Touch, drag and scroll retain all observations until release', () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'a');
    final held = bar.apps;
    bar.setInteracting(true);
    bar.foreground('c');
    bar.populate([a, c, b], 'b');
    expect(bar.apps, same(held));
    bar.setInteracting(false);
    expect(bar.apps, [b, c, a]);
    bar.setInteracting(true);
    bar.foreground('a');
    expect(bar.begin(c), isTrue);
    bar.complete(c, true);
    expect(bar.apps, [b, c, a]);
    bar.setInteracting(false);
    expect(bar.apps, [c, a, b]);
    bar.dispose();
    bar.setInteracting(false); // A post-frame release can outlive the bar.
  });

  test('85 collapse preserves recency without stale tap targets', () {
    final bar = RuangQuickApps();
    bar.populate([a, b, c], 'c');
    bar.foreground('b');
    bar.collapse();
    expect(bar.apps, isEmpty);
    expect(bar.begin(b), isFalse);
    expect(bar.matches('a', 0, RegExp('Codex')), isTrue);
    expect(bar.matches('a', 1, RegExp('Codex')), isFalse);
    bar.populate([a, b, c], 'b');
    expect(bar.apps, [b, c, a]);
    bar.clear();
    expect(bar.matches('a', 0, RegExp('Codex')), isFalse);
    bar.dispose();
  });

  test('Held tiles cannot target a replacement with the same label', () {
    final bar = RuangQuickApps();
    const next = RuangApp(token: 'new', label: 'Chrome 1', display: 0);
    bar.populate([a, b, c], 'a');
    bar.setInteracting(true);
    final unchanged = RuangApp(token: 'a', label: 'Codex 1', display: 0);
    bar.populate([unchanged, next, c], 'new');
    expect(bar.apps, [a, b, c]);
    expect(bar.begin(b), isFalse);
    expect(bar.begin(next), isFalse);
    expect(bar.begin(a), isTrue);
    bar.setInteracting(false);
    bar.complete(a, true);
    expect(bar.apps, [a, next, c]);
    expect(bar.begin(b), isFalse);
    bar.dispose();
  });

  test('85 rotating tokens preserve order and invalidate held targets', () {
    final bar = RuangQuickApps();
    const first = RuangApp(
      token: 'c1',
      windowId: 'stable',
      label: 'Chrome 1',
      display: 0,
    );
    const refreshed = RuangApp(
      token: 'c2',
      windowId: 'stable',
      label: 'Chrome 1',
      display: 0,
      minimized: true,
    );
    bar.populate([a, first, c], first.token);
    bar.setInteracting(true);
    bar.populate([a, c, refreshed], null);
    expect(bar.begin(first), isFalse);
    expect(bar.begin(refreshed), isFalse);
    bar.setInteracting(false);
    expect(bar.apps, [refreshed, a, c]);
    expect(bar.begin(first), isFalse);
    expect(bar.begin(refreshed), isTrue);
    expect(bar.pending, 'c2');
    bar.dispose();
  });

  test('Revision guards asynchronous reads independently of touch state', () {
    final bar = RuangQuickApps();
    final start = bar.revision;
    bar.populate([a, b], 'a');
    expect(bar.revision, start + 1);
    bar.setInteracting(true);
    bar.foreground('b');
    bar.foreground('b');
    bar.setInteracting(false);
    expect(bar.revision, start + 2);
    expect(bar.begin(a), isTrue);
    expect(bar.revision, start + 3);
    bar.populate([b], 'b');
    bar.complete(b, true);
    expect(bar.revision, start + 3);
    bar.complete(a, true);
    expect(bar.revision, start + 4);
    bar.setInteracting(true);
    bar.clear();
    expect(bar.revision, start + 5);
    bar.populate([a, b], 'b');
    expect(bar.apps, [b, a]);
    bar.dispose();
  });

  test('Fresh selection survives stale async completion and reconnect', () {
    final bar = RuangQuickApps();
    bar.populate([a, b], 'b');
    expect(bar.begin(a), isTrue);
    bar.populate([b], 'b');
    expect(bar.pending, 'a');
    bar.clear();
    expect(bar.apps, isEmpty);
    final fresh = RuangApp(token: 'a', label: 'Codex 1', display: 0);
    bar.populate([fresh, b], 'b');
    expect(bar.begin(fresh), isTrue);
    bar.complete(a, true);
    expect(bar.pending, 'a');
    expect(bar.active, 'b');
    bar.complete(fresh, true);
    expect(bar.active, 'a');
    expect(bar.pending, isNull);
    bar.dispose();
  });
}
