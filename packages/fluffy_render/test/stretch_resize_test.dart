import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Cards in a grid, each a flex column of a title, some text of its own
/// length and a footer; the grid stretches every card to its row. [card]
/// adds style to every card and [grow] to its text.
String _cards(
  int count, {
  String card = '',
  String grow = '',
  String heights = '',
}) {
  final out = StringBuffer(
    '<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:4px'
    '${switch (heights.isEmpty) {
      true => '',
      false => ';align-items:start',
    }}">',
  );
  for (var index = 0; index < count; index++) {
    final height = switch (heights.isEmpty) {
      true => '',
      false => ';box-sizing:border-box;height:${heights.split(',')[index]}px',
    };
    out.write(
      '<div id="c$index" style="display:flex;flex-direction:column;'
      'border:1px solid;padding:2px$height;$card">'
      '<b id="t$index">title $index</b>'
      '<p id="p$index" style="margin:0;$grow">${'word ' * (index % 4 * 5 + 1)}</p>'
      '<i id="f$index">footer</i></div>',
    );
  }
  out.write('</div>');
  return out.toString();
}

/// Each card's children relative to the card, and the card's size.
List<String> _inside(FluffyDocument doc, int count) => [
  for (var index = 0; index < count; index++) ...[
    for (final id in ['c$index', 't$index', 'p$index', 'f$index'])
      () {
        final card = doc.boxOf('c$index');
        final box = doc.boxOf(id);
        return '$id ${box.x - card.x} ${box.y - card.y} '
            '${box.width} ${box.height}';
      }(),
  ],
];

void check(String card, String grow, {required bool resized}) {
  const count = 12;
  final doc = layoutHtml(_cards(count, card: card, grow: grow), width: 600);
  final heights = [
    for (var index = 0; index < count; index++) doc.boxOf('c$index').height,
  ];
  // The same cards given those heights in CSS, laid out as they come.
  final reference = layoutHtml(
    _cards(count, card: card, grow: grow, heights: heights.join(',')),
    width: 600,
  );
  expect(_inside(doc, count), _inside(reference, count));
  final elements = [
    for (var node = 0; node < doc.arena.length; node++)
      if (doc.arena.isElement(node)) node,
  ];
  // Every box is laid out once, and a card resized adds nothing.
  final extra = doc.layout.blocksLaidOut - elements.length;
  switch (resized) {
    case true:
      expect(extra, lessThanOrEqualTo(0));
    case false:
      expect(extra, greaterThan(0));
  }
}

void main() {
  test('stretched cards whose items keep their size are only resized', () {
    check('', '', resized: true);
  });

  test('a card whose item grows is laid out again at its height', () {
    check('', 'flex-grow:1', resized: false);
  });

  test('a card that places its items at its end is laid out again', () {
    check('justify-content:flex-end', '', resized: false);
  });

  test('a card that centres its items is laid out again', () {
    check('justify-content:center', '', resized: false);
  });

  test('a card made shorter than its content is laid out again', () {
    final doc = layoutHtml(
      '<div style="display:grid;grid-template-rows:30px">'
      '<div id="c" style="display:flex;flex-direction:column">'
      '<p style="margin:0">${'word ' * 30}</p><i id="f">end</i></div></div>',
      width: 120,
    );
    expect(doc.boxOf('c').height, 30);
    final reference = layoutHtml(
      '<div style="display:grid;grid-template-rows:30px;align-items:start">'
      '<div id="c" style="display:flex;flex-direction:column;height:30px">'
      '<p style="margin:0">${'word ' * 30}</p><i id="f">end</i></div></div>',
      width: 120,
    );
    expect(doc.boxOf('f'), reference.boxOf('f'));
  });
}
