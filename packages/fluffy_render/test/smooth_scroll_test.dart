import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('animateTo eases to the target over frames', (tester) async {
    final controller = HtmlViewportController()..updateExtent(5000, 500);
    addTearDown(controller.dispose);
    controller.animateTo(1000);
    expect(controller.scrollY, 0);
    expect(controller.isAnimating, isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midway = controller.scrollY;
    expect(midway, greaterThan(0));
    expect(midway, lessThan(1000));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.scrollY, greaterThan(midway));
    await tester.pump(const Duration(seconds: 1));
    expect(controller.scrollY, 1000);
    expect(controller.isAnimating, isFalse);
  });

  testWidgets('a jump or a new target replaces a running animation', (
    tester,
  ) async {
    final controller = HtmlViewportController()..updateExtent(5000, 500);
    addTearDown(controller.dispose);
    controller.animateTo(1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    controller.scrollTo(200);
    expect(controller.isAnimating, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.scrollY, 200);
    controller.animateTo(4800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    controller.animateTo(300);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.scrollY, 300);
  });

  testWidgets('a scroll animation steps an eased fraction to one', (
    tester,
  ) async {
    final steps = <double>[];
    final animation = ScrollAnimation(onStep: steps.add)..start();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(seconds: 1));
    expect(animation.isActive, isFalse);
    expect(steps.last, 1);
    for (var index = 1; index < steps.length; index++) {
      expect(steps[index], greaterThanOrEqualTo(steps[index - 1]));
    }
    final cancelled = <double>[];
    ScrollAnimation(onStep: cancelled.add)
      ..start()
      ..cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(cancelled, isEmpty);
  });
}
