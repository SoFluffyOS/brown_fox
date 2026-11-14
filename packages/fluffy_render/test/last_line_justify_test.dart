import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `text-align-last: justify` stretches the last line, and each line a forced
// break ends, to the width at its spaces, as Chrome does whatever
// `text-align` is. Ahem 10px, 10px lines, 100px wide: "aa bb cc" / "dd ee ff".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      'div { width: 100px; font-size: 10px; line-height: 10px; '
      'text-align-last: justify }';

  /// The left and top of the first box of the element [id], to the nearest
  /// pixel.
  (int, int) at(FluffyDocument doc, String id) {
    final rect = ClientRects(doc.layout).of(doc.byId(id)).first;
    return (rect.left.round(), rect.top.round());
  }

  test('the last line is stretched to the width', () {
    final doc = layoutHtml(
      '<div>aa <span id="b">bb</span> cc dd <span id="e">ee</span> '
      '<span id="f">ff</span></div>',
      css: css,
    );
    expect(at(doc, 'b'), (30, 0));
    expect(at(doc, 'e'), (40, 10));
    expect(at(doc, 'f'), (80, 10));
  });

  test('a line a <br> ends is stretched too', () {
    final doc = layoutHtml(
      '<div style="text-align: justify">aa <span id="b">bb</span><br>cc '
      '<span id="d">dd</span> <span id="e">ee</span></div>',
      css: css,
    );
    expect(at(doc, 'b'), (80, 0));
    expect(at(doc, 'd'), (40, 10));
    expect(at(doc, 'e'), (80, 10));
  });

  test('a centred block stretches its last line from the left', () {
    final doc = layoutHtml(
      '<div style="text-align: center"><span id="a">aa</span> '
      '<span id="b">bb</span> <span id="c">cc</span></div>',
      css: css,
    );
    expect(at(doc, 'a'), (0, 0));
    expect(at(doc, 'b'), (40, 0));
    expect(at(doc, 'c'), (80, 0));
  });

  test('a no-break space is stretched', () {
    final doc = layoutHtml(
      '<div><span id="a">aa&nbsp;bb</span> <span id="c">cc</span></div>',
      css: css,
    );
    expect(ClientRects(doc.layout).of(doc.byId('a')).first.width.round(), 60);
    expect(at(doc, 'c'), (80, 0));
  });

  test('a line of one word stays at its start', () {
    final doc = layoutHtml('<div><span id="a">aaaa</span></div>', css: css);
    expect(at(doc, 'a'), (0, 0));
  });

  test('a last line of one word in a right-aligned block stands at the '
      'start', () {
    final doc = layoutHtml(
      '<div style="text-align: right">aa bb cc <span id="e">dddddddd</span>'
      '</div>',
      css: css,
    );
    expect(at(doc, 'e'), (0, 10));
  });

  test('text-align-last: auto leaves the last line at the start', () {
    final doc = layoutHtml(
      '<div style="text-align-last: auto">aa bb cc dd '
      '<span id="e">ee</span> ff</div>',
      css: css,
    );
    expect(at(doc, 'e'), (30, 10));
  });
}
