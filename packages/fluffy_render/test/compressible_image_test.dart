import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an image as wide as its cell does not stretch a 1fr track', () {
    final doc = layoutHtml(
      '<div style="display:grid;grid-template-columns:1fr 1fr;width:200px">'
      '<img src="a.png" id="a" style="width:100%" width="500" height="10">'
      '<img src="b.png" id="b" style="max-width:100%" width="500" height="10">'
      '</div>',
    );
    expect([doc.boxOf('a').width, doc.boxOf('b').width], [100, 100]);
  });
}
