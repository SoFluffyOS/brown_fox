import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The height an aspect-ratio gives a flex or grid container is definite:
/// its items grow into it, as Chrome lays out Basecamp's kanban card.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a flex column grows its item into the height of its ratio', () {
    final page = layoutHtml(
      '<div style="width:100px"><div style="display:flex;'
      'flex-direction:column;aspect-ratio:1;min-height:0">'
      '<div style="height:20px"></div><div id="g" style="flex:1">x</div>'
      '</div></div>',
    );
    expect(page.boxOf('g').height, 80);
  });

  test('a grid stretches its row into the height of its ratio', () {
    final page = layoutHtml(
      '<div style="width:100px"><div style="display:grid;aspect-ratio:2">'
      '<div id="g">x</div></div></div>',
    );
    expect(page.boxOf('g').height, 50);
  });

  test('an inline-flex row of set height is as wide as the picture its '
      'height gives through its ratio', () {
    final page = layoutHtml(
      '<a id="a" style="display:inline-flex;height:30px"><svg id="s" '
      'style="height:100%;width:auto" width="28" height="28" '
      'viewBox="0 0 28 28"></svg></a>',
    );
    expect(page.boxOf('s').width, 30);
    expect(page.boxOf('a').width, 30);
  });

  test('the width a picture takes from the height of its flex row is kept '
      'within its max-width', () {
    final page = layoutHtml(
      '<a id="a" style="display:flex;width:fit-content;height:16px">'
      '<svg style="height:16px;width:auto;max-width:16px" width="209" '
      'height="94" viewBox="0 0 209 94"></svg></a>',
    );
    expect(page.boxOf('a').width, 16);
  });
}
