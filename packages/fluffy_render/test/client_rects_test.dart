import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

List<double> _ltwh(ui.Rect rect) => [
  for (final value in [rect.left, rect.top, rect.width, rect.height])
    (value * 100).roundToDouble() / 100,
];

List<double>? _offset(ClientRects rects, int node) =>
    switch (rects.offsetBox(node)) {
      final box? => _ltwh(box),
      null => null,
    };

List<List<double>> _all(List<ui.Rect> rects) => [
  for (final rect in rects) _ltwh(rect),
];

/// Ahem glyphs are one em wide with an ascent of 0.8 em and a descent of
/// 0.2 em, so at 10px a line of text is 10px tall and each letter 10px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const box = 'width:100px;font:10px/10px Ahem';

  test('an inline box has a rect per line, with padding and border at its '
      'ends', () {
    final doc = layoutHtml(
      '<div style="$box"><span id="s" style="padding:0 2px;'
      'border:1px solid">aaaa bbbb cccc</span></div>',
    );
    final rects = ClientRects(doc.layout).of(doc.byId('s'));
    expect(_all(rects), [
      [0, -1, 93, 12],
      [0, 9, 43, 12],
    ]);
  });

  group('an inline element that holds nothing in a block with no line', () {
    // Chrome puts its point where an empty line of the block would start
    // (tool/line_probe.sh, pages emptyspan and buttons).
    List<List<double>> rectsOf(String html, String id) {
      final doc = layoutHtml(html);
      return _all(ClientRects(doc.layout).of(doc.byId(id)));
    }

    test('stands on the content edge of the block, not its border edge', () {
      expect(
        rectsOf(
          '<div style="width:100px;padding:6px 10px;border:2px solid">'
              '<span id="s"></span></div>',
          's',
        ),
        [
          [12, 8, 0, 0],
        ],
      );
    });

    test('follows the alignment of the block', () {
      expect(
        rectsOf(
          '<div style="width:100px;padding:6px 10px;border:2px solid;'
              'text-align:center"><span id="s"></span></div>',
          's',
        ),
        [
          [62, 8, 0, 0],
        ],
      );
      expect(
        rectsOf(
          '<div style="width:100px;padding:6px 10px;border:2px solid;'
              'text-align:right;height:50px"><span id="s"></span></div>',
          's',
        ),
        [
          [112, 8, 0, 0],
        ],
      );
    });

    test('so do empty boxes inside each other', () {
      expect(
        rectsOf(
          '<div style="padding:6px 10px"><b id="a"><i id="s"></i></b></div>',
          's',
        ),
        [
          [10, 6, 0, 0],
        ],
      );
    });

    test('in a button, stands on its content edge', () {
      expect(
        rectsOf(
          '<button style="font:10px/10px Ahem;padding:6px 10px">'
              '<span id="s"></span></button>',
          's',
        ),
        [
          [12, 8, 0, 0],
        ],
      );
    });

    test('in a button of set size, is centred in it as its content is', () {
      expect(
        rectsOf(
          '<button style="font:10px/10px Ahem;padding:4px;border:3px solid;'
              'height:50px"><span id="s"></span></button>',
          's',
        ),
        [
          [7, 25, 0, 0],
        ],
      );
      expect(
        rectsOf(
          '<button style="font:10px/10px Ahem;padding:6px 10px;width:120px">'
              '<span id="s"></span></button>',
          's',
        ),
        [
          [60, 8, 0, 0],
        ],
      );
    });
  });

  test('a forced break ends a fragment with an empty one for the break', () {
    final doc = layoutHtml(
      '<div style="$box"><span id="s">aa<br>bbb</span></div>',
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('s'))), [
      [0, 0, 20, 10],
      [20, 0, 0, 10],
      [0, 10, 30, 10],
    ]);
  });

  test('an inline is as tall as its own font, whatever it holds', () {
    final doc = layoutHtml(
      '<div style="$box"><span id="s">a<img width="10" height="40">'
      '<b id="b" style="font-size:20px">b</b></span></div>',
    );
    final rects = ClientRects(doc.layout);
    final span = rects.of(doc.byId('s')).single;
    final big = rects.of(doc.byId('b')).single;
    expect(span.height, 10);
    expect(big.height, 20);
    // Both sit on the line's baseline.
    expect(span.top + 8, big.top + 16);
  });

  test('an empty inline keeps its padding where it stands', () {
    final doc = layoutHtml(
      '<div style="$box">aa<span id="s" style="padding:3px"></span></div>',
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('s'))), [
      [20, -3, 6, 16],
    ]);
  });

  test('a box that is not shown has no rects', () {
    final doc = layoutHtml(
      '<div style="$box"><span id="n" style="display:none">x</span>'
      '<span id="c" style="display:contents">y</span></div>',
    );
    final rects = ClientRects(doc.layout);
    expect(rects.of(doc.byId('n')), isEmpty);
    expect(rects.of(doc.byId('c')), isEmpty);
    expect(rects.offsetBox(doc.byId('n')), isNull);
  });

  test('transforms of the element and its ancestors apply', () {
    final doc = layoutHtml(
      '<div style="$box;transform:translate(5px,7px) scale(2);'
      'transform-origin:0 0"><span id="s">aa</span></div>',
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('s'))), [
      [5, 7, 40, 20],
    ]);
    expect(_ltwh(rects.untransformed(doc.byId('s')).single), [0, 0, 20, 10]);
  });

  test('offsets do not move with the scroll of the boxes holding them', () {
    final doc = layoutHtml(
      '<div id="p" style="position:relative;height:30px;overflow:auto;'
      'font:10px/10px Ahem"><div id="q" style="height:40px;overflow:auto">'
      '<div style="height:50px"></div><div id="d">x</div></div>'
      '<div style="height:200px"></div></div>',
    );
    doc.layout
      ..setScroll(doc.byId('p'), 0, 25)
      ..setScroll(doc.byId('q'), 0, 20);
    final rects = ClientRects(doc.layout);
    expect(rects.offsetParent(doc.byId('d')), doc.byId('p'));
    expect(rects.offsetBox(doc.byId('d'))?.top, 50);
  });

  test('offsets count from the padding edge of the offset parent', () {
    final doc = layoutHtml(
      '<div id="p" style="$box;position:relative;margin:4px;border:2px solid;'
      'padding:3px">a<span id="s">bb</span><div id="d">c</div></div>'
      '<table><tr><td id="c"><span id="t">x</span></td></tr></table>',
    );
    final rects = ClientRects(doc.layout);
    expect(rects.offsetParent(doc.byId('s')), doc.byId('p'));
    expect(_offset(rects, doc.byId('s')), [13, 3, 20, 10]);
    expect(_offset(rects, doc.byId('d')), [3, 13, 100, 10]);
    expect(rects.offsetParent(doc.byId('t')), doc.byId('c'));
    expect(rects.offsetParent(doc.byId('p')), doc.byTag('body'));
    // A body that is not positioned measures from the document.
    expect(_offset(rects, doc.byId('p')), [4, 4, 110, 30]);
  });

  test('client metrics are the padding box, and nothing for an inline', () {
    final doc = layoutHtml(
      '<div id="d" style="$box;border:2px solid;border-left-width:4px;'
      'padding:3px"><span id="s" style="border:1px solid">a</span></div>',
    );
    final rects = ClientRects(doc.layout);
    expect(_ltwh(rects.clientBox(doc.byId('d'))), [4, 2, 106, 16]);
    expect(rects.clientBox(doc.byId('s')), ui.Rect.zero);
  });

  test('a stretch of text has a box per line', () {
    final doc = layoutHtml('<div id="d" style="$box">aaaa bbbb cccc</div>');
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout);
    expect(_all(rects.textRects(text, 2, 12)), [
      [20, 0, 70, 10],
      [0, 10, 20, 10],
    ]);
    expect(_all(rects.textRects(text, 3, 3)), [
      [30, 0, 0, 10],
    ]);
  });

  test('the space ending a text node is in its rect, but not at a break', () {
    final doc = layoutHtml(
      '<div id="d" style="$box">aaaa <b id="b">bb</b> cc<i id="i"> dd </i>'
      'ee <u>ff</u></div>',
    );
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout);
    // Chrome counts the space before the bold text in the text before it.
    expect(_all(rects.textRects(text, 0, 5)), [
      [0, 0, 50, 10],
    ]);
    expect(_all(rects.of(doc.byId('b'))), [
      [50, 0, 20, 10],
    ]);
    // The space before "dd" hangs at the end of the line and is in no rect;
    // the one after it is in the text's, as is the one after "ee".
    final italic = doc.arena.firstChildIdx[doc.byId('i')];
    expect(_all(rects.textRects(italic, 0, 4)), [
      [0, 10, 30, 10],
    ]);
    final after = doc.arena.nextSiblingIdx[doc.byId('i')];
    expect(_all(rects.textRects(after, 0, 3)), [
      [30, 10, 30, 10],
    ]);
  });

  test('an inline element ending in a space has it in its box', () {
    final doc = layoutHtml(
      '<div style="$box">aa <b id="b">bb </b>cc<i id="i">dd </i>eeee</div>',
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('b'))), [
      [30, 0, 30, 10],
    ]);
    // The space at the end of the italic text falls at the break.
    expect(_all(rects.of(doc.byId('i'))), [
      [80, 0, 20, 10],
    ]);
  });

  test('a space hanging at the end of a line is in no rect of the text', () {
    final doc = layoutHtml(
      '<div id="d" style="$box">aaaaaaaa<b>bb</b> ccc</div>',
    );
    final run =
        doc.arena.nextSiblingIdx[doc.arena.firstChildIdx[doc.byId('d')]];
    final text = doc.arena.nextSiblingIdx[run];
    // The space after "bb" is at the end of the first line; Chrome lists
    // only the second.
    expect(_all(ClientRects(doc.layout).textRects(text, 0, 4)), [
      [0, 10, 30, 10],
    ]);
  });

  test('in quirks mode a break after nothing but pictures has no height, '
      'on the baseline', () {
    final doc = layoutHtml(
      '<html><body style="margin:0"><div style="$box">'
      '<img style="width:40px;height:45px"><br id="b1"><br id="b2">'
      'aa<br id="b3"></div></body></html>',
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('b1'))), [
      [40, 45, 0, 0],
    ]);
    expect(_all(rects.of(doc.byId('b2'))), [
      [0, 45, 0, 10],
    ]);
    expect(_all(rects.of(doc.byId('b3'))), [
      [20, 55, 0, 10],
    ]);
  });

  test('in quirks mode a break in a box with no text of its own before it '
      'has no height', () {
    final doc = layoutHtml(
      '<html><body style="margin:0"><div style="$box">'
      '<span><b>aa</b><br id="b1"></span><span>aa<br id="b2"></span>'
      'x<span><br id="b3"></span></div><div style="$box"><b>a</b>'
      '<div>b</div><br id="b4"></div></body></html>',
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('b1'))), [
      [20, 8, 0, 0],
    ]);
    expect(_all(rects.of(doc.byId('b2'))), [
      [20, 10, 0, 10],
    ]);
    expect(_all(rects.of(doc.byId('b3'))), [
      [10, 20, 0, 10],
    ]);
    // A block before it ends the line the bold text stood on.
    expect(_all(rects.of(doc.byId('b4'))).single[3], 10);
  });

  test('the break before a text is not in its rects', () {
    final doc = layoutHtml('<div id="d" style="$box">aa<br>bbb</div>');
    final text =
        doc.arena.nextSiblingIdx[doc.arena.nextSiblingIdx[doc
            .arena
            .firstChildIdx[doc.byId('d')]]];
    expect(_all(ClientRects(doc.layout).textRects(text, 0, 3)), [
      [0, 10, 30, 10],
    ]);
  });

  test('text in a font of no size stands where the text before it ends', () {
    final doc = layoutHtml(
      '<div style="$box">aa<span id="z" style="font-size:0">zz</span>bb'
      '<br><i id="i" style="font-size:0">y</i></div>',
    );
    final rects = ClientRects(doc.layout);
    // On the baseline, 8 below the top, with no height.
    expect(_all(rects.of(doc.byId('z'))), [
      [20, 8, 0, 0],
    ]);
    final text = doc.arena.firstChildIdx[doc.byId('z')];
    expect(_all(rects.textRects(text, 0, 2)), [
      [20, 8, 0, 0],
    ]);
    // Alone on its line it is at the start.
    expect(_all(rects.of(doc.byId('i'))), [
      [0, 18, 0, 0],
    ]);
  });

  test('a collapsed space is in the font of the text node that owns it', () {
    // Chrome's answers on the spaces probe page, in Ahem: a space is one em.
    final doc = layoutHtml(
      '<div style="$box"><span id="a" style="font-size:20px"> </span>b</div>'
      '<div style="$box">a<span id="c" style="font-size:20px"> </span>'
      '<span id="d" style="font-size:40px">d</span></div>'
      '<div style="$box">a<span id="e" style="font-size:20px"> </span> '
      'b</div>'
      '<div style="$box">a<span id="f" style="font-size:20px">f </span>g'
      '</div>'
      '<div style="$box;font-size:0">a<span id="h" style="font-size:10px"> '
      '</span>b</div>'
      '<div style="$box">a<span id="i" style="font-size:0"> </span>'
      '<span id="j" style="font-size:20px">j</span></div>',
    );
    final rects = ClientRects(doc.layout);
    // The space leads the line, so it takes no room.
    expect(_all(rects.of(doc.byId('a'))).single[2], 0);
    expect(_all(rects.of(doc.byId('c'))).single[0], 10);
    expect(_all(rects.of(doc.byId('c'))).single[2], 20);
    expect(_all(rects.of(doc.byId('d'))).single[0], 30);
    expect(_all(rects.of(doc.byId('e'))).single[0], 10);
    expect(_all(rects.of(doc.byId('e'))).single[2], 20);
    expect(_all(rects.of(doc.byId('f'))).single[2], 40);
    expect(_all(rects.of(doc.byId('h'))).single[2], 10);
    expect(_all(rects.of(doc.byId('i'))).single[2], 0);
    expect(_all(rects.of(doc.byId('j'))).single[0], 10);
  });

  test('a space hanging at the end of a preserved line is a rect of its '
      'own', () {
    // Chrome's answers on the prewrap probe page, in Ahem.
    const wrap = '$box;white-space:pre-wrap';
    final doc = layoutHtml(
      '<div id="a" style="$wrap">aaaaaaaa bbbb</div>'
      '<div id="b" style="$wrap">aaaaaaaaaa   bbbb</div>'
      '<div id="c" style="$wrap"><b id="cb">aaaaaaaa </b>bbbb</div>'
      '<div id="d" style="$wrap"><b id="db">aaaaaaaaaa   </b>bbbb</div>',
    );
    final rects = ClientRects(doc.layout);
    List<List<double>> textOf(String id) => _all(
      rects.textRects(
        doc.arena.firstChildIdx[doc.byId(id)],
        0,
        doc.arena.textOf(doc.arena.firstChildIdx[doc.byId(id)]).length,
      ),
    );
    List<List<double>> xw(List<List<double>> all) => [
      for (final rect in all) [rect[0], rect[2]],
    ];
    // The space fits, but the text goes on below, so it is apart.
    expect(xw(textOf('a')), [
      [0, 80],
      [80, 10],
      [0, 40],
    ]);
    // Three spaces past the end of the line.
    expect(xw(textOf('b')), [
      [0, 100],
      [100, 30],
      [0, 40],
    ]);
    // Where the text ends at the break and the space fits, it is in the
    // text's rect, and where it does not fit, it is apart.
    expect(xw(_all(rects.of(doc.byId('cb')))), [
      [0, 90],
    ]);
    expect(xw(_all(rects.of(doc.byId('db')))), [
      [0, 100],
      [100, 30],
    ]);
  });

  test('a row group spans its rows', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><table style="border-spacing:0">'
      '<tbody id="g"><tr id="a"><td style="$box;height:20px">x</td></tr>'
      '<tr id="b"><td style="$box;height:30px">y</td></tr></tbody></table>',
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('g'))), [
      [0, 0, 102, 54],
    ]);
  });

  test('preserved new lines before a text node stay out of its box', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><pre style="$box;margin:0">ab.\n\n\n'
      '<span id="s">cd</span></pre>',
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('s'))), [
      [0, 30, 20, 10],
    ]);
  });

  test('text with a slash before a letter keeps its full width', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><pre style="$box;margin:0">'
      '<a id="a">a/b/c</a>.</pre><p style="$box;margin:0">'
      '<a id="b">x/y/z</a>.</p>',
    );
    final rects = ClientRects(doc.layout);
    expect(_all(rects.of(doc.byId('a'))), [
      [0, 0, 50, 10],
    ]);
    expect(_all(rects.of(doc.byId('b'))), [
      [0, 10, 50, 10],
    ]);
  });

  test('an inline holding only a block has the box Chrome wraps it in, '
      'as wide as the content around, between two empty pieces', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><div style="padding:20px">'
      '<a id="a"><div style="$box;height:28px"></div></a></div>',
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('a'))), [
      [20, 20, 0, 0],
      [20, 20, 360, 28],
      [20, 48, 0, 0],
    ]);
  });

  test('an inline holding only blocks after text has its empty start piece '
      'at the end of that text and its end piece on the line after', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:200px">ab <a id="a"><div>blk</div></a> cd</div>'
      '<div style="width:200px;text-align:center">ab <a id="b">'
      '<div>blk</div></a></div>',
    );
    expect(_all(ClientRects(doc.layout).of(doc.byId('a'))), [
      [20, 0, 0, 10],
      [0, 10, 200, 10],
      [0, 20, 0, 10],
    ]);
    expect(_all(ClientRects(doc.layout).of(doc.byId('b'))).last, [
      100,
      50,
      0,
      0,
    ]);
  });

  test('an inline holding only a block puts edges that take room on lines '
      'of their own above and below it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="d" style="width:200px"><a id="a" style="padding:0 4px">'
      '<div>blk</div></a></div>'
      '<div id="e" style="width:200px"><a id="b" style="margin-right:3px">'
      '<div>blk</div></a></div>'
      '<div id="f" style="width:200px"><a id="c"><div>blk</div></a></div>',
    );
    expect(doc.rect('d'), [0, 0, 200, 30]);
    expect(_all(ClientRects(doc.layout).of(doc.byId('a'))), [
      [0, 0, 4, 10],
      [0, 10, 200, 10],
      [0, 20, 4, 10],
    ]);
    expect(doc.rect('e'), [0, 30, 200, 20]);
    expect(_all(ClientRects(doc.layout).of(doc.byId('b'))).last, [
      0,
      40,
      0,
      10,
    ]);
    expect(doc.rect('f'), [0, 50, 200, 10]);
  });
}
