import 'package:flutter_hbb/mobile/widgets/ruang_quality.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session extends Fake implements FFI {
  @override
  late final qualityMonitorModel =
      QualityMonitorModel(WeakReference<FFI>(this));
}

void main() {
  testWidgets('E2 manual_aktif_saat_gulir stops local adaptation', (t) async {
    final session = _Session();
    final quality = RuangQuality(session);
    addTearDown(quality.dispose);
    void delay(int ms) =>
        session.qualityMonitorModel.updateQualityStatus({'delay': '$ms'});

    delay(300);
    expect(quality.allowPreview, isTrue);
    quality.enable(true);
    delay(220);
    expect(quality.allowPreview, isFalse);
    delay(60);
    await t.pump(const Duration(seconds: 4));
    expect(quality.allowPreview, isFalse);
    await t.pump(const Duration(seconds: 1));
    expect(quality.allowPreview, isTrue);
    delay(300);
    quality.enable(false);
    delay(400);
    expect(quality.allowPreview, isTrue);
    expect(quality.enabled, isFalse);
  });
}
