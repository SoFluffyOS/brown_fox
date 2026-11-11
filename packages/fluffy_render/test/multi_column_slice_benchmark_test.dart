import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// Slicing a tall block between columns stays cheap: a block of a set
// height with fifty children and an empty one thousands of pixels tall,
// in a balanced multi-column box, lay out again in a few milliseconds,
// not in a time that grows with their height.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tall sliced blocks lay out again quickly', () {
    final children = StringBuffer();
    for (var index = 0; index < 50; index++) {
      children.write('<div style="height:20px">line $index</div>');
    }
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    document.loadString(
      '<!DOCTYPE html><body style="margin:0;font:10px/20px Ahem">'
      '<div style="columns:3;column-gap:10px">'
      '<div style="height:3000px">$children</div>'
      '<div style="height:5000px"></div></div></body>',
    );
    var width = 800.0;
    for (var warm = 0; warm < 3; warm++) {
      width = 1601 - width;
      document.pump(width, 600);
    }
    var best = double.infinity;
    for (var run = 0; run < 7; run++) {
      width = 1601 - width;
      final watch = Stopwatch()..start();
      document.pump(width, 600);
      watch.stop();
      final ms = watch.elapsedMicroseconds / 1000;
      if (ms < best) best = ms;
    }
    // ignore: avoid_print
    print('sliced relayout: ${best.toStringAsFixed(2)} ms best of 7');
    expect(best, lessThan(8));
  });
}
