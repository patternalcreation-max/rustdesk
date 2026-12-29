import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/ruang/performance.dart';

void main() {
  test('quality enters low blur after three over-budget frames', () {
    final controller = RuangGlassQualityController();
    var changes = 0;
    controller.addListener(() => changes++);

    for (var i = 0; i < 2; i++) {
      controller.observeFrame(const Duration(microseconds: 16668));
    }
    expect(controller.quality, RuangGlassQuality.full);
    expect(changes, 0);

    controller.observeFrame(const Duration(microseconds: 16668));
    expect(controller.quality, RuangGlassQuality.lowBlur);
    expect(changes, 1);
  });

  test('quality needs thirty recovered frames and the cooldown before full',
      () {
    final controller = RuangGlassQualityController();
    for (var i = 0; i < 3; i++) {
      controller.observeFrame(const Duration(microseconds: 16668));
    }
    expect(controller.quality, RuangGlassQuality.lowBlur);

    for (var i = 0; i < 30; i++) {
      controller.observeFrame(const Duration(microseconds: 16667));
    }
    expect(controller.quality, RuangGlassQuality.full);
  });

  test('quality falls back to a solid surface under sustained pressure', () {
    final controller = RuangGlassQualityController();
    for (var i = 0; i < 3; i++) {
      controller.observeFrame(const Duration(microseconds: 16668));
    }
    expect(controller.quality, RuangGlassQuality.lowBlur);

    for (var i = 0; i < 30; i++) {
      controller.observeFrame(const Duration(microseconds: 16668));
    }
    expect(controller.quality, RuangGlassQuality.solid);

    for (var i = 0; i < 30; i++) {
      controller.observeFrame(const Duration(microseconds: 16667));
    }
    expect(controller.quality, RuangGlassQuality.lowBlur);
  });

  test('quality cooldown prevents a short recovery from flapping', () {
    final controller = RuangGlassQualityController();
    var changes = 0;
    controller.addListener(() => changes++);
    for (var i = 0; i < 3; i++) {
      controller.observeFrame(const Duration(microseconds: 16668));
    }
    for (var i = 0; i < 30; i++) {
      controller.observeFrame(const Duration(microseconds: 1000));
    }
    expect(controller.quality, RuangGlassQuality.lowBlur);
    expect(changes, 1);
  });

  test('reset returns to full and only publishes a transition', () {
    final controller = RuangGlassQualityController();
    var changes = 0;
    controller.addListener(() => changes++);
    controller.reset();
    expect(controller.quality, RuangGlassQuality.full);
    expect(changes, 0);

    for (var i = 0; i < 3; i++) {
      controller.observeFrame(const Duration(microseconds: 16668));
    }
    expect(changes, 1);
    controller.reset();
    expect(controller.quality, RuangGlassQuality.full);
    expect(changes, 2);
    controller.reset();
    expect(changes, 2);
  });
}
