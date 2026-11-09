import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The item of a column flex container with a definite height takes a
// percentage height of that height, as Chrome sizes it: next.js's cards
// are `display: flex; flex-direction: column` links 240px tall whose inner
// `height: 100%` column spreads its logo and text to the ends.
void main() {
  const css = '''
.c { display: flex; flex-direction: column; width: 300px; padding: 24px;
     border: 1px solid; gap: 32px; box-sizing: border-box }
.i { height: 100%; display: flex; flex-direction: column;
     justify-content: space-between }
.k { height: 40px }
''';

  double heightOf(String html, String id) {
    final doc = layoutHtml('<!DOCTYPE html>$html', css: css);
    return doc.boxOf(id).height;
  }

  test('a column with a set height', () {
    expect(
      heightOf(
        '<div class="c" style="height:240px"><div class="i" id="i">'
            '<div class="k"></div><div class="k"></div></div></div>',
        'i',
      ),
      190,
    );
  });

  test('a column stretched in a grid row of a set height', () {
    expect(
      heightOf(
        '<div style="display:grid;grid-template-rows:240px">'
            '<div class="c"><div class="i" id="i"><div class="k"></div>'
            '<div class="k"></div></div></div></div>',
        'i',
      ),
      190,
    );
  });

  test('a column only a min-height stretches keeps the content height', () {
    expect(
      heightOf(
        '<div class="c" style="min-height:240px"><div class="i" '
            'id="i"><div class="k"></div><div class="k"></div></div></div>',
        'i',
      ),
      80,
    );
  });
}
