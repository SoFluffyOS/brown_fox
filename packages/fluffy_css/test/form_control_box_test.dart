import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  // Chrome lays these out with the user-agent borders below, though it
  // draws them as a thin line.
  test('buttons and text inputs have a 2px border, as in Chrome', () {
    final doc = StyledDocument(
      '<button id="b">x</button><input id="t"><input id="s" type="submit">'
      '<input id="c" type="checkbox"><input id="r" type="radio">',
    );
    for (final id in ['b', 't', 's']) {
      final style = doc.styleOfId(id);
      expect(style.pxOf(Prop.borderTopWidth), 2, reason: id);
      expect(style.pxOf(Prop.borderLeftWidth), 2, reason: id);
    }
    expect(doc.styleOfId('b').pxOf(Prop.paddingLeft), 6);
    expect(doc.styleOfId('t').pxOf(Prop.paddingLeft), 2);
    for (final id in ['c', 'r']) {
      expect(doc.styleOfId(id).pxOf(Prop.borderTopWidth), 0, reason: id);
    }
  });
}
