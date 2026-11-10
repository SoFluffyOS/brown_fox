import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `border-inline-width`, `border-inline-style`, `border-inline-color` and
// their `border-block` kin set both sides of their axis, one value for
// both or one for each, as Chrome reads them; they were dropped, so a box
// they gave borders had none (tailwind's `border-x`, which writes
// `border-inline-style: var(--tw-border-style); border-inline-width: 1px`,
// left its footer columns 2px wide of Chrome's).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the inline and block border shorthands set their sides', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="width:200px;border-inline-style:solid;'
      'border-inline-width:1px 3px"><div id="a" style="height:10px"></div>'
      '</div>'
      '<div style="width:200px;--s:solid;border-inline-style:var(--s);'
      'border-inline-width:2px"><div id="b" style="height:10px"></div></div>'
      '<div id="c" style="width:200px;border-block-style:solid;'
      'border-block-width:4px 6px;border-block-color:red">'
      '<div id="d" style="height:10px"></div></div>'
      '<div dir="rtl" style="width:200px;border-inline-style:solid;'
      'border-inline-width:1px 3px"><div id="e" style="height:10px"></div>'
      '</div>',
    );
    expect([doc.boxOf('a').x, doc.boxOf('a').width], [1, 200]);
    expect([doc.boxOf('b').x, doc.boxOf('b').width], [2, 200]);
    expect(doc.boxOf('c').height, 4 + 10 + 6);
    expect(doc.boxOf('d').y - doc.boxOf('c').y, 4);
    // Read from the right, the start side is the right one.
    expect(doc.boxOf('e').x, 3);
  });
}
