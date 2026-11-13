import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A scroller reading from the right scrolls left as far as anything it
/// holds reaches left of it, however deep, unless a box in between clips
/// it, as in Chrome (probe t993). The scroller is 100x60; Ahem letters are
/// 10px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// How far left the rtl scroller holding [content] scrolls.
  double reach(String content) {
    final page = layoutHtml(
      '<div id="s" dir="rtl" style="width:100px;height:60px;overflow:auto;'
      'font:10px/10px Ahem">$content</div>',
      css: 'body { margin: 0 }',
    );
    return page.layout.scrollRange(page.byId('s')).left;
  }

  test('a grandchild wider than its parent', () {
    expect(
      reach(
        '<div style="width:80px;height:20px"><div style="width:250px;'
        'height:10px"></div></div>',
      ),
      -150,
    );
    expect(
      reach(
        '<div style="width:80px"><div><div style="width:180px;height:10px">'
        '</div></div></div>',
      ),
      -80,
    );
  });

  test('a box placed against a child, and a child line', () {
    expect(
      reach(
        '<div style="position:relative;width:80px;height:20px"><div '
        'style="position:absolute;left:-150px;width:20px;height:10px">'
        '</div></div>',
      ),
      -130,
    );
    expect(
      reach(
        '<div style="width:80px;height:20px;white-space:nowrap">'
        'XXXXXXXXXXXXXXX</div>',
      ),
      -50,
    );
  });

  test('a child that clips keeps what it holds', () {
    expect(
      reach(
        '<div style="width:80px;height:20px;overflow:hidden"><div '
        'style="width:250px;height:10px"></div></div>',
      ),
      0,
    );
  });
}
