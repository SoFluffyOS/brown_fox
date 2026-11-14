import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A column flex container that wraps within a set height and is sized by
/// its content is as wide as the lines its items break into, side by side,
/// whatever sets the items' heights: they are laid out at their max-content
/// widths to know them, as Chrome measures them (probes t1165 g / p, t1185,
/// t1186 a..d). Ahem letters are 10px wide and 10px tall.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double width(String style, String items) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/10px Ahem}</style>'
      '<div id="f" style="display:flex;flex-direction:column;flex-wrap:wrap;'
      'width:max-content;$style">$items</div>',
    );
    return doc.layout.borderBoxInDocument(doc.byId('f')).width;
  }

  const items = '<div>XX</div><div>XXX</div><div>XXXXX</div><div>X</div>';

  test('items of auto height break into lines of the height', () {
    // XX and XXX in one line, XXXXX and X in the next.
    expect(width('height:20px', items), 30 + 50);
    expect(width('height:20px;column-gap:10px', items), 30 + 10 + 50);
    expect(width('height:40px', items), 50);
  });

  test('a text run, padding, margins and max-height count too', () {
    // The run XXXX and XX, then X.
    expect(width('height:20px', 'XXXX<div>XX</div><div>X</div>'), 40 + 10);
    // 14 tall, then 13 and 10 within 25.
    expect(
      width(
        'max-height:25px',
        '<div style="padding:2px">XX</div>'
            '<div style="margin-top:3px">XXX</div><div>XXXXX</div>',
      ),
      24 + 50,
    );
  });

  test('a text run is as wide as its text in its line', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/10px Ahem}</style>'
      '<div style="display:flex;flex-direction:column;flex-wrap:wrap;'
      'width:max-content;height:20px">XXXX<div id="a">XX</div>'
      '<div id="b">X</div></div>',
    );
    expect(doc.rect('a'), [0, 10, 40, 10]);
    expect(doc.rect('b'), [40, 0, 10, 10]);
  });
}
