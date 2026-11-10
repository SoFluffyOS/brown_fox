import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An item of a column whose own height is indefinite is laid out at the
// height flexing gives it, but that height is no basis for percentages:
// a `height: 100%` inside it counts as auto, as Chrome lays it out
// (css-flexbox 9.8). Here the row item of such a column took its 100px
// as definite: the `h-full` box in it was cut to 100px and the 40px bar at
// its top shrank to nothing (react's code sandboxes, 40px short).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a percentage height in an item of an indefinite column is auto', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;width:600px">'
      '<div style="display:flex;flex-direction:column">'
      '<div id="row" style="display:flex;flex-grow:1;align-items:center">'
      '<div id="full" style="margin:-20px;height:100%;display:flex;'
      'flex-direction:column;flex-grow:1">'
      '<div id="bar" style="height:40px"></div>'
      '<div style="height:100px"></div></div></div></div>'
      '<div style="display:flex;flex-direction:column;height:300px">'
      '<div style="flex-grow:1"><div id="sized" style="height:100%"></div>'
      '</div></div>',
    );
    // As tall as what it holds, its margins pulling the row in to 100.
    expect(doc.boxOf('full').height, 140);
    expect(doc.boxOf('bar').height, 40);
    expect(doc.boxOf('row').height, 100);
    // In a column of a definite height the flexed height is definite.
    expect(doc.boxOf('sized').height, 300);
  });
}
