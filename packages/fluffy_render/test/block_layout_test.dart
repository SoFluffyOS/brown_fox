import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('block stacking', () {
    test('blocks stack and fill the width', () {
      final doc = layoutHtml(
        '<!doctype html><div id="a" style="height:50px"></div>'
        '<div id="b" style="height:30px"></div>',
      );
      expect(doc.rect('a'), [0, 0, 400, 50]);
      expect(doc.rect('b'), [0, 50, 400, 30]);
      expect(doc.layout.documentHeight, 80);
    });

    test('padding, border and box-sizing', () {
      final doc = layoutHtml(
        '<div id="a" style="width:100px;height:20px;padding:5px;border:2px solid"></div>'
        '<div id="b" style="width:100px;height:20px;padding:5px;border:2px solid;box-sizing:border-box"></div>',
      );
      expect(doc.rect('a'), [0, 0, 114, 34]);
      expect(doc.rect('b'), [0, 34, 100, 20]);
    });

    test('percent widths and min/max clamps', () {
      final doc = layoutHtml(
        '<div id="a" style="width:50%;height:10px"></div>'
        '<div id="b" style="width:10px;min-width:60px;height:10px"></div>'
        '<div id="c" style="max-width:120px;height:10px"></div>',
      );
      expect(doc.boxOf('a').width, 200);
      expect(doc.boxOf('b').width, 60);
      expect(doc.boxOf('c').width, 120);
    });

    test('nested blocks position relative to their parents', () {
      final doc = layoutHtml(
        '<div id="outer" style="padding:10px;margin-left:20px"><div id="inner" style="height:30px"></div></div>',
      );
      expect(doc.rect('outer'), [20, 0, 380, 50]);
      expect(doc.rect('inner'), [30, 10, 360, 30]);
      expect(doc.layout.x(doc.byId('inner')), 10);
    });

    test('auto margins center a fixed-width block', () {
      final doc = layoutHtml(
        '<div id="a" style="width:100px;height:10px;margin:0 auto"></div>',
      );
      expect(doc.boxOf('a').x, 150);
      final right = layoutHtml(
        '<div id="a" style="width:100px;height:10px;margin-left:auto"></div>',
      );
      expect(right.boxOf('a').x, 300);
    });

    test('explicit and percent heights', () {
      final doc = layoutHtml(
        '<div id="a" style="height:100px"><div id="b" style="height:50%"></div></div>',
      );
      expect(doc.boxOf('b').height, 50);
    });

    test('html and body fill the viewport with height 100%', () {
      final doc = layoutHtml(
        '<div id="a" style="height:100%"></div>',
        css: 'html, body { height: 100% }',
      );
      expect(doc.boxOf('a').height, 600);
    });
  });

  group('intrinsic width keywords', () {
    const inner =
        '<span style="display:inline-block;width:100px;height:10px"></span>'
        '<span style="display:inline-block;width:150px;height:10px"></span>';
    test('max-content, min-content and fit-content size a block', () {
      final doc = layoutHtml(
        '<div id="a" style="width:max-content">$inner</div>'
        '<div id="b" style="width:min-content">$inner</div>'
        '<div id="c" style="width:fit-content">$inner</div>'
        '<div style="width:200px"><div id="d" style="width:fit-content">'
        '$inner</div></div>',
      );
      expect(doc.rect('a')[2], 250);
      expect(doc.rect('b')[2], 150);
      expect(doc.rect('c')[2], 250);
      expect(doc.rect('d')[2], 200);
    });

    test('min-width and max-width take the same keywords', () {
      final doc = layoutHtml(
        '<div id="a" style="max-width:min-content">$inner</div>'
        '<div id="b" style="width:100px;min-width:max-content">$inner</div>'
        '<div id="c" style="width:400px;max-width:fit-content">$inner</div>'
        '<div id="d" style="width:100px;max-width:stretch">$inner</div>',
      );
      expect(doc.rect('a')[2], 150);
      expect(doc.rect('b')[2], 250);
      expect(doc.rect('c')[2], 250);
      expect(doc.rect('d')[2], 100);
    });

    test('a positioned box with fit-content and auto margins is centred', () {
      final doc = layoutHtml(
        '<div style="position:relative;height:50px"><div id="a" '
        'style="position:absolute;left:0;right:0;margin:auto;'
        'width:fit-content">$inner</div></div>',
      );
      expect(doc.rect('a')[2], 250);
      expect(doc.rect('a')[0], 75);
    });
  });

  group('margin collapsing', () {
    test('a negative margin that escaped a box still pulls its neighbours', () {
      // 4.8 below the first item, -2 below its child, 4.8 above the second
      // item: the largest positive plus the most negative, 2.8 in all.
      final doc = layoutHtml(
        '<div id="a" style="margin:4.8px 0"><div style="height:20px;'
        'margin-bottom:-2px"></div></div>'
        '<div id="b" style="margin:4.8px 0"><div style="height:20px"></div>'
        '</div>',
      );
      expect(doc.rect('a')[1], closeTo(4.8, 0.01));
      expect(doc.rect('b')[1] - doc.rect('a')[1], closeTo(22.8, 0.01));
    });

    test('a negative margin and larger positives collapse across levels', () {
      final doc = layoutHtml(
        '<div style="height:10px;margin-bottom:20px"></div>'
        '<div id="w" style="margin-top:-8px"><div id="c" style="height:10px;'
        'margin-top:30px"></div></div>',
      );
      // 20 and 30 collapse to 30 and the -8 pulls it back to 22.
      expect(doc.rect('c')[1], closeTo(32, 0.01));
    });

    test('adjacent sibling margins collapse to the larger', () {
      final doc = layoutHtml(
        '<div id="a" style="height:10px;margin-bottom:20px"></div>'
        '<div id="b" style="height:10px;margin-top:30px"></div>',
      );
      expect(doc.boxOf('b').y, 40);
    });

    test('negative margins combine with positive ones', () {
      final doc = layoutHtml(
        '<div id="a" style="height:10px;margin-bottom:20px"></div>'
        '<div id="b" style="height:10px;margin-top:-5px"></div>',
      );
      expect(doc.boxOf('b').y, 25);
    });

    test('a first child margin escapes its parent', () {
      final doc = layoutHtml(
        '<div id="p" style="margin-top:10px"><div id="c" style="margin-top:20px;height:5px"></div></div>',
      );
      expect(doc.boxOf('p').y, 20);
      expect(doc.boxOf('c').y, 20);
    });

    test('a last child margin escapes through the parent bottom', () {
      final doc = layoutHtml(
        '<div id="p"><div style="height:10px;margin-bottom:20px"></div></div>'
        '<div id="n" style="height:5px;margin-top:5px"></div>',
      );
      expect(doc.boxOf('p').height, 10);
      expect(doc.boxOf('n').y, 30);
    });

    test('padding or border stops the escape', () {
      final padded = layoutHtml(
        '<div id="p" style="padding-top:1px"><div id="c" style="margin-top:20px;height:5px"></div></div>',
      );
      expect(padded.boxOf('p').y, 0);
      expect(padded.boxOf('c').y, 21);
      final bordered = layoutHtml(
        '<div id="p" style="border-top:1px solid"><div id="c" style="margin-top:20px;height:5px"></div></div>',
      );
      expect(bordered.boxOf('c').y, 21);
    });

    test('an overflow container does not collapse with its child', () {
      final doc = layoutHtml(
        '<div id="p" style="overflow:hidden"><div id="c" style="margin-top:20px;height:5px"></div></div>',
      );
      expect(doc.boxOf('p').y, 0);
      expect(doc.boxOf('c').y, 20);
      expect(doc.boxOf('p').height, 25);
    });

    test('empty blocks collapse through themselves', () {
      final doc = layoutHtml(
        '<div id="a" style="height:10px;margin-bottom:10px"></div>'
        '<div style="margin-top:30px;margin-bottom:20px"></div>'
        '<div id="b" style="height:10px;margin-top:5px"></div>',
      );
      expect(doc.boxOf('b').y, 40);
    });

    test('an empty block stands where its top margin, collapsed with the '
        'margins before it, puts it, and its bottom margin moves what '
        'follows', () {
      // The offsets are those of Chrome's getBoundingClientRect on the
      // margins probe page.
      final after = layoutHtml(
        '<div style="height:10px;margin-bottom:20px"></div>'
        '<div id="b" style="margin-bottom:6px"></div>'
        '<div id="c" style="height:10px"></div>',
      );
      expect(after.boxOf('b').y, 30);
      expect(after.boxOf('c').y, 30);
      final top = layoutHtml(
        '<div style="height:10px;margin-bottom:6px"></div>'
        '<div id="b" style="margin:4px 0 12px"></div>'
        '<div id="c" style="height:10px;margin-top:3px"></div>',
      );
      expect(top.boxOf('b').y, 16);
      expect(top.boxOf('c').y, 22);
      final chain = layoutHtml(
        '<div style="height:10px"></div>'
        '<div id="b" style="margin:5px 0 9px"></div>'
        '<div id="c" style="margin:7px 0"></div>'
        '<div id="d" style="height:10px"></div>',
      );
      expect(chain.boxOf('b').y, 15);
      expect(chain.boxOf('c').y, 19);
      expect(chain.boxOf('d').y, 19);
      final negative = layoutHtml(
        '<div style="height:10px;margin-bottom:10px"></div>'
        '<div id="b" style="margin-bottom:-6px"></div>'
        '<div id="c" style="height:10px"></div>',
      );
      expect(negative.boxOf('b').y, 20);
      expect(negative.boxOf('c').y, 14);
      final first = layoutHtml(
        '<div style="padding-top:1px"><div id="b" style="margin:9px 0 4px">'
        '</div><div id="c" style="height:10px;margin-top:2px"></div></div>',
      );
      expect(first.boxOf('b').y, 10);
      expect(first.boxOf('c').y, 10);
    });

    test('body margin joins the first heading margin', () {
      final doc = layoutHtml(
        '<h1 id="h" style="margin:20px 0 0;height:10px"></h1>',
        css: 'body { margin: 8px }',
      );
      expect(doc.boxOf('h').y, 20);
    });
  });

  group('text', () {
    test('a single line takes the font height', () {
      final doc = layoutHtml('<p id="p" style="margin:0">hello</p>');
      expect(doc.rect('p'), [0, 0, 400, 10]);
    });

    test('text wraps at word boundaries', () {
      final doc = layoutHtml(
        '<div id="d" style="width:100px">aaaa bbbb cccc</div>',
      );
      expect(doc.boxOf('d').height, 20);
    });

    test('long text produces more lines in narrower boxes', () {
      const text = 'aaaa bbbb cccc dddd eeee ffff';
      final wide = layoutHtml('<div id="d" style="width:300px">$text</div>');
      final narrow = layoutHtml('<div id="d" style="width:50px">$text</div>');
      expect(wide.boxOf('d').height, 10);
      expect(narrow.boxOf('d').height, 60);
    });

    test('line-height scales the line box', () {
      final doc = layoutHtml('<div id="d" style="line-height:2">x</div>');
      expect(doc.boxOf('d').height, 20);
      final px = layoutHtml('<div id="d" style="line-height:30px">x</div>');
      expect(px.boxOf('d').height, 30);
    });

    test('whitespace collapses and trims', () {
      final doc = layoutHtml(
        '<div id="d" style="width:100px">   a    b   </div>',
      );
      expect(doc.boxOf('d').height, 10);
      final empty = layoutHtml('<div id="d">   \n  </div>');
      expect(empty.boxOf('d').height, 0);
    });

    test('br forces a new line and a trailing br adds none', () {
      final doc = layoutHtml(
        '<div id="a">x<br>y</div><div id="b">x<br></div><div id="c"><br></div>',
      );
      expect(doc.boxOf('a').height, 20);
      expect(doc.boxOf('b').height, 10);
      expect(doc.boxOf('c').height, 10);
    });

    test('pre preserves newlines and spaces without wrapping', () {
      final doc = layoutHtml(
        '<pre id="p" style="margin:0;width:30px">ab\ncd  ef gh</pre>',
      );
      expect(doc.boxOf('p').height, 20);
    });

    test('nowrap keeps one line', () {
      final doc = layoutHtml(
        '<div id="d" style="width:30px;white-space:nowrap">aaaa bbbb cccc</div>',
      );
      expect(doc.boxOf('d').height, 10);
    });

    test('inline elements flow within the paragraph', () {
      final doc = layoutHtml(
        '<div id="d" style="width:100px">aaaa <b>bbbb</b> <i>cccc</i></div>',
      );
      expect(doc.boxOf('d').height, 20);
    });

    test('text-transform changes the text', () {
      final doc = layoutHtml(
        '<div id="d" style="text-transform:uppercase">abc</div>',
      );
      expect(doc.boxOf('d').height, 10);
    });

    test('mixed inline and block children get anonymous runs', () {
      final doc = layoutHtml(
        '<div id="d">before<div id="blk" style="height:30px"></div>after</div>',
      );
      expect(doc.boxOf('blk').y, 10);
      expect(doc.boxOf('d').height, 50);
    });

    test('an inline element with a block child acts like a block', () {
      final doc = layoutHtml(
        '<span id="s"><div id="b" style="height:20px"></div></span>',
      );
      expect(doc.boxOf('b').height, 20);
      expect(doc.boxOf('s').height, 20);
    });
  });

  group('inline-block and replaced', () {
    test('inline-block shrinks to its content and sits on the baseline', () {
      final doc = layoutHtml(
        '<div id="d"><span id="s" style="display:inline-block;padding:5px">abc</span></div>',
      );
      expect(doc.boxOf('s').width, 40);
      expect(doc.boxOf('s').height, 20);
      expect(doc.boxOf('d').height, 20);
    });

    test('inline-blocks wrap onto new lines', () {
      final doc = layoutHtml(
        '<!DOCTYPE html><div id="d" style="width:100px"><span style="display:inline-block;width:60px;height:10px"></span>'
        '<span style="display:inline-block;width:60px;height:10px"></span></div>',
      );
      expect(doc.boxOf('d').height, closeTo(25, 2));
    });

    test('images use attribute sizes', () {
      final doc = layoutHtml(
        '<div id="d"><img id="i" width="40" height="30"></div>',
      );
      expect(doc.boxOf('i').width, 40);
      expect(doc.boxOf('i').height, 30);
    });

    test('inline element padding takes horizontal space', () {
      final plain = layoutHtml('<div id="d" style="width:50px">aaa bbb</div>');
      final padded = layoutHtml(
        '<div id="d" style="width:50px">aaa <span style="padding:0 10px">bbb</span></div>',
      );
      expect(plain.boxOf('d').height, 20);
      expect(padded.boxOf('d').height, 20);
    });
  });

  group('incremental layout', () {
    test('an unchanged document does not relayout', () {
      final doc = layoutHtml('<div id="a" style="height:10px">x</div>');
      final pass = doc.layout.pass;
      doc.pump(400, 600);
      expect(doc.layout.pass, pass);
    });

    test('a style change relayouts only the affected siblings', () {
      final doc = layoutHtml(
        '<div id="a" style="height:10px">x</div><div id="b" style="height:10px">y</div>',
      );
      final b = doc.byId('b');
      expect(doc.boxOf('b').y, 10);
      doc.arena.setAttribute(doc.byId('a'), Atoms.style, 'height:40px');
      doc.pump(400, 600);
      expect(doc.boxOf('a').height, 40);
      expect(doc.boxOf('b').y, 40);
      expect(doc.arena.dirtyFlags[b] & DirtyFlags.layout, 0);
    });

    test('resizing the viewport relayouts', () {
      final doc = layoutHtml('<div id="a" style="height:10px"></div>');
      doc.pump(200, 600);
      expect(doc.boxOf('a').width, 200);
    });
  });

  test('percent padding adds to a shrink-to-fit box instead of eating it', () {
    final doc = layoutHtml(
      '<div style="width:200px"><div id="a" style="display:inline-block;padding:0 10%">'
      '<div style="width:50px;height:10px"></div></div></div>',
    );
    // Padding is 10% of the 200px containing block on each side.
    expect(doc.rect('a')[2], 90);
  });

  test('a button centres its content in the height it is given', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;height:60px;padding:0;border:0">'
      '<div id="c" style="height:20px"></div></button>',
    );
    expect(doc.rect('b')[3], 60);
    expect(doc.rect('c')[1], 20);
  });

  test('a button is only as tall as its content when no height is set', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;padding:0;border:0">'
      '<div id="c" style="height:20px"></div></button>',
    );
    expect(doc.rect('b')[3], 20);
    expect(doc.rect('c')[1], 0);
  });

  test('a button with no line in it stands on the bottom of its content', () {
    // In Ahem at 10px the baseline is 8 below the line's top; the empty
    // button's padding and border are below it, as in Chrome.
    final doc = layoutHtml(
      '<div id="d" style="font:10px/10px Ahem">x<button id="b" '
      'style="padding:1px;border:2px solid"></button>y</div>'
      '<div id="f" style="font:10px/10px Ahem">x<button id="e" '
      'style="height:30px;padding:1px;border:2px solid"></button></div>',
    );
    expect(doc.boxOf('b').y, 5);
    expect(doc.boxOf('d').height, 11);
    // A set height puts the bottom of the content at the baseline too.
    expect(doc.boxOf('e').y - doc.boxOf('f').y, 0);
    expect(doc.boxOf('f').height, 30);
  });

  group('-webkit-center', () {
    test('center centres a table narrower than it', () {
      final doc = layoutHtml(
        '<center><table id="t" width="50%"><tr><td>x</td></tr></table></center>',
      );
      expect(doc.boxOf('t').x, 100);
      expect(doc.boxOf('t').width, 200);
    });

    test('text-align: -webkit-center centres a block of set width', () {
      final doc = layoutHtml(
        '<div style="text-align:-webkit-center">'
        '<div id="b" style="width:100px;height:10px"></div></div>',
      );
      expect(doc.boxOf('b').x, 150);
    });

    test('it reaches blocks further down until text-align changes', () {
      final doc = layoutHtml(
        '<div align="center"><div><div id="b" style="width:100px;height:10px">'
        '</div></div><div style="text-align:left">'
        '<div id="c" style="width:100px;height:10px"></div></div></div>',
      );
      expect(doc.boxOf('b').x, 150);
      expect(doc.boxOf('c').x, 0);
    });

    test('text-align: center leaves blocks where they are', () {
      final doc = layoutHtml(
        '<div style="text-align:center">'
        '<div id="b" style="width:100px;height:10px"></div></div>',
      );
      expect(doc.boxOf('b').x, 0);
    });
  });

  group('a block inside an inline', () {
    test('splits it: what follows the block shares a line with what comes '
        'after the inline', () {
      final doc = layoutHtml(
        '<div id="c" style="width:400px;font:10px Ahem;line-height:10px">'
        '<a id="a" href="#"><div id="d" style="height:10px"></div>'
        '<b id="b">xx</b></a><span id="s">yy</span></div>',
      );
      expect(doc.boxOf('d').y, 0);
      final runs = doc.layout.store.runs[doc.byId('c')] ?? const [];
      expect(runs, hasLength(1));
      expect(runs.single.y, 10);
      expect(runs.single.height, 10);
      expect(doc.boxOf('c').height, 20);
    });

    test(
      'a link split around a block keeps its underline on its text',
      () async {
        final doc = layoutHtml(
          '<div style="width:100px;font:10px Ahem;line-height:20px">'
          '<a href="#" style="color:transparent;text-decoration:underline;'
          'text-decoration-color:#ff0000"><div style="height:10px"></div>xx'
          '</a></div>',
          width: 100,
          height: 40,
        );
        final px = await renderPixels(doc, width: 100, height: 40);
        // The glyphs are transparent, so only the underline shows.
        var red = 0;
        for (var y = 10; y < 30; y++) {
          if (px.at(5, y) != 0xFFFFFFFF) red++;
        }
        expect(red, greaterThan(0));
      },
    );
  });

  test('justify-self places a block in its container and fits an auto '
      'width to its content, as Chrome does', () {
    const font = 'font:10px/10px Ahem';
    final doc = layoutHtml(
      '<div style="width:200px;$font"><div id="a" style="justify-self:center">'
      'abc</div></div>'
      '<div style="width:200px;$font"><div id="b" style="justify-self:end">'
      'abc</div></div>'
      '<div style="width:200px;justify-items:center;$font"><div id="c">abc'
      '</div></div>'
      '<div style="width:200px;$font"><div id="d" '
      'style="justify-self:center;width:50px">abc</div></div>',
    );
    expect([doc.boxOf('a').x, doc.boxOf('a').width], [85, 30]);
    expect([doc.boxOf('b').x, doc.boxOf('b').width], [170, 30]);
    expect([doc.boxOf('c').x, doc.boxOf('c').width], [85, 30]);
    expect([doc.boxOf('d').x, doc.boxOf('d').width], [75, 50]);
  });
}
