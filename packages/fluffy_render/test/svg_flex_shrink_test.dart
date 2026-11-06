import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An `<svg>` inside a page hides its overflow, as Chrome's user-agent
/// sheet has it, so as a flex item its automatic minimum size is 0 and it
/// shrinks below the size its attributes give it (checked with
/// tool/line_probe.sh, page svgflex).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('two svgs share a row too narrow for both', () {
    final page = layoutHtml(
      '<div style="display:flex;width:100px">'
      '<svg id="a" width="80" height="20"></svg>'
      '<svg id="b" width="80" height="20"></svg></div>',
    );
    expect(page.boxOf('a').width, 50);
    expect(page.boxOf('b').width, 50);
  });

  test('an svg with visible overflow keeps its width', () {
    final page = layoutHtml(
      '<div style="display:flex;width:100px">'
      '<svg id="a" width="80" height="20" style="overflow:visible"></svg>'
      '<svg id="b" width="80" height="20"></svg></div>',
    );
    expect(page.boxOf('a').width, 80);
    expect(page.boxOf('b').width, 20);
  });
}
