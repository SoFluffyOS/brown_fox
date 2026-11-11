import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome's old flexible box, `display: -webkit-box`, packs its boxes by
// `-webkit-box-pack`, aligns them by `-webkit-box-align`, reverses them by
// `-webkit-box-direction`, grows and shrinks each by its
// `-webkit-box-flex` and orders them by `-webkit-box-ordinal-group`, the
// first group the one its text and the boxes that set none stand in, as
// Chrome lays it out; a `display: flex` box reads none of them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the old flexible box reads its own properties', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="display:-webkit-box;width:300px;height:40px;'
      '-webkit-box-pack:center;-webkit-box-align:center">'
      '<div id="a" style="width:50px;height:10px"></div>'
      '<div style="width:50px;height:20px"></div></div>'
      '<div style="display:-webkit-box;width:300px">'
      '<div id="b" style="width:50px;height:10px;-webkit-box-flex:2"></div>'
      '<div id="c" style="width:50px;height:10px;-webkit-box-flex:1">'
      '</div><div id="d" style="width:50px;height:10px;'
      '-webkit-box-ordinal-group:0"></div></div>'
      '<div style="display:-webkit-box;width:300px;'
      '-webkit-box-direction:reverse;-webkit-box-pack:justify">'
      '<div id="e" style="width:50px;height:10px"></div>'
      '<div id="f" style="width:60px;height:10px"></div></div>'
      '<div style="display:flex;width:300px;-webkit-box-pack:center">'
      '<div id="g" style="width:50px;height:10px"></div></div>'
      '<div style="display:-webkit-box;width:300px;font:10px/10px Ahem">'
      '<b id="h" style="display:block">c</b>ab</div>'
      '</body>',
    );
    expect(doc.boxOf('a').x, 100);
    expect(doc.boxOf('a').y, 15);
    expect(doc.boxOf('d').x, 0);
    expect(doc.boxOf('b').x, closeTo(50, 0.5));
    expect(doc.boxOf('b').width, closeTo(150, 0.5));
    expect(doc.boxOf('c').width, closeTo(100, 0.5));
    expect(doc.boxOf('e').x, 250);
    expect(doc.boxOf('f').x, 0);
    expect(doc.boxOf('g').x, 0);
    // Text runs into an anonymous box in the first group, as the boxes
    // that set none stand.
    expect(doc.boxOf('h').x, 0);
  });
}
