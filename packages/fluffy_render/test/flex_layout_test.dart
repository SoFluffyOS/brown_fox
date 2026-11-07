import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String _items(List<String> styles) => [
  for (var i = 0; i < styles.length; i++)
    '<div id="i$i" style="${styles[i]}"></div>',
].join();

void main() {
  group('main axis', () {
    test('items sit side by side in a row', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex">${_items(['width:50px;height:10px', 'width:60px;height:20px', 'width:70px;height:5px'])}</div>',
      );
      expect(doc.boxOf('i0').x, 0);
      expect(doc.boxOf('i1').x, 50);
      expect(doc.boxOf('i2').x, 110);
      expect(doc.boxOf('c').height, 20);
    });

    test('flex-grow shares free space', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['flex:1;height:10px', 'flex:1;height:10px', 'flex:1;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 100);
      expect(doc.boxOf('i1').x, 100);
      expect(doc.boxOf('i2').width, 100);
    });

    test('grow factors are proportional', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['flex:1;height:10px', 'flex:2;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 100);
      expect(doc.boxOf('i1').width, 200);
    });

    test('grow adds to a base size', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['width:50px;flex-grow:1;height:10px', 'width:100px;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 200);
      expect(doc.boxOf('i1').width, 100);
    });

    test('items shrink when they overflow', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['width:200px;height:10px', 'width:200px;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 150);
      expect(doc.boxOf('i1').x, 150);
    });

    test('flex-shrink: 0 holds the size and overflows', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['width:200px;height:10px;flex-shrink:0', 'width:200px;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 200);
      expect(doc.boxOf('i1').width, 100);
    });

    test('min and max width clamp flexing', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['flex:1;max-width:50px;height:10px', 'flex:1;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 50);
      expect(doc.boxOf('i1').width, 250);
    });

    test('justify-content distributes leftover space', () {
      String layout(String justify) =>
          '<div style="display:flex;width:300px;justify-content:$justify">${_items(['width:50px;height:10px', 'width:50px;height:10px'])}</div>';
      expect(layoutHtml(layout('flex-end')).boxOf('i0').x, 200);
      expect(layoutHtml(layout('center')).boxOf('i0').x, 100);
      final between = layoutHtml(layout('space-between'));
      expect(between.boxOf('i0').x, 0);
      expect(between.boxOf('i1').x, 250);
      final around = layoutHtml(layout('space-around'));
      expect(around.boxOf('i0').x, 50);
      expect(around.boxOf('i1').x, 200);
      final evenly = layoutHtml(layout('space-evenly'));
      expect(evenly.boxOf('i0').x, closeTo(66.67, 0.01));
    });

    test('gap separates items', () {
      final doc = layoutHtml(
        '<div style="display:flex;gap:10px">${_items(['width:50px;height:10px', 'width:50px;height:10px', 'width:50px;height:10px'])}</div>',
      );
      expect(doc.boxOf('i1').x, 60);
      expect(doc.boxOf('i2').x, 120);
    });

    test('auto margins absorb free space', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">${_items(['width:50px;height:10px', 'width:50px;height:10px;margin-left:auto'])}</div>',
      );
      expect(doc.boxOf('i1').x, 250);
    });

    test('row-reverse and order', () {
      final reverse = layoutHtml(
        '<div style="display:flex;flex-direction:row-reverse;width:300px">${_items(['width:50px;height:10px', 'width:60px;height:10px'])}</div>',
      );
      expect(reverse.boxOf('i0').x, 250);
      expect(reverse.boxOf('i1').x, 190);
      final ordered = layoutHtml(
        '<div style="display:flex">${_items(['width:50px;height:10px;order:2', 'width:60px;height:10px;order:1'])}</div>',
      );
      expect(ordered.boxOf('i1').x, 0);
      expect(ordered.boxOf('i0').x, 60);
    });
  });

  group('cross axis', () {
    test('stretch fills the line by default', () {
      final doc = layoutHtml(
        '<div style="display:flex">${_items(['width:50px', 'width:50px;height:30px'])}</div>',
      );
      expect(doc.boxOf('i0').height, 30);
    });

    test('align-items positions items in the line', () {
      String layout(String align) =>
          '<div style="display:flex;height:100px;align-items:$align">${_items(['width:50px;height:20px'])}</div>';
      expect(layoutHtml(layout('flex-start')).boxOf('i0').y, 0);
      expect(layoutHtml(layout('center')).boxOf('i0').y, 40);
      expect(layoutHtml(layout('flex-end')).boxOf('i0').y, 80);
      expect(layoutHtml(layout('stretch')).boxOf('i0').height, 20);
    });

    test('align-self overrides align-items', () {
      final doc = layoutHtml(
        '<div style="display:flex;height:100px;align-items:flex-start">${_items(['width:50px;height:20px;align-self:flex-end'])}</div>',
      );
      expect(doc.boxOf('i0').y, 80);
    });

    test('baseline alignment keeps items inside the line', () {
      final doc = layoutHtml(
        '<div style="display:flex;align-items:baseline">'
        '<b id="a">first</b><span id="b">0</span>'
        '<span id="c" style="font-size:32px">big</span></div>',
        css: 'body { margin: 0; font: 13px/1.4 sans-serif }',
      );
      expect(doc.boxOf('c').y, 0);
      expect(doc.boxOf('a').y, doc.boxOf('b').y);
      expect(doc.boxOf('a').y, greaterThan(0));
    });

    test('a flex item that is a flex box keeps the outer alignment', () {
      final doc = layoutHtml(
        '<div style="display:flex;align-items:baseline">'
        '<span id="a">first</span>'
        '<div id="b" style="display:flex;align-items:center;height:40px">'
        '<i>inner</i></div></div>',
        css: 'body { margin: 0; font: 13px/1.4 sans-serif }',
      );
      expect(doc.boxOf('a').y, greaterThanOrEqualTo(0));
      expect(doc.boxOf('b').y, greaterThanOrEqualTo(0));
    });

    test('stretch applies to unspecified heights only', () {
      final doc = layoutHtml(
        '<div style="display:flex;height:100px">${_items(['width:50px', 'width:50px;height:20px'])}</div>',
      );
      expect(doc.boxOf('i0').height, 100);
      expect(doc.boxOf('i1').height, 20);
    });
  });

  group('wrapping and columns', () {
    test('wrap starts a new line', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex;flex-wrap:wrap;width:100px">${_items(['width:60px;height:10px', 'width:60px;height:20px', 'width:30px;height:5px'])}</div>',
      );
      expect(doc.boxOf('i1').y, 10);
      expect(doc.boxOf('i1').x, 0);
      expect(doc.boxOf('i2').x, 60);
      expect(doc.boxOf('i2').y, 10);
      expect(doc.boxOf('c').height, 30);
    });

    test('wrap with gaps', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex;flex-wrap:wrap;width:100px;gap:5px">${_items(['width:60px;height:10px', 'width:60px;height:10px'])}</div>',
      );
      expect(doc.boxOf('i1').y, 15);
      expect(doc.boxOf('c').height, 25);
    });

    test('column direction stacks and sizes from content', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex;flex-direction:column">${_items(['height:10px', 'height:20px'])}</div>',
      );
      expect(doc.boxOf('i0').width, 400);
      expect(doc.boxOf('i1').y, 10);
      expect(doc.boxOf('c').height, 30);
    });

    test('column with a height grows items', () {
      final doc = layoutHtml(
        '<div style="display:flex;flex-direction:column;height:100px">${_items(['flex:1', 'flex:3'])}</div>',
      );
      expect(doc.boxOf('i0').height, 25);
      expect(doc.boxOf('i1').height, 75);
      expect(doc.boxOf('i1').y, 25);
    });

    test('a column item with flex: 1 never shrinks below its content', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex;flex-direction:column">'
        '<div id="m" style="flex:1"><div style="height:50px"></div></div>'
        '<div id="f" style="height:30px"></div></div>',
      );
      expect(doc.boxOf('m').height, 50);
      expect(doc.boxOf('f').y, 50);
      expect(doc.boxOf('c').height, 80);
    });

    test('a column item that clips its content can flex below it', () {
      final doc = layoutHtml(
        '<div style="display:flex;flex-direction:column;height:40px">'
        '<div id="m" style="flex:1;overflow:hidden"><div style="height:50px"></div></div>'
        '<div id="f" style="height:30px"></div></div>',
      );
      expect(doc.boxOf('m').height, 10);
      expect(doc.boxOf('f').y, 10);
    });

    test('a column with a height grows an item sized by its content', () {
      final doc = layoutHtml(
        '<div style="display:flex;flex-direction:column;height:100px">'
        '<div id="a"><div style="height:20px"></div></div>'
        '<div id="g" style="flex-grow:1"><div style="height:20px"></div></div></div>',
      );
      expect(doc.boxOf('a').height, 20);
      expect(doc.boxOf('g').y, 20);
      expect(doc.boxOf('g').height, 80);
    });

    test('a column grows its items to its min-height', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex;flex-direction:column;min-height:100px">'
        '<div id="a" style="height:20px"></div>'
        '<div id="g" style="flex:1"><div style="height:10px"></div></div>'
        '<div id="f" style="height:20px"></div></div>',
      );
      expect(doc.boxOf('c').height, 100);
      expect(doc.boxOf('g').height, 60);
      expect(doc.boxOf('f').y, 80);
    });

    test('a row stretches its items to its min-height', () {
      final doc = layoutHtml(
        '<div id="c" style="display:flex;min-height:100px">'
        '<div id="a" style="width:20px"></div></div>',
      );
      expect(doc.boxOf('c').height, 100);
      expect(doc.boxOf('a').height, 100);
    });

    test('column align-items center shrinks to content', () {
      final doc = layoutHtml(
        '<div style="display:flex;flex-direction:column;align-items:center">${_items(['width:100px;height:10px'])}</div>',
      );
      expect(doc.boxOf('i0').x, 150);
    });
  });

  group('content', () {
    test('items with text use their content size', () {
      final doc = layoutHtml(
        '<div style="display:flex"><div id="a">abcd</div><div id="b">ef</div></div>',
      );
      expect(doc.boxOf('a').width, 40);
      expect(doc.boxOf('b').x, 40);
      expect(doc.boxOf('b').width, 20);
    });

    test('text items do not shrink below their longest word', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:60px"><div id="a">abcdef</div><div id="b">gh</div></div>',
      );
      expect(doc.boxOf('a').width, greaterThanOrEqualTo(60));
    });

    test('a flex child with flex: 1 wraps its text', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:100px"><div id="a" style="flex:1">aaaa bbbb cccc</div></div>',
      );
      expect(doc.boxOf('a').width, 100);
      expect(doc.boxOf('a').height, 20);
    });

    test('nested flex containers', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:200px"><div id="o" style="flex:1;display:flex;flex-direction:column">'
        '<div id="x" style="height:10px"></div><div id="y" style="height:15px"></div></div>'
        '<div id="s" style="width:50px"></div></div>',
      );
      expect(doc.boxOf('o').width, 150);
      expect(doc.boxOf('y').y, 10);
      expect(doc.boxOf('s').x, 150);
      expect(doc.boxOf('s').height, 25);
    });

    test('an inline-flex container sits in a line', () {
      final doc = layoutHtml(
        '<div><span id="f" style="display:inline-flex"><span id="a" style="display:block;width:30px;height:10px"></span>'
        '<span style="display:block;width:20px;height:10px"></span></span></div>',
      );
      expect(doc.boxOf('f').width, 50);
    });

    test('a flex container is a block-level box with margins', () {
      final doc = layoutHtml(
        '<div style="height:10px"></div><div id="c" style="display:flex;margin-top:20px"><div style="height:5px;width:5px"></div></div>',
      );
      expect(doc.boxOf('c').y, 30);
    });
  });

  test('a column that wraps at its max-height is as tall as its longest '
      'line', () {
    const items =
        '<div style="height:100px;width:50px"></div>'
        '<div style="height:100px;width:50px"></div>'
        '<div style="height:100px;width:50px"></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="a" style="display:flex;flex-direction:column;'
      'flex-wrap:wrap;max-height:250px;width:300px">$items</div>'
      '<div id="b" style="display:flex;flex-direction:column;flex-wrap:wrap;'
      'max-height:250px;min-height:220px;width:300px">$items</div>',
    );
    expect(doc.rect('a')[3], 200);
    expect(doc.rect('b')[3], 220);
  });

  test('an inline-flex box takes its baseline from the first item bottom', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="c"><span style="display:inline-flex;padding-bottom:10px">'
      '<span style="display:block;width:20px;height:20px"></span></span></div>',
    );
    // The baseline sits at the icon bottom, so 10px hang below it and the
    // text strut adds nothing.
    expect(doc.rect('c')[3], 30);
  });

  test('items with white-space: nowrap do not shrink below their text', () {
    final doc = layoutHtml(
      '<div style="display:flex;width:100px">'
      '<div id="a" style="white-space:nowrap">abc defgh</div>'
      '<div id="b" style="white-space:nowrap">abc defgh abc</div></div>',
    );
    expect(doc.boxOf('a').width, 90);
    expect(doc.boxOf('b').width, 130);
  });

  test('a stretched row container keeps to its max-height and its items '
      'resolve a percentage height against it', () {
    final doc = layoutHtml(
      '<div style="display:flex"><div id="side" style="display:flex;'
      'max-height:200px"><div style="width:50px"></div>'
      '<div id="bar" style="width:10px;height:100%"></div></div>'
      '<div style="width:50px;height:500px"></div></div>',
    );
    expect(doc.boxOf('side').height, 200);
    expect(doc.boxOf('bar').height, 200);
  });

  test('a column that wraps makes each line as wide as its widest item and '
      'stretches the items to it', () {
    final doc = layoutHtml(
      '<div style="display:flex;flex-flow:column wrap;height:40px;'
      'width:300px;font:10px/10px Ahem;align-content:flex-start">'
      '<div id="a" style="height:20px">aa</div>'
      '<div id="b" style="height:20px">aaaa</div>'
      '<div id="c" style="height:20px">a</div></div>',
    );
    expect([doc.boxOf('a').x, doc.boxOf('a').width], [0, 40]);
    expect([doc.boxOf('b').x, doc.boxOf('b').width], [0, 40]);
    expect([doc.boxOf('c').x, doc.boxOf('c').width], [40, 10]);
  });

  test('text and the <br>s and comments between it are one anonymous item, '
      'as in Chrome', () {
    const column =
        'display:flex;flex-direction:column;gap:10px;'
        'font:10px/10px Ahem';
    final doc = layoutHtml(
      '<div id="a" style="$column">aa<br>bb<br style="display:block">cc</div>'
      '<div id="b" style="$column"><br><br></div>'
      '<div id="c" style="$column">aa<!-- x -->bb<span>s</span>cc</div>'
      '<div id="d" style="display:grid;gap:10px;font:10px/10px Ahem">'
      'aa<br>bb</div>',
    );
    expect(doc.boxOf('a').height, 30);
    expect(doc.boxOf('b').height, 20);
    expect(doc.boxOf('c').height, 50);
    expect(doc.boxOf('d').height, 20);
  });

  test('text straight in a flex container is aligned by align-items', () {
    final doc = layoutHtml(
      '<div id="f" style="display:flex;align-items:center;height:56px">'
      'Why Go <i style="display:inline-block;width:10px;height:10px"></i>'
      '</div>',
    );
    final runs = doc.layout.store.runs[doc.byId('f')] ?? const [];
    expect(runs.single.y, 23);
  });

  group('keywords Chrome reads', () {
    test('flex-basis: max-content is the width of the content', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:600px">'
        '<div id="a" style="flex:0 0 max-content;height:10px">'
        '<span style="display:inline-block;width:120px;height:10px"></span>'
        '</div><div id="b" style="flex:1;height:10px"></div></div>',
      );
      expect(doc.boxOf('a').width, 120);
      expect(doc.boxOf('b').width, 480);
    });

    test('flex with only a basis grows and shrinks', () {
      final doc = layoutHtml(
        '<div style="display:flex;width:300px">'
        '<div id="a" style="flex:50px;height:10px"></div>'
        '<div id="b" style="flex:50px;height:10px"></div></div>',
      );
      expect(doc.boxOf('a').width, 150);
      expect(doc.boxOf('b').width, 150);
    });

    test('align-items and align-content: normal stretch', () {
      final doc = layoutHtml(
        '<div style="display:flex;height:50px;align-items:normal">'
        '<div id="a" style="width:10px"></div></div>'
        '<div style="display:flex;flex-wrap:wrap;height:50px;'
        'align-content:normal"><div id="b" style="width:10px"></div></div>',
      );
      expect(doc.boxOf('a').height, 50);
      expect(doc.boxOf('b').height, 50);
    });
  });
}
