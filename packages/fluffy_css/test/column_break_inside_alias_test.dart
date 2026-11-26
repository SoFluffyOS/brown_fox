import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// `-webkit-column-break-inside: avoid` is the legacy spelling of
// `break-inside: avoid`, which Chrome reads; five of the parity sites write
// it with nothing else, to keep a box whole in its column.
void main() {
  String breakInside(String css) {
    final doc = StyledDocument('<div id="t"></div>', extraCss: css);
    final atom = doc.styleOfId('t').rawAtom(Prop.breakInside);
    if (atom < 0) return 'auto';
    return doc.arena.atoms.resolve(atom).trim();
  }

  test('-webkit-column-break-inside: avoid sets break-inside', () {
    expect(breakInside('#t { -webkit-column-break-inside: avoid }'), 'avoid');
  });

  test('page-break-inside still does', () {
    expect(breakInside('#t { page-break-inside: avoid }'), 'avoid');
  });
}
