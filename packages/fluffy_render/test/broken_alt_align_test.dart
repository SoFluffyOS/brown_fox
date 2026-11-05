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
}
