import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A float after the last text of a line that fits beside it narrows that
// line by its margin box: a float of auto width is as wide as its
// max-content border box, padding and border already in it. Counted
// again, a float with padding took its padding twice from the line, and a
// centred line stood half of it off (troyhunt.com's floating Subscribe
// bar, its close button padded 10.4px: 5.2px left of Chrome's).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a padded float after the text narrows its line once', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:200px;text-align:center"><a id="a">xxxx</a>'
      '<div id="c" style="float:right;padding-right:10px">x</div></div>'
      '<div style="width:200px;text-align:center"><a id="b">xxxx</a>'
      '<div style="float:right;padding-right:10px;box-sizing:border-box">x'
      '</div></div>',
    );
    final rects = ClientRects(doc.layout);
    expect(rects.of(doc.byId('a')).single.left, closeTo(70, 0.01));
    expect(rects.of(doc.byId('b')).single.left, closeTo(70, 0.01));
    expect(doc.rect('c'), [180, 0, 20, 10]);
  });
}
