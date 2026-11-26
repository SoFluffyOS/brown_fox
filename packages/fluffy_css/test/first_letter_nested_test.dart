import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// A block's `::first-letter` is the first letter of its first content,
/// however deep: Chrome looks into inline elements and the first in-flow
/// block child, passes over what shows nothing there, and puts the letter
/// box in the element holding the text, which it inherits from.
void main() {
  const css =
      '.fl::first-letter { font-size: 40px } '
      'em { color: rgb(0, 0, 255) } .gone { display: none } ';

  /// The element whose `::before` slot holds a first-letter box, and the
  /// letters it shows; `null` when none does.
  (int, String)? letterOf(StyledDocument doc) {
    final arena = doc.arena;
    for (final node in arena.descendants(doc.result.root)) {
      if (!arena.isElement(node)) continue;
      final box = arena.pseudoOf(node, before: true);
      if (!doc.engine.isFirstLetterBox(box)) continue;
      return (node, arena.textOf(arena.firstChildIdx[box]));
    }
    return null;
  }

  test('the letter of a first inline child is a box in that child', () {
    final doc = StyledDocument(
      '<style>$css</style><div class="fl"><em id="e">Hello</em> world</div>',
    );
    final em = doc.byId('e');
    expect(letterOf(doc), (em, 'H'));
    final box = doc.arena.pseudoOf(em, before: true);
    // Of the rule's size and the colour of the element holding the text.
    expect(doc.engine.styleOf(box).fontSize, 40);
    expect(doc.engine.styleOf(box).color, 0xFF0000FF);
    expect(doc.engine.styleOf(box).isItalic, isTrue);
    expect(doc.arena.textCuts[doc.arena.firstChildIdx[em]], 1);
  });

  test('blocks and inlines nest, and what shows nothing is passed over', () {
    for (final (html, id, letters) in [
      ('<div class="fl"><p id="t">Para</p></div>', 't', 'P'),
      ('<div class="fl"><div><div id="t">Deep</div></div></div>', 't', 'D'),
      ('<div class="fl"><span><b id="t">Bold</b></span></div>', 't', 'B'),
      ('<div class="fl" id="t"><span></span>Empty span</div>', 't', 'E'),
      (
        '<div class="fl" id="t"><span style="display:none">x</span>'
            '<b style="float:left">f</b>'
            '<i style="position:absolute">a</i><!-- c --> Text</div>',
        't',
        'T',
      ),
      ('<div class="fl"><em id="t"> “Quoted”</em></div>', 't', '“Q'),
      (
        '<table><tr><td class="fl"><p id="t">Cell</p></td></tr></table>',
        't',
        'C',
      ),
    ]) {
      final doc = StyledDocument('<style>$css</style>$html');
      expect(letterOf(doc), (doc.byId(id), letters), reason: html);
    }
  });

  test(
    'a break, a replaced or atomic box or an empty block ends the search',
    () {
      for (final html in [
        '<div class="fl"><br>Text</div>',
        '<div class="fl"><img>Text</div>',
        '<div class="fl"><span style="display:inline-block">ib</span> x</div>',
        '<div class="fl"><p></p><p>Second</p></div>',
        '<div class="fl" style="display:flex"><span>Flex</span></div>',
      ]) {
        final doc = StyledDocument('<style>$css</style>$html');
        expect(letterOf(doc), isNull, reason: html);
        expect(doc.arena.textCuts, isEmpty, reason: html);
      }
    },
  );

  test('the block nearest the text styles its letter', () {
    final doc = StyledDocument(
      '<style>$css .in::first-letter { font-size: 20px }</style>'
      '<div class="fl"><p id="p" class="in">Inner</p></div>',
    );
    final p = doc.byId('p');
    expect(letterOf(doc), (p, 'I'));
    expect(
      doc.engine.styleOf(doc.arena.pseudoOf(p, before: true)).fontSize,
      20,
    );
    doc.arena.setAttribute(p, Atoms.classAttr, '');
    doc.engine.resolveDirty();
    expect(letterOf(doc), (p, 'I'));
    expect(
      doc.engine.styleOf(doc.arena.pseudoOf(p, before: true)).fontSize,
      40,
    );
    doc.arena.setAttribute(p, Atoms.classAttr, 'in');
    doc.engine.resolveDirty();
    expect(
      doc.engine.styleOf(doc.arena.pseudoOf(p, before: true)).fontSize,
      20,
    );
  });

  test('restyles, text edits and new children move the letter', () {
    final doc = StyledDocument(
      '<style>$css</style><div id="d" class="fl"><em id="e">Hello</em>There</div>',
    );
    final arena = doc.arena;
    final div = doc.byId('d');
    final em = doc.byId('e');
    final emText = arena.firstChildIdx[em];
    final there = arena.nextSiblingIdx[em];
    expect(letterOf(doc), (em, 'H'));

    // The holder hidden: the letter is the block's own text's.
    arena.setAttribute(em, Atoms.classAttr, 'gone');
    doc.engine.resolveDirty();
    expect(letterOf(doc), (div, 'T'));
    expect(arena.pseudoOf(em, before: true), DocumentArena.noNode);
    expect(arena.textCuts.keys, [there]);
    arena.setAttribute(em, Atoms.classAttr, '');
    doc.engine.resolveDirty();
    expect(letterOf(doc), (em, 'H'));
    expect(arena.pseudoOf(div, before: true), DocumentArena.noNode);
    expect(arena.textCuts.keys, [emText]);

    // Its text edited.
    arena.setText(emText, '  Yo');
    doc.engine.resolveDirty();
    expect(letterOf(doc), (em, 'Y'));
    expect(arena.textCuts[emText], 3);

    // A child put first takes it, and gives it back when it goes.
    final b = arena.createElement(arena.atoms.intern('b'));
    arena.appendChild(b, arena.createTextNode('Bold'));
    arena.insertBefore(div, b, em);
    doc.engine.resolveDirty();
    expect(letterOf(doc), (b, 'B'));
    expect(arena.textCuts.keys, [arena.firstChildIdx[b]]);
    arena.detach(b);
    doc.engine.resolveDirty();
    expect(letterOf(doc), (em, 'Y'));

    // The rule no longer matching the block.
    arena.setAttribute(div, Atoms.classAttr, '');
    doc.engine.resolveDirty();
    expect(letterOf(doc), isNull);
    expect(arena.textCuts, isEmpty);
  });

  test('text arriving in an empty first child gets the letter', () {
    final doc = StyledDocument(
      '<style>$css</style><div class="fl"><span id="s"></span></div>',
    );
    final span = doc.byId('s');
    expect(letterOf(doc), isNull);
    doc.arena.appendChild(span, doc.arena.createTextNode('New'));
    doc.engine.resolveDirty();
    expect(letterOf(doc), (span, 'N'));
  });

  test('blocks styled when read find the letter in children still waiting', () {
    final html = StringBuffer('<html><body>');
    for (var index = 0; index < 40; index++) {
      html.write(
        '<div class="fl" id="d$index"><p><em>Word $index</em></p></div>',
      );
    }
    html.write('</body></html>');
    final arena = DocumentArena(AtomTable());
    final result = HtmlParser(arena).parse(StringSourceText(html.toString()));
    final engine = StyleEngine(arena)
      ..styleOnDemand = true
      ..onDemandBudget = 12
      ..addAuthorSheet(css)
      ..resolveAll();
    final ems = [
      for (final node in arena.descendants(result.root))
        if (arena.tagAtom[node] == arena.atoms.intern('em')) node,
    ];
    expect(ems, hasLength(40));
    // Read from the end, some by their block, some by the text's element.
    for (var index = 39; index >= 0; index--) {
      final em = ems[index];
      switch (index.isEven) {
        case true:
          engine.styleOf(arena.elementById(arena.atoms.intern('d$index')));
        case false:
          engine.styleOf(em);
      }
      final box = arena.pseudoOf(em, before: true);
      expect(engine.isFirstLetterBox(box), isTrue, reason: '$index');
      expect(arena.textOf(arena.firstChildIdx[box]), 'W');
      expect(engine.styleOf(box).fontSize, 40);
      expect(engine.styleOf(box).color, 0xFF0000FF);
    }
  });
}
