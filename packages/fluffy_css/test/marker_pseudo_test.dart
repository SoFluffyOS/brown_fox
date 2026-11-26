import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('::marker rules give a list item its marker colour and content', () {
    final doc = StyledDocument(
      '<ul><li id="a">x</li><li id="b" class="plain">y</li></ul>',
      extraCss:
          'li { font-size: 20px } li::marker { color: red; content: "→ " }'
          ' .plain::marker { content: none }',
    );
    final a = doc.engine.markerOf(doc.byId('a'));
    expect(a?.style.color, 0xFFFF0000);
    expect(a?.style.fontSize, 20);
    expect(a?.content, '→ ');
    expect(doc.engine.markerOf(doc.byId('b'))?.content, '');
    expect(doc.styleOfId('a').color, isNot(0xFFFF0000));
  });

  test('a marker without content keeps its list-style-type', () {
    final doc = StyledDocument(
      '<ol><li id="a">x</li></ol><p id="p">z</p>',
      extraCss: '::marker { color: blue }',
    );
    final marker = doc.engine.markerOf(doc.byId('a'));
    expect(marker?.style.color, 0xFF0000FF);
    expect(marker?.content, isNull);
    expect(doc.engine.markerOf(doc.byId('p')), isNull);
  });

  test('no ::marker rule leaves no marker style', () {
    final doc = StyledDocument('<ul><li id="a">x</li></ul>');
    expect(doc.engine.markerOf(doc.byId('a')), isNull);
  });

  test('a class change restyles the marker', () {
    final doc = StyledDocument(
      '<ul><li id="a">x</li></ul>',
      extraCss: '.hot::marker { color: red }',
    );
    expect(doc.engine.markerOf(doc.byId('a')), isNull);
    doc.arena.setAttribute(doc.byId('a'), Atoms.classAttr, 'hot');
    doc.engine.resolveDirty();
    expect(doc.engine.markerOf(doc.byId('a'))?.style.color, 0xFFFF0000);
    doc.arena.setAttribute(doc.byId('a'), Atoms.classAttr, '');
    doc.engine.resolveDirty();
    expect(doc.engine.markerOf(doc.byId('a')), isNull);
  });
}
