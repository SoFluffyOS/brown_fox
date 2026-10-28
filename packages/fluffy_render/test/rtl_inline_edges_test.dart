import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide, so at 10px each character is 10px wide. An
/// inline box has its margin, border and padding on the sides they name,
/// whichever way it or its text reads, once it stands on one line (checked
/// with tool/line_probe.sh, pages rtl and rtlboxes).
Matcher _near(double left, double width) => orderedEquals([
  closeTo(left, 0.01),
  closeTo(width, 0.01),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const edges = 'margin:0 4px 0 9px;padding:0 3px 0 6px';

  List<double> boxOf(String direction, String inline) {
    final doc = layoutHtml(
      '<div style="width:200px;font:10px/10px Ahem;direction:$direction">'
      'aa <span id="s" style="$inline">bb</span> cc</div>',
    );
    final rect = ClientRects(doc.layout).of(doc.byId('s')).single;
    return [rect.left, rect.width];
  }

  test('a box that reads from the right keeps its left edge on the left', () {
    // The line is 102px wide and starts at 98; the box follows aa and a
    // space and its margin on the left.
    expect(boxOf('rtl', edges), _near(137, 29));
  });

  test('a box that reads from the left does too in text from the right', () {
    expect(boxOf('rtl', '$edges;direction:ltr'), _near(137, 29));
  });

  test('a box that reads from the right does in text from the left', () {
    expect(boxOf('ltr', '$edges;direction:rtl'), _near(39, 29));
  });

  test('a box in text that reads like it keeps its sides as it did', () {
    expect(boxOf('ltr', edges), _near(39, 29));
  });
}
