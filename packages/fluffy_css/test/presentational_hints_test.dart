import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('the width and height of an svg are presentation attributes', () {
    final doc = StyledDocument(
      '<svg id="a" width="28" height="2em"></svg>'
      '<svg id="b" width="50%" height="x"></svg>'
      '<svg id="c" width="28" style="width:auto"></svg>',
    );
    final a = doc.styleOfId('a');
    expect(a.pxOf(Prop.width), 28);
    expect(a.kindOf(Prop.height), ValueKind.length);
    expect(doc.styleOfId('b').numberOf(Prop.width), 50);
    expect(doc.styleOfId('b').kindOf(Prop.height), ValueKind.auto);
    expect(doc.styleOfId('c').kindOf(Prop.width), ValueKind.auto);
  });

  test('writing-mode is a presentation attribute of SVG text, its SVG 1.1 '
      'values taken as the CSS ones they stand for', () {
    final doc = StyledDocument(
      '<svg><text id="a" writing-mode="tb">x</text>'
      '<text id="b" writing-mode="vertical-lr">x</text>'
      '<text id="c" writing-mode="lr-tb">x</text></svg>',
    );
    expect(doc.styleOfId('a').keywordOf(Prop.writingMode), Kw.verticalRl);
    expect(doc.styleOfId('b').keywordOf(Prop.writingMode), Kw.verticalLr);
    expect(doc.styleOfId('c').keywordOf(Prop.writingMode), Kw.horizontalTb);
  });

  test('align floats a picture and hspace and vspace set its margins, as '
      'in Chrome', () {
    final doc = StyledDocument(
      '<img id="a" align="left"><img id="b" align="RIGHT" hspace="0">'
      '<img id="c" align="top" vspace="4"><iframe id="d" align="absmiddle">'
      '</iframe>',
    );
    final a = doc.styleOfId('a');
    expect(a.floatSide, Kw.left);
    expect(a.pxOf(Prop.marginRight), 3);
    final b = doc.styleOfId('b');
    expect(b.floatSide, Kw.right);
    expect(b.pxOf(Prop.marginLeft), 0);
    final c = doc.styleOfId('c');
    expect(c.keywordOf(Prop.verticalAlign), Kw.top);
    expect(c.pxOf(Prop.marginTop), 4);
    expect(doc.styleOfId('d').keywordOf(Prop.verticalAlign), Kw.middle);
  });

  test('bgcolor and text color the body, with or without a hash', () {
    final doc = StyledDocument(
      '<body bgcolor="#f6f6ef" text="336699">x</body>',
    );
    final body = doc.styleOf(doc.byTag('body'));
    expect(body.pxOf(Prop.marginTop), 8);
    expect(body.backgroundColor, 0xFFF6F6EF);
    expect(body.color, 0xFF336699);
  });

  test('table width, cellspacing, cellpadding and border', () {
    final doc = StyledDocument(
      '<table id="t" width="85%" cellspacing="0" cellpadding="3" border="2">'
      '<tr><td id="c" width="30" valign="top" align="right" nowrap>x</td></tr></table>',
    );
    final table = doc.styleOfId('t');
    expect(table.numberOf(Prop.width), 85);
    expect(table.pxOf(Prop.borderTopWidth), 2);
    final cell = doc.styleOfId('c');
    expect(cell.pxOf(Prop.paddingTop), 3);
    expect(cell.pxOf(Prop.width), 30);
    expect(cell.pxOf(Prop.borderTopWidth), 1);
    expect(cell.textAlign, Kw.webkitRight);
    expect(cell.whiteSpace, Kw.nowrap);
  });

  test('a cell without attributes still takes the table cellpadding', () {
    final doc = StyledDocument(
      '<table cellpadding="0"><tr><td id="c">x</td></tr></table>',
    );
    expect(doc.styleOfId('c').pxOf(Prop.paddingLeft), 0);
  });

  test('author rules beat attribute hints', () {
    final doc = StyledDocument(
      '<table><tr><td id="c" bgcolor="red">x</td></tr></table>',
      extraCss: 'td { background-color: blue }',
    );
    expect(doc.styleOfId('c').backgroundColor, 0xFF0000FF);
  });

  test('font element color, face and size', () {
    final doc = StyledDocument(
      '<font id="f" color="red" face="Arial" size="5">x</font>',
    );
    final font = doc.styleOfId('f');
    expect(font.color, 0xFFFF0000);
    expect(font.fontSize, 24);
  });

  test('a table sets the -webkit- alignment it inherits back to start, as '
      'Blink does', () {
    final doc = StyledDocument(
      '<center><table id="t"><tr><td id="c">x</td></tr></table>'
      '<div id="d">y</div></center>',
    );
    expect(doc.styleOfId('d').textAlign, Kw.webkitCenter);
    expect(doc.styleOfId('t').textAlign, Kw.start);
    expect(doc.styleOfId('c').textAlign, Kw.start);
  });

  test('align on a div sets text-align', () {
    final doc = StyledDocument('<div id="d" align="center">x</div>');
    expect(doc.styleOfId('d').textAlign, Kw.webkitCenter);
  });

  group('svg presentation attributes', () {
    test('are read whatever order they come in, among other attributes, '
        'and an empty one sets nothing', () {
      final doc = StyledDocument(
        '<svg><g fill="blue"><path id="p" stroke-width="3" d="M0 0" '
        'opacity=".5" class="x" fill="" stroke="red" id-like="1" '
        'fill-opacity=".25"/></g></svg>',
      );
      final path = doc.styleOfId('p');
      expect(path.pxOf(Prop.strokeWidth), 3);
      expect(path.opacity, 0.5);
      expect(path.numberOf(Prop.fillOpacity), 0.25);
      expect(path.kindOf(Prop.stroke), ValueKind.color);
      expect(path.numberOf(Prop.stroke).toInt(), 0xFFFF0000);
      expect(path.numberOf(Prop.fill).toInt(), 0xFF0000FF);
    });

    test('a length without a unit is in user units, pixels', () {
      final doc = StyledDocument(
        '<svg><text id="t" font-size="110" letter-spacing="2" '
        'word-spacing=".5">x</text></svg>',
      );
      final text = doc.styleOfId('t');
      expect(text.fontSize, 110);
      expect(text.letterSpacing, 2);
      expect(text.wordSpacing, 0.5);
    });

    test('a percentage letter-spacing is of the font size, and is '
        'inherited as a percentage, as in Chrome', () {
      final doc = StyledDocument(
        '<svg><text id="t" font-size="64" letter-spacing="5%">x<tspan '
        'id="s" font-size="10">y</tspan></text><text id="w" font-size="20" '
        'style="letter-spacing: 10%; word-spacing: 50%">z</text></svg>',
      );
      expect(doc.styleOfId('t').letterSpacing, closeTo(3.2, 1e-9));
      expect(doc.styleOfId('s').letterSpacing, closeTo(0.5, 1e-9));
      expect(doc.styleOfId('w').letterSpacing, closeTo(2, 1e-9));
      expect(doc.styleOfId('w').wordSpacing, closeTo(10, 1e-9));
    });

    test('text-rendering is an inherited style of SVG elements', () {
      final doc = StyledDocument(
        '<svg><g text-rendering="geometricPrecision"><text id="t"/></g>'
        '<text id="u" style="text-rendering: optimizeSpeed"/></svg>',
      );
      String raw(String id) => doc.arena.atoms.resolve(
        doc.styleOfId(id).rawAtom(Prop.textRendering),
      );
      expect(raw('t'), 'geometricPrecision');
      expect(raw('u'), 'optimizeSpeed');
    });

    test('shape-rendering is an inherited style of SVG elements', () {
      final doc = StyledDocument(
        '<svg><g shape-rendering="crispEdges"><rect id="r"/></g>'
        '<rect id="s" style="shape-rendering: optimizeSpeed"/></svg>',
      );
      String raw(String id) => doc.arena.atoms.resolve(
        doc.styleOfId(id).rawAtom(Prop.shapeRendering),
      );
      expect(raw('r'), 'crispEdges');
      expect(raw('s'), 'optimizeSpeed');
    });

    test('image-rendering is an inherited style of SVG elements', () {
      final doc = StyledDocument(
        '<svg><g image-rendering="pixelated"><image id="i"/></g>'
        '<image id="j" style="image-rendering: optimizeSpeed"/></svg>',
      );
      String raw(String id) => doc.arena.atoms.resolve(
        doc.styleOfId(id).rawAtom(Prop.imageRendering),
      );
      expect(raw('i'), 'pixelated');
      expect(raw('j'), 'optimizeSpeed');
    });

    test('transform-box is a style that is not inherited', () {
      final doc = StyledDocument(
        '<svg><g id="g" style="transform-box: fill-box"><rect id="r"/></g>'
        '</svg>',
      );
      String raw(String id) =>
          switch (doc.styleOfId(id).rawAtom(Prop.transformBox)) {
            final atom when atom >= 0 => doc.arena.atoms.resolve(atom),
            _ => '',
          };
      expect(raw('g'), 'fill-box');
      expect(raw('r'), '');
    });

    test('markers, flood, baselines and paint order are styles', () {
      final doc = StyledDocument(
        '<svg><g id="g" marker-start="url(#a)" marker-mid="url(#b)" '
        'marker-end="url(#c)" paint-order="stroke" dominant-baseline="middle">'
        '<path id="p" d="M0 0"/></g>'
        '<filter><feFlood id="f" flood-color="red" flood-opacity=".5"/></filter>'
        '<text id="t" alignment-baseline="hanging" baseline-shift="super">x</text>'
        '</svg>',
      );
      final path = doc.styleOfId('p');
      String raw(ComputedStyle style, int prop) =>
          doc.arena.atoms.resolve(style.rawAtom(prop));
      expect(raw(path, Prop.markerStart), 'url(#a)');
      expect(raw(path, Prop.markerMid), 'url(#b)');
      expect(raw(path, Prop.markerEnd), 'url(#c)');
      expect(raw(path, Prop.paintOrder), 'stroke');
      expect(raw(path, Prop.dominantBaseline), 'middle');
      final flood = doc.styleOfId('f');
      expect(flood.numberOf(Prop.floodColor).toInt(), 0xFFFF0000);
      expect(flood.numberOf(Prop.floodOpacity), 0.5);
      final text = doc.styleOfId('t');
      expect(raw(text, Prop.alignmentBaseline), 'hanging');
      expect(raw(text, Prop.baselineShift), 'super');
    });
  });

  test('direction and unicode-bidi are presentation attributes of svg '
      'text, as in Chrome', () {
    final doc = StyledDocument(
      '<svg><text id="t" direction="rtl" unicode-bidi="bidi-override">'
      '<tspan id="s">x</tspan></text></svg>',
    );
    final text = doc.styleOfId('t');
    expect(text.keywordOf(Prop.direction), Kw.rtl);
    expect(text.keywordOf(Prop.unicodeBidi), Kw.bidiOverride);
    expect(doc.styleOfId('s').keywordOf(Prop.direction), Kw.rtl);
  });

  test('an svg link is neither underlined nor in the link color, as '
      "Chrome's user-agent sheet styles HTML links alone", () {
    final doc = StyledDocument(
      '<p style="color: #123456"><a id="h" href="#">x</a>'
      '<svg><a id="s" href="#"><text id="t">y</text></a></svg></p>',
    );
    final html = doc.styleOfId('h');
    expect(html.decorationLine, DecorationLine.underline);
    final svg = doc.styleOfId('s');
    expect(svg.decorationLine, 0);
    expect(svg.color, 0xFF123456);
  });

  test('drop-shadow() on svg takes lengths without units, blur() does not, '
      'as in Chrome', () {
    final doc = StyledDocument(
      '<svg><rect id="b" filter="blur(3)"/>'
      '<rect id="d" filter="drop-shadow(2 3 rgb(0 0 0))"/></svg>',
    );
    String raw(String id) =>
        doc.arena.atoms.resolve(doc.styleOfId(id).rawAtom(Prop.filter));
    expect(doc.styleOfId('b').rawAtom(Prop.filter), lessThan(0));
    expect(raw('d'), 'drop-shadow(2px 3px rgb(0 0 0))');
  });

  test('transform-origin on svg takes lengths without units', () {
    final doc = StyledDocument(
      '<svg><linearGradient id="g" transform-origin="0.5 0.5"/>'
      '<rect id="r" transform-origin="center 20"/></svg>',
    );
    String raw(String id) => doc.arena.atoms.resolve(
      doc.styleOfId(id).rawAtom(Prop.transformOrigin),
    );
    expect(raw('g'), '0.5px 0.5px');
    expect(raw('r'), 'center 20px');
  });

  test('fill and stroke keep context-fill and context-stroke', () {
    final doc = StyledDocument(
      '<svg><path id="p" fill="context-stroke" stroke="context-fill"/>'
      '<g style="fill: context-fill"><path id="c"/></g></svg>',
    );
    String raw(String id, int prop) =>
        doc.arena.atoms.resolve(doc.styleOfId(id).rawAtom(prop));
    expect(raw('p', Prop.fill), 'context-stroke');
    expect(raw('p', Prop.stroke), 'context-fill');
    expect(raw('c', Prop.fill), 'context-fill');
  });
}
