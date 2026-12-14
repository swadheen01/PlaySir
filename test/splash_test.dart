import 'package:flutter_test/flutter_test.dart';
import 'package:playsir/features/splash/splash_screen.dart';

void main() {
  testWidgets('splash plays every stage and reports when finished', (
    tester,
  ) async {
    var finished = false;
    await tester.pumpWidget(SplashScreen(onFinished: () => finished = true));
    // Let the four logo layers load (real I/O), then resume fake time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );

    // Step through the intro frame by frame so every stage is painted.
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 400));

    expect(finished, isTrue);
    expect(find.text('PlaySir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
