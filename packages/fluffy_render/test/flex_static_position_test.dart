import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolutely positioned child of a flex container without insets stands
// where it would as the container's only item, aligned as one; the offsets
// are headless Chrome 155's from the border box of the container. The logo
// of uni-heidelberg.de is centred in its header this way.
void main() {
  const css =
      '.c { display: flex; width: 200px; height: 100px; position: relative; '
      'padding: 10px; border: 3px solid } '
      '.a { position: absolute; width: 20px; height: 40px }';

  (double, double) offset(String container, String child) {
    final doc = layoutHtml(
      '<div class="c" id="c" style="$container">'
      '<div class="a" id="a" style="$child"></div></div>',
      css: css,
    );
    final parent = doc.boxOf('c');
    final box = doc.boxOf('a');
    return (box.x - parent.x, box.y - parent.y);
  }

  test('without alignment it stands at the start of the content box', () {
    expect(offset('', ''), (13, 13));
  });

  test('justify-content and align-items centre it', () {
    expect(
      offset('align-items: center; justify-content: center', ''),
      (103, 43),
    );
  });

  test('a column puts the main axis down the page', () {
    expect(
      offset(
        'flex-direction: column; justify-content: flex-end; '
            'align-items: flex-end',
        '',
      ),
      (193, 73),
    );
  });

  test('align-self wins over align-items', () {
    expect(offset('align-items: center', 'align-self: flex-start'), (13, 13));
  });

  test('a set inset places that side, the other stays aligned', () {
    expect(offset('align-items: center', 'right: 0'), (203, 43));
  });

  test('a reversed row starts at the right, margins kept', () {
    expect(offset('flex-direction: row-reverse', 'margin: 5px'), (188, 18));
  });

  test('distributed space aligns as for a single item', () {
    expect(
      offset('justify-content: space-between; align-items: end', ''),
      (13, 73),
    );
    expect(
      offset('justify-content: space-around; align-items: baseline', ''),
      (103, 13),
    );
  });
}
