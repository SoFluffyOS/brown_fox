import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an svg with a viewBox and no size fills its container', () {
    final doc = layoutHtml(
      '<div style="width:200px"><svg id="s" viewBox="0 0 10 5"></svg></div>',
      width: 400,
    );
    final box = doc.layout.borderBoxInDocument(doc.byId('s'));
    expect(box.width, 200);
    expect(box.height, 100);
  });

  test('an svg grid item takes the width of its grid area', () {
    final doc = layoutHtml(
      '<div style="display:grid;width:16px;height:16px"><svg id="s" viewBox="0 0 16 16"></svg></div>',
      width: 400,
    );
    final box = doc.layout.borderBoxInDocument(doc.byId('s'));
    expect(box.width, 16);
    expect(box.height, 16);
  });

  test('width and height attributes and a missing viewBox keep the defaults', () {
    final doc = layoutHtml(
      '<div style="width:500px"><svg id="a" width="24" height="12" viewBox="0 0 2 1"></svg>'
      '<svg id="b"></svg></div>',
      width: 600,
    );
    final sized = doc.layout.borderBoxInDocument(doc.byId('a'));
    expect(sized.width, 24);
    expect(sized.height, 12);
    final plain = doc.layout.borderBoxInDocument(doc.byId('b'));
    expect(plain.width, 300);
    expect(plain.height, 150);
  });
}
