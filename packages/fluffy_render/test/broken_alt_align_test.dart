import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Broken extends ReplacedSizes {
  const _Broken();

  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, shown as its alt text, is aligned in its
// line by vertical-align as any inline block is: with text-top its top
// stands at the top of the parent's text, with text-bottom its bottom at
// the bottom of it, as in Chrome.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Rect box(String align) {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Broken(),
    );
    document.loadString(
      '<!doctype html><body style="margin:0;font:10px/40px Ahem">'
      '<div>x <img id="i" alt="ab cd" src="x" '
      'style="vertical-align:$align;line-height:12px"> y</div>',
    );
    document.pump(300, 200);
    final layout = document.layout;
    return layout.borderBoxInDocument(document.byId('i'));
  }

  test('text-top puts its top at the top of the text', () {
    // The line is 40px tall and the text 10px, so the text stands from 15px
    // to 25px down; the picture, 16px tall, fits in the line either way.
    expect(box('text-top').top, 15);
  });

  test('text-bottom puts its bottom at the bottom of the text', () {
    expect(box('text-bottom').bottom, 25);
  });

  test('a cell aligned to its middle does not lower it in its line', () {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Broken(),
    );
    document.loadString(
      '<!doctype html><body style="margin:0;font:14px/1.2 Ahem">'
      '<table><tr><td id="c" style="vertical-align:middle">'
      '<img id="i" alt="ab-cd" src="x"></td></tr></table>',
    );
    document.pump(300, 200);
    final layout = document.layout;
    final cell = layout.borderBoxInDocument(document.byId('c'));
    final image = layout.borderBoxInDocument(document.byId('i'));
    // One line as tall as the picture, inside the cell's 1px padding.
    expect(image.top - cell.top, 1);
    expect(cell.height, image.height + 2);
  });

  test('its text wraps around the icon as Chrome floats it', () {
    Rect box(String lineHeight, String alt) {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        replacedSizes: const _Broken(),
      );
      document.loadString(
        '<!doctype html><body style="margin:0;font:10px/$lineHeight Ahem">'
        '<img id="i" alt="$alt" src="x" width="50" style="display:block">',
      );
      document.pump(300, 200);
      return document.layout.borderBoxInDocument(document.byId('i'));
    }

    // Lines of 12px: the second starts above the icon's bottom, so it too
    // has only the room beside it.
    expect(box('12px', 'ab cd').height, 24);
    // A word too wide for the room beside the icon starts below it.
    expect(box('12px', 'abcd').height, 28);
    // A line starting below the icon has the whole width.
    expect(box('20px', 'abc abcd').height, 40);
  });

  test('its lines are counted in a centred block too', () {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Broken(),
    );
    document.loadString(
      '<!doctype html><body style="margin:0;font:10px/24px Ahem">'
      '<div style="width:100px;text-align:center">'
      '<img id="i" alt="aa bb cc dd ee ff gg hh ii jj kk" src="x"></div>',
    );
    document.pump(300, 200);
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.height, 96);
  });

  test('it stands on the baseline of its last line', () {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: const _Broken(),
    );
    document.loadString(
      '<!doctype html><body style="margin:0;font:10px/24px Ahem">'
      '<div style="width:100px"><a id="s" href="#">'
      '<img id="i" alt="aa bb cc dd ee ff gg hh ii jj kk" src="x"></a></div>',
    );
    document.pump(300, 200);
    final layout = document.layout;
    final image = layout.borderBoxInDocument(document.byId('i'));
    final link = ClientRects(layout).of(document.byId('s')).first;
    // Four lines of 24px: the last baseline 72 + 7 + 8 down, and the
    // link's text 8 above it, where Chrome puts a link around such a
    // picture.
    expect(image.top, 0);
    expect(link.top, 79);
  });
}
