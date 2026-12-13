import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/ruang_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final requests = <(int, int, int, int, int)>[];
  var minimized = false;

  Future<void> open(WidgetTester tester, {bool fail = false}) async {
    requests.clear();
    minimized = false;
    await tester.pumpWidget(MaterialApp(
      home: RuangWorkspace(
        request: (action, a, b, c, d) {
          requests.add((action, a, b, c, d));
          if (action == 0) return ['Browser', 'Editor'];
          if (action == 2 && fail) throw Exception('Ukuran tidak tersedia');
          if (action == 2) return {'x': -1600, 'y': 0, 'w': 1280, 'h': 880};
          if (action == 3) return {'x': 100, 'y': 5, 'w': 1024, 'h': 768};
          return null;
        },
        minimize: () async {
          minimized = true;
        },
      ),
    ));
    final apply = find.byWidgetPredicate((widget) => widget is FilledButton);
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tap(tester, 'Pilih jendela utama');
    await tap(tester, 'Editor');
  }

  const dock = MethodChannel('ruang/dock');
  final events = <MethodCall>[];
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    events.clear();
    messenger.setMockMethodCallHandler(dock, (call) async {
      events.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(dock, null));

  testWidgets('dock keeps the active panel through rotation and can be hidden',
      (tester) async {
    Future<void> select(int action) async {
      await messenger.handlePlatformMessage(dock.name,
          dock.codec.encodeMethodCall(MethodCall('select', action)), (_) {});
      await tester.pumpAndSettle();
    }

    await open(tester);
    await tap(tester, 'Tanpa jendela kedua');
    await tap(tester, 'Browser');
    await tap(tester, 'Terapkan');
    expect(events.single.method, 'show');
    expect(events.single.arguments, [-1600, 0, 1280, 880, -1, 11, 0]);
    await select(1);
    expect(requests.last, (2, 11, 56, 1, 0));
    await select(2);
    expect(requests.last, (2, -11, 56, 1, 1));
    await select(-1);
    expect(requests.last, (2, -11, 56, -1, 1));
    await select(3);
    expect(events.last.method, 'hide');
    await select(0);
    expect(requests.last, (2, -11, 56, -1, 1));
    await tap(tester, 'Pulihkan posisi');
    expect(requests.last.$1, 4);
  });

  testWidgets('selects distinct windows, focuses either and restores positions',
      (tester) async {
    await open(tester);
    await tap(tester, 'Tanpa jendela kedua');
    expect(find.text('Editor'), findsOneWidget);
    await tap(tester, 'Browser');
    await tap(tester, 'Terapkan');
    expect(requests, contains((1, 1, 0, 0, 0)));
    expect(requests.last, (2, 11, 56, -1, 0));
    expect(minimized, isTrue);
    expect(find.textContaining('1280 × 880 px'), findsOneWidget);
    await tap(tester, 'Fokus B');
    expect(requests.last, (2, 11, 56, 1, 0));
    await tap(tester, 'Fokus A');
    expect(requests.last, (2, 11, 56, 0, 0));
    await tap(tester, 'Tampilkan keduanya');
    expect(requests.last, (2, 11, 56, -1, 0));
    await tap(tester, 'Pulihkan posisi');
    await tester.pump(const Duration(seconds: 3));
    expect(events.last.method, 'hide');
    expect(requests.last.$1, 4);
    expect(find.text('Fokus A'), findsNothing);
    expect(find.text('Terapkan'), findsOneWidget);
  });

  testWidgets('narrow workspace stacks portrait panels and follows resizing',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await open(tester);
    await tap(tester, 'Tanpa jendela kedua');
    await tap(tester, 'Browser');
    await tap(tester, 'iPad 13″');
    await tap(tester, 'Landscape');
    expect(find.text('Atas bawah'), findsOneWidget);
    final slider = find.byType(Slider);
    await tester.ensureVisible(slider);
    await tester.tap(slider);
    await tester.pumpAndSettle();
    await tap(tester, 'Terapkan');
    expect(requests.last, (2, -13, 50, -1, 1));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('1024 × 768 px'), findsOneWidget);
    expect(events.last.arguments, [100, 5, 1024, 768, -1, -13, 1]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(requests.last.$1, 4);
  });

  testWidgets('single app layout failure restores before allowing another try',
      (tester) async {
    await open(tester, fail: true);
    await tap(tester, 'Monitor');
    await tap(tester, 'Terapkan');
    expect(requests, contains((1, 1, -1, 0, 0)));
    expect(requests, contains((2, 0, 56, -1, 0)));
    expect(requests.last.$1, 4);
    expect(minimized, isFalse);
    expect(find.text('Ukuran tidak tersedia'), findsOneWidget);
    expect(find.byTooltip('Muat ulang jendela'), findsOneWidget);
  });
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}
