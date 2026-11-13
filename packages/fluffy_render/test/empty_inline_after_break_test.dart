import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An empty inline box after the `<br>` that ends a block stands on no
/// line, so its font does not make the line of the `<br>` taller, as in
/// Chrome (probe t1002 f / h / j). Ahem on lines 10px high: a 40px empty
/// span on one stands 9px above it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:100px';

  double height(String inner) => layoutHtml(
    '<!DOCTYPE html><div id="d" style="$block">$inner</div>',
    css: 'body { margin: 0 }',
  ).boxOf('d').height;

  test('a big empty span after the last br adds nothing', () {
    expect(height('XX<br>'), closeTo(10, 0.01));
    expect(height('XX<br><span style="font-size:40px"></span>'), 10);
    expect(
      height('XX<br><span></span><span style="font-size:40px"></span>'),
      closeTo(10, 0.01),
    );
    expect(height('XX<br><span style="font-size:40px"></span> '), 10);
  });

  test('one followed by text stands on its line', () {
    expect(
      height('XX<br><span style="font-size:40px"></span>X'),
      closeTo(29, 0.01),
    );
  });
}
