import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The max-content width of a column flex container that wraps in a fixed
/// height is that of its lines side by side, as Chrome sizes it (checked
/// with tool/geometry.sh, probe page t845).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String wrap(String id, String style, String items) =>
      '<div><div style="display:inline-flex"><div id="$id" style="'
      'display:flex;flex-direction:column;flex-wrap:wrap;$style">$items'
      '</div></div></div>';

  String box(int height, int width, [String more = '']) =>
      '<div style="height:${height}px;width:${width}px;$more"></div>';

  test('lines of fixed-height items sit side by side', () {
    final page = layoutHtml(
      wrap('a', 'height:60px', box(40, 50) + box(40, 70)) +
          wrap('b', 'height:100px', box(40, 50) + box(40, 70) + box(40, 30)) +
          wrap(
            'c',
            'height:60px;gap:10px',
            box(30, 50) + box(20, 70) + box(30, 30),
          ) +
          wrap('i', 'height:60px;column-gap:7px', box(40, 50) + box(40, 70)),
    );
    expect(page.boxOf('a').width, 120);
    expect(page.boxOf('b').width, 100);
    expect(page.boxOf('c').width, 110);
    expect(page.boxOf('i').width, 127);
  });

  test('margins, a flex basis and a max-height', () {
    const basis = '<div style="flex-basis:40px;width:70px"></div>';
    final page = layoutHtml(
      '${wrap('f', 'height:60px', '${box(40, 50, 'margin:5px')}$basis')}'
      '${wrap('h', 'max-height:60px', box(40, 50) + box(40, 70))}'
      '<div style="width:min-content"><div id="e" style="display:flex;'
      'flex-direction:column;flex-wrap:wrap;height:60px">'
      '${box(40, 50)}${box(40, 70)}</div></div>',
    );
    expect(page.boxOf('f').width, 130);
    expect(page.boxOf('h').width, 120);
    expect(page.boxOf('e').width, 70);
  });
}
