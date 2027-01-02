import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/widgets/startup/wizz_splash_motion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('V12 uses all supplied frames and their declared image files', () async {
    const root = 'assets/wizz_splash_v12';
    final motion =
        jsonDecode(await rootBundle.loadString('$root/motion.json'))
            as Map<String, dynamic>;
    final frames = motion['frames'] as List<dynamic>;
    expect(motion['fps'], 30);
    expect(motion['durationMs'], 7600);
    expect(motion['background'], '#082F58');
    expect(frames, hasLength(228));
    expect((frames.first as List).single, ['logo', 0, 0, 160, 65.6, 0, 1]);
    expect((frames.last as List).any((layer) => layer[0] == 'clock'), isTrue);
    final keys = <String>{};
    for (final frame in frames) {
      for (final layer in frame as List) {
        expect(layer, hasLength(7));
        keys.add(layer[0] as String);
      }
    }
    expect(keys, hasLength(99));
    for (final key in keys) {
      expect(
        (await rootBundle.load('$root/assets/$key.png')).lengthInBytes,
        greaterThan(8),
      );
    }
  });

  testWidgets('static launch stays readable at scaled text and varied sizes', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in [
      const Size(320, 568),
      const Size(390, 844),
      const Size(430, 932),
      const Size(844, 390),
      const Size(500, 900),
      const Size(768, 1024),
      const Size(820, 1180),
      const Size(1024, 1366),
      const Size(1366, 1024),
      const Size(1440, 900),
    ]) {
      await tester.binding.setSurfaceSize(size);
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: const EdgeInsets.fromLTRB(0, 24, 0, 24),
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: Directionality(
                textDirection: direction,
                child: const WizzSplashMotion(loadingLabel: 'جارٍ التحميل…'),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(Image), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(
          tester.getRect(find.byType(Image)).bottom,
          lessThan(tester.getRect(find.text('جارٍ التحميل…')).top),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('splash can be replaced immediately while loading assets', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WizzSplashMotion(loadingLabel: 'Loading…')),
    );
    await tester.pumpWidget(const MaterialApp(home: Text('Next screen')));
    await tester.pumpAndSettle();
    expect(find.text('Next screen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
