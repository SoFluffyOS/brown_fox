import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Every expectation was recorded from Chrome 155 through getComputedStyle,
// on a box that has only the style each row gives.
const _page = '<div id="box"></div>';

String _read(String css, List<String> properties) {
  final dom = DomHarness(_page);
  final shown = dom.run('''
    const box = document.getElementById('box');
    box.style.cssText = ${_quote(css)};
    const style = getComputedStyle(box);
    result = JSON.stringify(${_array(properties)}.map((p) => style.getPropertyValue(p)));
  ''');
  return '$shown';
}

String _quote(String text) => "'${text.replaceAll("'", r"\'")}'";

String _array(List<String> items) => '[${items.map(_quote).join(', ')}]';

typedef _Row = (String, List<String>, String);

void _check(String name, List<_Row> rows) {
  test(name, () {
    final differing = [
      for (final (css, properties, expected) in rows)
        if (_read(css, properties) != expected)
          '$css -> ${_read(css, properties)} not $expected',
    ];
    expect(differing, isEmpty);
  });
}

void main() {
  _check('initial values are the ones Chrome writes', [
    (
      '',
      [
        'align-items',
        'align-content',
        'justify-content',
        'justify-items',
        'align-self',
        'justify-self',
        'animation-delay',
        'animation-direction',
        'animation-duration',
        'animation-fill-mode',
        'animation-iteration-count',
        'animation-play-state',
        'animation-timing-function',
        'aspect-ratio',
        'background-clip',
        'background-position',
        'background-repeat',
        'background-size',
        'content',
        'grid-auto-columns',
        'grid-auto-flow',
        'grid-auto-rows',
        'grid-column-end',
        'grid-column-start',
        'grid-row-end',
        'grid-row-start',
        'object-position',
        'transition-delay',
        'transition-duration',
        'transition-property',
        'transition-timing-function',
        'perspective',
        'orphans',
        'widows',
        'resize',
        'table-layout',
        'caption-side',
        'empty-cells',
        'hyphens',
        'quotes',
        'zoom',
        'appearance',
        'backface-visibility',
        'background-attachment',
        'background-origin',
        'font-kerning',
        'font-stretch',
        'image-rendering',
        'list-style-image',
        'overflow-anchor',
        'text-align-last',
        'text-decoration-style',
        'text-rendering',
        'shape-rendering',
        'text-underline-offset',
        'transform-style',
        'accent-color',
        'border-image-source',
        'border-image-slice',
      ],
      '["normal","normal","normal","normal","auto","auto","0s","normal","0s","none","1","running","ease","auto","border-box","0% 0%","repeat","auto","normal","auto","row","auto","auto","auto","auto","auto","50% 50%","0s","0s","all","ease","none","2","2","none","auto","top","show","manual","auto","1","none","visible","scroll","padding-box","auto","100%","auto","none","auto","auto","solid","auto","auto","auto","flat","auto","none","100%"]',
    ),
  ]);

  _check('currentcolor is the text color', [
    (
      'color:rgb(1,2,3)',
      [
        'outline-color',
        'text-decoration-color',
        'caret-color',
        'border-top-color',
        'column-rule-color',
      ],
      '["rgb(1, 2, 3)","rgb(1, 2, 3)","rgb(1, 2, 3)","rgb(1, 2, 3)","rgb(1, 2, 3)"]',
    ),
    (
      'color:red;outline-color:blue',
      ['outline-color', 'caret-color'],
      '["rgb(0, 0, 255)","rgb(255, 0, 0)"]',
    ),
  ]);

  _check('normal alignments and gaps', [
    (
      'display:flex',
      ['align-items', 'align-content', 'justify-content'],
      '["normal","normal","normal"]',
    ),
    (
      'align-items:stretch;justify-content:stretch;align-content:stretch',
      ['align-items', 'justify-content', 'align-content'],
      '["stretch","stretch","stretch"]',
    ),
    (
      'align-items:normal;justify-content:flex-start',
      ['align-items', 'justify-content'],
      '["normal","flex-start"]',
    ),
    (
      'place-content:center',
      ['align-content', 'justify-content', 'place-content'],
      '["center","center","center"]',
    ),
    (
      'place-items:center start',
      ['align-items', 'justify-items', 'place-items'],
      '["center","start","center start"]',
    ),
    ('gap:10px', ['row-gap', 'column-gap', 'gap'], '["10px","10px","10px"]'),
    ('gap:normal', ['gap'], '["normal"]'),
  ]);

  _check('min-width and min-height are 0px unless the parent lays items out', [
    ('', ['min-width', 'min-height'], '["0px","0px"]'),
    ('position:absolute', ['min-width', 'min-height'], '["0px","0px"]'),
    ('display:flex', ['min-width'], '["0px"]'),
  ]);

  _check('shadows have the color first and every length', [
    (
      'box-shadow:1px 2px 3px 4px rgba(0,0,0,.5)',
      ['box-shadow'],
      '["rgba(0, 0, 0, 0.5) 1px 2px 3px 4px"]',
    ),
    (
      'box-shadow:0 0 5px red',
      ['box-shadow'],
      '["rgb(255, 0, 0) 0px 0px 5px 0px"]',
    ),
    (
      'box-shadow:inset 0 0 1px #000, 2px 2px blue',
      ['box-shadow'],
      '["rgb(0, 0, 0) 0px 0px 1px 0px inset, rgb(0, 0, 255) 2px 2px 0px 0px"]',
    ),
    (
      'text-shadow:1px 1px red',
      ['text-shadow'],
      '["rgb(255, 0, 0) 1px 1px 0px"]',
    ),
    (
      'text-shadow:1px 1px 2px #000, 2px 2px currentColor;color:green',
      ['text-shadow'],
      '["rgb(0, 0, 0) 1px 1px 2px, rgb(0, 128, 0) 2px 2px 0px"]',
    ),
    (
      'box-shadow:1em 2px 0 teal;font-size:10px',
      ['box-shadow'],
      '["rgb(0, 128, 128) 10px 2px 0px 0px"]',
    ),
    (
      'box-shadow:none;text-shadow:none',
      ['box-shadow', 'text-shadow'],
      '["none","none"]',
    ),
  ]);

  _check('a transform is its matrix', [
    (
      'transform:rotate(10deg) translateX(5px)',
      ['transform'],
      '["matrix(0.984808, 0.173648, -0.173648, 0.984808, 4.92404, 0.868241)"]',
    ),
    ('transform:scale(2)', ['transform'], '["matrix(2, 0, 0, 2, 0, 0)"]'),
    (
      'transform:translate(10px, 20px)',
      ['transform'],
      '["matrix(1, 0, 0, 1, 10, 20)"]',
    ),
    (
      'transform:translateX(1em);font-size:10px',
      ['transform'],
      '["matrix(1, 0, 0, 1, 10, 0)"]',
    ),
    ('transform:rotate(90deg)', ['transform'], '["matrix(0, 1, -1, 0, 0, 0)"]'),
    (
      'transform:matrix(1,0,0,1,5,6)',
      ['transform'],
      '["matrix(1, 0, 0, 1, 5, 6)"]',
    ),
    (
      'transform:skew(10deg,20deg)',
      ['transform'],
      '["matrix(1, 0.36397, 0.176327, 1, 0, 0)"]',
    ),
    (
      'transform:rotate(1turn) scale(.5, 2)',
      ['transform'],
      '["matrix(0.5, 0, 0, 2, 0, 0)"]',
    ),
    (
      'transform:translate3d(1px,2px,3px)',
      ['transform'],
      '["matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 2, 3, 1)"]',
    ),
    (
      'transform:rotateX(45deg)',
      ['transform'],
      '["matrix3d(1, 0, 0, 0, 0, 0.707107, 0.707107, 0, 0, -0.707107, 0.707107, 0, 0, 0, 0, 1)"]',
    ),
    (
      'transform:perspective(100px) rotateY(30deg)',
      ['transform'],
      '["matrix3d(0.866025, 0, -0.5, 0.005, 0, 1, 0, 0, 0.5, 0, 0.866025, -0.00866025, 0, 0, 0, 1)"]',
    ),
    ('transform:none', ['transform'], '["none"]'),
    (
      'transform:translateY(-10px) rotate(-45deg)',
      ['transform'],
      '["matrix(0.707107, -0.707107, 0.707107, 0.707107, 0, -10)"]',
    ),
    ('transform:scaleX(-1)', ['transform'], '["matrix(-1, 0, 0, 1, 0, 0)"]'),
  ]);

  _check('font families, line height and the font shorthand', [
    ('font-family:Arial, sans-serif', ['font-family'], '["Arial, sans-serif"]'),
    (
      'font-family:"Times New Roman",serif',
      ['font-family'],
      '["\\"Times New Roman\\", serif"]',
    ),
    (
      'font-family:\'Foo Bar\', monospace',
      ['font-family'],
      '["\\"Foo Bar\\", monospace"]',
    ),
    (
      'font-family:Helvetica Neue,Arial',
      ['font-family'],
      '["\\"Helvetica Neue\\", Arial"]',
    ),
    (
      'font-size:14px;line-height:1.5',
      ['line-height', 'font-size'],
      '["21px","14px"]',
    ),
    ('font-size:20px;line-height:150%', ['line-height'], '["30px"]'),
    ('line-height:normal', ['line-height'], '["normal"]'),
    ('line-height:30px', ['line-height'], '["30px"]'),
    (
      'font:italic bold 14px/20px Arial,sans-serif',
      [
        'font',
        'font-style',
        'font-weight',
        'font-size',
        'line-height',
        'font-family',
      ],
      '["italic 700 14px / 20px Arial, sans-serif","italic","700","14px","20px","Arial, sans-serif"]',
    ),
    ('font:12px Arial', ['font'], '["12px Arial"]'),
    (
      'font:small-caps 700 16px Georgia',
      ['font', 'font-variant'],
      '["small-caps 700 16px Georgia","small-caps"]',
    ),
    ('', ['font-variant'], '["normal"]'),
  ]);

  _check('shorthands from their longhands', [
    (
      'border:2px dashed #123',
      ['border', 'border-color', 'border-style', 'border-width', 'border-top'],
      '["2px dashed rgb(17, 34, 51)","rgb(17, 34, 51)","dashed","2px","2px dashed rgb(17, 34, 51)"]',
    ),
    (
      'border-top:3px solid red',
      ['border', 'border-top', 'border-bottom', 'border-style'],
      '["","3px solid rgb(255, 0, 0)","0px none rgb(0, 0, 0)","solid none none"]',
    ),
    (
      'border-width:thin medium thick 0;border-style:solid',
      ['border-width', 'border-style'],
      '["1px 3px 5px 0px","solid"]',
    ),
    (
      'border-color:red blue',
      ['border-color'],
      '["rgb(255, 0, 0) rgb(0, 0, 255)"]',
    ),
    ('border-radius:4px 8px', ['border-radius'], '["4px 8px"]'),
    ('border-radius:50%', ['border-radius'], '["50%"]'),
    (
      'outline:2px solid green',
      ['outline', 'outline-color', 'outline-style', 'outline-width'],
      '["rgb(0, 128, 0) solid 2px","rgb(0, 128, 0)","solid","2px"]',
    ),
    ('flex:1 1 auto', ['flex'], '["1 1 auto"]'),
    ('flex-flow:column wrap', ['flex-flow'], '["column wrap"]'),
    ('list-style:square inside', ['list-style'], '["inside none square"]'),
    (
      '',
      ['list-style', 'flex', 'outline', 'border', 'flex-flow', 'border-radius'],
      '["outside none disc","0 1 auto","rgb(0, 0, 0) none 3px","0px none rgb(0, 0, 0)","row nowrap","0px"]',
    ),
    (
      'transition:opacity 1s ease-in 2s',
      ['transition', 'transition-property', 'transition-duration'],
      '["opacity 1s ease-in 2s","opacity","1s"]',
    ),
    (
      'transition:opacity 1s, color 2s linear',
      ['transition'],
      '["opacity 1s, color 2s linear"]',
    ),
    (
      'animation:spin 2s linear infinite',
      ['animation', 'animation-name', 'animation-iteration-count'],
      '["2s linear infinite spin","spin","infinite"]',
    ),
    ('animation:none', ['animation'], '["none"]'),
    (
      '',
      ['animation', 'transition', 'text-decoration'],
      '["none","all","none"]',
    ),
    ('text-decoration:underline', ['text-decoration'], '["underline"]'),
    (
      'text-decoration:underline;color:red',
      ['text-decoration'],
      '["underline"]',
    ),
    (
      'text-decoration:line-through',
      ['text-decoration-line'],
      '["line-through"]',
    ),
    ('grid-area:auto', ['grid-area'], '["auto"]'),
  ]);

  _check('logical longhands are the physical ones', [
    (
      'margin:1px 2px 3px 4px',
      [
        'margin-block-start',
        'margin-block-end',
        'margin-inline-start',
        'margin-inline-end',
      ],
      '["1px","3px","4px","2px"]',
    ),
    (
      'padding:1px 2px 3px 4px',
      [
        'padding-block-start',
        'padding-block-end',
        'padding-inline-start',
        'padding-inline-end',
      ],
      '["1px","3px","4px","2px"]',
    ),
    (
      'border:1px solid red;border-left-width:5px',
      [
        'border-inline-start-width',
        'border-inline-end-width',
        'border-block-start-style',
        'border-inline-start-color',
      ],
      '["5px","1px","solid","rgb(255, 0, 0)"]',
    ),
    (
      'direction:rtl;margin:1px 2px 3px 4px',
      ['margin-inline-start', 'margin-inline-end'],
      '["2px","4px"]',
    ),
    (
      'writing-mode:vertical-rl;margin:1px 2px 3px 4px',
      [
        'margin-block-start',
        'margin-block-end',
        'margin-inline-start',
        'margin-inline-end',
      ],
      '["2px","4px","1px","3px"]',
    ),
    (
      'position:absolute;top:1px;left:2px;right:3px;bottom:4px',
      [
        'inset-block-start',
        'inset-block-end',
        'inset-inline-start',
        'inset-inline-end',
      ],
      '["1px","4px","2px","3px"]',
    ),
    (
      'width:100px;height:50px',
      ['inline-size', 'block-size'],
      '["100px","50px"]',
    ),
    (
      'min-width:10px;max-height:20px',
      ['min-inline-size', 'max-block-size'],
      '["10px","20px"]',
    ),
  ]);

  _check('aspect-ratio spaces its slash', [
    ('aspect-ratio:16/9', ['aspect-ratio'], '["16 / 9"]'),
    ('aspect-ratio:1', ['aspect-ratio'], '["1 / 1"]'),
    ('aspect-ratio:auto 4 / 3', ['aspect-ratio'], '["auto 4 / 3"]'),
  ]);
}
