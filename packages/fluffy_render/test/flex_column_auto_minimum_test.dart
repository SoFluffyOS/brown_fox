import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A column flex item's automatic minimum height is the smaller of its set
/// height and its content's height, as Chrome takes it, so an item with a
/// set height shrinks down to its content.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a set height shrinks to the content', () {
    final page = layoutHtml(
      '<div style="display:flex;flex-direction:column;height:100px">'
      '<div id="a" style="height:200px"><div style="height:80px"></div></div>'
      '<div id="b" style="height:200px"><div style="height:10px"></div></div>'
      '</div>',
    );
    // 300 to take back, shared evenly, would leave each 50: a stops at its
    // content and b takes the rest.
    expect(page.boxOf('a').height, 80);
    expect(page.boxOf('b').height, 20);
  });

  test('content taller than the set height keeps the set height', () {
    final page = layoutHtml(
      '<div style="display:flex;flex-direction:column;height:100px">'
      '<div id="a" style="height:80px;padding-top:10px">'
      '<div style="height:300px"></div></div>'
      '<div id="b" style="height:80px"></div>'
      '</div>',
    );
    expect(page.boxOf('a').height, 90);
    expect(page.boxOf('b').height, 10);
  });

  test('a row container set to a height shrinks to its items', () {
    final page = layoutHtml(
      '<div style="display:flex;flex-direction:column;height:100px">'
      '<div id="a" style="height:150px;display:flex">'
      '<div style="height:20px;width:10px"></div></div>'
      '<div id="b" style="height:150px"></div>'
      '</div>',
    );
    expect(page.boxOf('a').height, 50);
    expect(page.boxOf('b').height, 50);
  });

  test('a stretched row item counts its content', () {
    final page = layoutHtml(
      '<div style="display:flex;flex-direction:column;height:100px">'
      '<div id="a" style="height:150px;display:flex">'
      '<div style="width:10px"><div style="height:70px"></div></div></div>'
      '<div id="b" style="height:150px"></div>'
      '</div>',
    );
    expect(page.boxOf('a').height, 70);
    expect(page.boxOf('b').height, 30);
  });
}
