import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flex row sized by its content counts each item as its flex base size
/// allows: no wider than its base when it cannot grow, no narrower when it
/// cannot shrink, and never below its minimum, as css-flexbox 9.9.3 and
/// Chrome measure it (probe t1165 a / i). Ahem letters are 10px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double width(String size, String items) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/10px Ahem}</style>'
      '<div id="f" style="display:flex;width:$size">$items</div>',
    );
    return doc.layout.borderBoxInDocument(doc.byId('f')).width;
  }

  test('an item that cannot grow gives at most its base size', () {
    // "XX XX XX" is 80 wide at most, 20 at least.
    expect(
      width(
        'max-content',
        '<div style="flex:0 0 50px">XX XX XX</div><div>XXX</div>',
      ),
      50 + 30,
    );
    expect(
      width(
        'max-content',
        '<div style="flex:0 1 50px;margin:0 5px">XX XX XX</div><div>XXX</div>',
      ),
      60 + 30,
    );
  });

  test('but no less than its automatic minimum', () {
    // "XXXX XX" cannot be narrower than 40 unless its minimum is 0.
    expect(
      width(
        'max-content',
        '<div style="flex:0 0 20px">XXXX XX</div><div>XXX</div>',
      ),
      40 + 30,
    );
    expect(
      width(
        'max-content',
        '<div style="flex:0 0 20px;min-width:0">XXXX XX</div><div>XXX</div>',
      ),
      20 + 30,
    );
  });

  test('a content keyword as max or min width still bounds it', () {
    // A label of flex: 1 0 6ch kept to its text by max-width: max-content,
    // as in lego.com's navigation buttons.
    expect(
      width(
        'max-content',
        '<div style="flex:1 0 60px;max-width:max-content">XX</div>'
            '<div>XXX</div>',
      ),
      20 + 30,
    );
    expect(
      width(
        'max-content',
        '<div style="flex:0 0 20px;min-width:max-content">XX XX</div>'
            '<div>XXX</div>',
      ),
      50 + 30,
    );
  });

  test('an item that cannot shrink gives at least its base size', () {
    expect(
      width(
        'min-content',
        '<div style="flex:1 0 60px">X</div><div>XX XX</div>',
      ),
      60 + 20,
    );
  });

  test('an item that can grow and shrink gives its content', () {
    expect(
      width(
        'max-content',
        '<div style="flex:1 1 50px">XX XX XX</div><div>XXX</div>',
      ),
      80 + 30,
    );
  });
}
