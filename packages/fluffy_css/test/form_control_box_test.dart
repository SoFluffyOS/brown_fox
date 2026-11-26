import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('a select the platform draws has a normal line height; one with '
      'appearance none takes the line height it is given', () {
    final doc = StyledDocument(
      '<style>select { line-height: 30px }</style><select id="a">'
      '<option>a</option></select><select id="b" style="appearance:none">'
      '<option>a</option></select><select id="c" '
      'style="-webkit-appearance:none"><option>a</option></select>'
      '<div id="d"></div>',
    );
    expect(doc.styleOfId('a').kindOf(Prop.lineHeight), ValueKind.normal);
    expect(doc.styleOfId('a').keywordOf(Prop.appearance), Kw.auto);
    expect(doc.styleOfId('b').lineHeightPx, 30);
    expect(doc.styleOfId('b').keywordOf(Prop.appearance), Kw.none);
    expect(doc.styleOfId('c').lineHeightPx, 30);
    expect(doc.styleOfId('d').keywordOf(Prop.appearance), Kw.none);
  });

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
    // Chrome's sheet gives buttons no corners; its theme rounds them.
    for (final id in ['b', 's']) {
      expect(doc.styleOfId(id).pxOf(Prop.borderTopLeftRadius), 0, reason: id);
    }
    expect(doc.styleOfId('t').pxOf(Prop.paddingLeft), 2);
    for (final id in ['c', 'r']) {
      expect(doc.styleOfId(id).pxOf(Prop.borderTopWidth), 0, reason: id);
    }
  });

  test('selects and disabled controls take Chrome\'s user-agent colors', () {
    final doc = StyledDocument(
      '<select id="s"><option>a</option></select>'
      '<select id="sd" disabled><option>a</option></select>'
      '<div style="color-scheme:dark"><select id="sk" disabled>'
      '<option>a</option></select></div>'
      '<button id="b" disabled>x</button><input id="t" disabled>'
      '<textarea id="x"></textarea>',
    );
    final select = doc.styleOfId('s');
    expect(select.backgroundColor, 0xFFEFEFEF);
    expect(select.pxOf(Prop.paddingLeft), 0);
    final disabled = doc.styleOfId('sd');
    expect(disabled.color, 0xFF808080);
    expect(disabled.opacity, closeTo(0.7, 1e-6));
    final dark = doc.styleOfId('sk');
    expect(dark.color, 0xFFAAAAAA);
    expect(dark.numberOf(Prop.borderTopColor).toInt(), 0x4D767676);
    expect(dark.opacity, closeTo(0.7, 1e-6));
    final button = doc.styleOfId('b');
    expect(button.color, 0x4D101010);
    expect(button.backgroundColor, 0x4DEFEFEF);
    expect(button.numberOf(Prop.borderTopColor).toInt(), 0x4D767676);
    final text = doc.styleOfId('t');
    expect(text.color, 0xFF545454);
    expect(text.backgroundColor, 0x4DEFEFEF);
    expect(doc.styleOfId('x').pxOf(Prop.paddingLeft), 2);
  });

  test('a box records which of its background, border and corners the '
      'page set, whatever value, apart from what the sheet gives it', () {
    final doc = StyledDocument(
      '<style>#r { border-radius: 0 } .b { background: #efefef }</style>'
      '<button id="u">x</button><button id="r">x</button>'
      '<button id="b" class="b">x</button>'
      '<button id="c" style="border-left-color: #767676">x</button>'
      '<table><tr><td id="h" bgcolor="red">x</td></tr></table>',
    );
    int bits(String id) =>
        doc.styleOfId(id).numberOf(Prop.authorDecoration).toInt();
    expect(bits('u'), 0);
    expect(bits('r'), AuthorDecoration.radius);
    expect(bits('b'), AuthorDecoration.background);
    expect(bits('c'), AuthorDecoration.border);
    expect(bits('h'), AuthorDecoration.background);
  });
}
