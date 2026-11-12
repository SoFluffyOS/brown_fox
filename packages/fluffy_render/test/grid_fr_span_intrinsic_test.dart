import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Items spanning flexible tracks size a grid with no definite size: the
/// fr is as big as each of them needs, and under a max-content constraint
/// they grow the flexible tracks with an intrinsic minimum first, as
/// Chrome sizes them (checked with tool/geometry.sh, probe page t842).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String wrap(String id, String columns, String items, {String? size}) =>
      '<div style="width:${size ?? 'max-content'}"><div id="$id" '
      'style="display:grid;grid-template-columns:$columns">$items</div></div>';

  test('a max-content grid holds an item spanning fr tracks', () {
    final page = layoutHtml(
      wrap(
            'a',
            'repeat(2,minmax(50px,1fr));gap:4px',
            '<div id="a1"></div><div></div>'
                '<div style="grid-column:span 2;width:150px"></div>',
          ) +
          wrap(
            'k',
            'auto 1fr',
            '<div style="width:40px"></div>'
                '<div style="grid-column:span 2;width:150px"></div>',
          ) +
          wrap(
            'h',
            '1fr 1fr 1fr',
            '<div style="grid-column:1/3;width:120px"></div>'
                '<div id="h2" style="grid-column:2/4;width:200px"></div>',
          ),
    );
    expect(page.boxOf('a').width, 150);
    expect(page.boxOf('a1').width, 73);
    expect(page.boxOf('k').width, 150);
    expect(page.boxOf('h').width, 300);
    expect(page.boxOf('h2').x, 100);
  });

  test('flexible tracks with an auto minimum grow first, by flex', () {
    final page = layoutHtml(
      wrap(
            'e',
            '1fr minmax(0,1fr)',
            '<div style="grid-column:span 2;width:120px"></div>',
          ) +
          wrap(
            'j',
            '1fr 3fr',
            '<div style="grid-column:span 2;width:100px"></div>'
                '<div style="width:40px"></div>',
          ) +
          wrap(
            'i',
            'minmax(100px,1fr) 1fr',
            '<div style="width:10px"></div><div style="width:30px"></div>',
          ) +
          wrap(
            'l',
            '1fr 1fr',
            '<div style="grid-column:span 2;min-width:80px"></div>',
            size: 'min-content',
          ),
    );
    expect(page.boxOf('e').width, 240);
    expect(page.boxOf('j').width, 160);
    expect(page.boxOf('i').width, 200);
    expect(page.boxOf('l').width, 80);
  });

  test('auto-height rows hold an item spanning fr rows', () {
    final page = layoutHtml(
      '<div id="b" style="display:grid;width:200px;'
      'grid-template-rows:1fr 1fr"><div style="grid-row:span 2;'
      'height:100px"></div></div>'
      '<div id="d" style="display:grid;width:200px;'
      'grid-template-rows:20px 1fr;row-gap:10px"><div style="grid-row:'
      'span 2;height:100px"></div></div>'
      '<div id="c" style="display:grid;width:200px;'
      'grid-template-rows:1fr 3fr;grid-template-columns:1fr 1fr">'
      '<div style="grid-row:span 2;height:100px"></div>'
      '<div style="height:40px"></div></div>',
    );
    expect(page.boxOf('b').height, 100);
    expect(page.boxOf('d').height, 100);
    expect(page.boxOf('c').height, 160);
  });
}
