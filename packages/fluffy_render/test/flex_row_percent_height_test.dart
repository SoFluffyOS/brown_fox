import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// In a row flex container whose height is not definite, a min-height that
// makes it taller included, an item's percentage height has nothing to be
// a percentage of: the item is as tall as its content, as Chrome sizes it,
// and is not stretched, its height not being auto.
void main() {
  const css = '''
.c { display: flex; width: 300px; padding: 24px; border: 1px solid;
     box-sizing: border-box }
.k { height: 40px }
''';

  double heightOf(String container, String item) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div class="c" style="$container">'
      '<div id="i" style="$item"><div class="k"></div><div class="k"></div>'
      '</div></div>',
      css: css,
    );
    return doc.boxOf('i').height;
  }

  test('a percentage height in a row only a min-height makes taller', () {
    expect(heightOf('min-height:240px', 'height:100%'), 80);
  });

  test('an auto height in that row is stretched', () {
    expect(heightOf('min-height:240px', ''), 190);
  });

  test('a percentage height in a row of a set height is a length', () {
    expect(heightOf('height:240px', 'height:50%'), 95);
  });
}
