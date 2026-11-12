import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a box sized by `min-content` or `max-content` gives a box sized by
/// what it holds: that width of its content, through `width`, `min-width`
/// and `max-width` alike, as Chrome has it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Two words of 10px letters: 20px at the narrowest, 50px on one line.
  double widthAround(String child, {String outer = 'float:left'}) {
    final page = layoutHtml(
      '<div style="font:10px/10px x"><div id=o style="$outer">'
      '<div style="$child">ab cd</div></div></div>',
    );
    return page.boxOf('o').width;
  }

  test('width: min-content gives its min-content width', () {
    expect(widthAround('width:min-content'), 20);
    expect(widthAround('width:min-content', outer: 'display:inline-block'), 20);
    expect(widthAround('width:min-content', outer: 'position:absolute'), 20);
    expect(widthAround('width:max-content'), 50);
  });

  test('padding and border count, whatever the box-sizing', () {
    expect(
      widthAround('width:min-content;padding:0 5px;box-sizing:border-box'),
      30,
    );
    expect(widthAround('width:min-content;border:2px solid'), 24);
  });

  test('max-width: min-content caps and min-width: max-content floors', () {
    expect(widthAround('max-width:min-content'), 20);
    expect(widthAround('width:10px;min-width:max-content'), 50);
    expect(widthAround('max-width:30px;min-width:max-content'), 50);
  });

  test('a flex item and a grid item give it too', () {
    final flex = layoutHtml(
      '<div style="font:10px/10px x;display:flex"><div id=o>'
      '<div style="width:min-content">ab cd</div></div></div>',
    );
    expect(flex.boxOf('o').width, 20);
    final grid = layoutHtml(
      '<div style="font:10px/10px x;display:grid;'
      'grid-template-columns:auto 1fr"><div id=o>'
      '<div style="width:min-content">ab cd</div></div><div>x</div></div>',
    );
    expect(grid.boxOf('o').width, 20);
  });
}
