import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/models/ruang_presentation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('presentation exposes its app token and acknowledges after paint',
      (tester) async {
    var acknowledged = 0;
    final target = RuangPresentation(0, 'app-a', () => acknowledged++);

    await tester.pumpWidget(target.wrap(const SizedBox.expand()));

    expect(target.token, 'app-a');
    expect(acknowledged, 1);
  });

  testWidgets('offstage presentation stays blocked until its child paints',
      (tester) async {
    var inputBlocked = true;
    final target = RuangPresentation(0, 'app-a', () => inputBlocked = false);

    await tester.pumpWidget(
      Offstage(offstage: true, child: target.wrap(const SizedBox.expand())),
    );
    expect(inputBlocked, isTrue);

    await tester.pumpWidget(target.wrap(const SizedBox.expand()));
    expect(inputBlocked, isFalse);
  });

  test('a stale A callback cannot acknowledge the replacement A target', () {
    RuangPresentation? installed;
    var acknowledged = 0;
    late RuangPresentation firstA;
    late RuangPresentation b;
    late RuangPresentation secondA;
    firstA = RuangPresentation(0, 'a', () {
      if (identical(installed, firstA)) acknowledged++;
    });
    b = RuangPresentation(0, 'b', () {
      if (identical(installed, b)) acknowledged++;
    });
    secondA = RuangPresentation(0, 'a', () {
      if (identical(installed, secondA)) acknowledged++;
    });

    installed = firstA;
    installed = b;
    installed = secondA;
    firstA.present();
    expect(acknowledged, 0);
    secondA.present();
    expect(acknowledged, 1);
  });
}
