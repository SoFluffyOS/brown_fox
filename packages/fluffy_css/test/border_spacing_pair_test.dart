import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('border-spacing keeps a vertical length of its own', () {
    final doc = StyledDocument(
      '<div id="a" style="border-spacing:10px 4px"><p id="c"></p></div>'
      '<div id="b" style="border-spacing:6px"></div>'
      '<div id="e" style="border-spacing:10px -4px"></div>',
    );
    final a = doc.styleOfId('a');
    expect(a.pxOf(Prop.borderSpacing), 10);
    expect(a.pxOf(Prop.borderSpacingY), 4);
    // Both lengths are inherited.
    expect(doc.styleOfId('c').pxOf(Prop.borderSpacingY), 4);
    final b = doc.styleOfId('b');
    expect(b.pxOf(Prop.borderSpacing), 6);
    expect(b.kindOf(Prop.borderSpacingY), ValueKind.auto);
    // A negative length makes the declaration invalid.
    expect(doc.styleOfId('e').pxOf(Prop.borderSpacing), 0);
  });
}
