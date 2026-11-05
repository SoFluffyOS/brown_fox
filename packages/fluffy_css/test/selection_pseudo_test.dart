import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  test('::selection rules give an element with text a selection style', () {
    final doc = StyledDocument(
      '<style>::selection{color:#f00}#a::selection{background:#ff0}</style>'
      '<p id="a">text</p><div id="b"><p>inner</p></div>',
    );
    final a = doc.engine.selectionOf(doc.byId('a'));
    expect(a?.backgroundColor, 0xFFFFFF00);
    expect(a?.color, 0xFFFF0000);
    // Only an element with text of its own has one.
    expect(doc.engine.selectionOf(doc.byId('b')), isNull);
  });
}
