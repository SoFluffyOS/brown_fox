import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('xmp, listing and plaintext are set as pre is', () {
    final doc = StyledDocument(
      '<pre id="pre">a</pre><xmp id="xmp">a</xmp>'
      '<listing id="listing">a</listing><plaintext id="plaintext">a',
    );
    final pre = doc.styleOfId('pre');
    for (final id in ['xmp', 'listing', 'plaintext']) {
      final style = doc.styleOfId(id);
      expect(style.display, Kw.block, reason: id);
      expect(style.whiteSpace, pre.whiteSpace, reason: id);
      expect(style.fontFamilyAtom, pre.fontFamilyAtom, reason: id);
      expect(style.pxOf(Prop.marginTop), pre.pxOf(Prop.marginTop), reason: id);
    }
  });
}
