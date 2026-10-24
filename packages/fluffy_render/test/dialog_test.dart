import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a dialog without open takes no room and shows nothing', () {
    final doc = layoutHtml(
      '<dialog id="d"><p>hidden</p></dialog><div id="a" style="height:10px">'
      '</div>',
    );
    expect(doc.rect('d')[3], 0);
    expect(doc.rect('a')[1], 0);
  });

  test('an open dialog is a bordered box out of the flow', () {
    final doc = layoutHtml(
      '<div id="a" style="height:10px"></div><dialog open id="d">'
      '<span style="display:inline-block;width:100px;height:20px"></span>'
      '</dialog><div id="b" style="height:10px"></div>',
    );
    expect(doc.rect('b')[1], 10);
    final width = doc.rect('d')[2];
    expect(width, greaterThan(100));
    expect(doc.rect('d')[0], closeTo((400 - width) / 2, 0.5));
  });
}
