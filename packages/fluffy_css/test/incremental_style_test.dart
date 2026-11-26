import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String _rows(int count) {
  final out = StringBuffer('<div id="top">');
  for (var index = 0; index < count; index++) {
    out.write(
      '<div class="row" id="r$index"><span class="cell">c$index</span></div>',
    );
  }
  out.write('</div>');
  return out.toString();
}

/// Changes a class and restyles; returns how many elements were styled.
int _restyleAfterClass(StyledDocument doc, String id, String value) {
  final node = doc.byId(id);
  doc.arena.setAttribute(node, Atoms.classAttr, value);
  doc.engine.stats.reset();
  doc.engine.resolveDirty();
  return doc.engine.stats.nodesStyled;
}

void main() {
  group('relational selectors restyle only what they can reach', () {
    test('a :has() on the subject follows a descendant change', () {
      final doc = StyledDocument(
        _rows(500),
        extraCss: '.row:has(.on) { color: red } .row { color: blue }',
      );
      expect(doc.styleOfId('r7').color, 0xFF0000FF);
      final styled = _restyleAfterClass(doc, 'r7', 'row');
      expect(styled, lessThan(50));
      final cell = doc.arena.firstChildIdx[doc.byId('r7')];
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell on');
      doc.engine.stats.reset();
      doc.engine.resolveDirty();
      expect(doc.engine.stats.nodesStyled, lessThan(50));
      expect(doc.styleOfId('r7').color, 0xFFFF0000);
      expect(doc.styleOfId('r8').color, 0xFF0000FF);
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('r7').color, 0xFF0000FF);
    });

    test('a :has() with a sibling argument follows an earlier sibling', () {
      final doc = StyledDocument(
        _rows(500),
        extraCss: '.row:has(+ .go) { color: red }',
      );
      expect(doc.styleOfId('r4').color, isNot(0xFFFF0000));
      final styled = _restyleAfterClass(doc, 'r5', 'row go');
      expect(styled, lessThan(50));
      expect(doc.styleOfId('r4').color, 0xFFFF0000);
      expect(doc.styleOfId('r6').color, isNot(0xFFFF0000));
      _restyleAfterClass(doc, 'r5', 'row');
      expect(doc.styleOfId('r4').color, isNot(0xFFFF0000));
    });

    test('a :has() that styles descendants restyles only that subtree', () {
      final doc = StyledDocument(
        _rows(500),
        extraCss: '.row:has(.on) .cell { color: red }',
      );
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell on');
      doc.engine.stats.reset();
      doc.engine.resolveDirty();
      expect(doc.engine.stats.nodesStyled, lessThan(50));
      expect(doc.styleOf(cell).color, 0xFFFF0000);
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell');
      doc.engine.resolveDirty();
      expect(doc.styleOf(cell).color, isNot(0xFFFF0000));
    });

    test('a nested :not(:has()) on an ancestor is followed too', () {
      final doc = StyledDocument(
        _rows(500),
        extraCss: '.row:not(:has(.on)) .cell { color: red }',
      );
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      expect(doc.styleOf(cell).color, 0xFFFF0000);
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell on');
      doc.engine.stats.reset();
      doc.engine.resolveDirty();
      expect(doc.engine.stats.nodesStyled, lessThan(50));
      expect(doc.styleOf(cell).color, isNot(0xFFFF0000));
    });

    test('a has-context answer that did not change leaves the subtree', () {
      final doc = StyledDocument(
        _rows(500),
        extraCss: 'div:has(.on) .cell { color: red }',
      );
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell other');
      doc.engine.stats.reset();
      doc.engine.resolveDirty();
      // The ancestors are recomputed, but none changes its answer, so the
      // other 499 rows are not touched.
      expect(doc.engine.stats.nodesStyled, lessThan(10));
    });

    test('a sibling combinator restyles only the following siblings', () {
      final doc = StyledDocument(
        _rows(500),
        extraCss: '.on + .row { color: red }',
      );
      final styled = _restyleAfterClass(doc, 'r100', 'row on');
      expect(styled, lessThan(450));
      expect(doc.styleOfId('r101').color, 0xFFFF0000);
      expect(doc.styleOfId('r102').color, isNot(0xFFFF0000));
      _restyleAfterClass(doc, 'r100', 'row');
      expect(doc.styleOfId('r101').color, isNot(0xFFFF0000));
    });

    test('a sibling relation that styles descendants reaches them', () {
      final doc = StyledDocument(
        _rows(20),
        extraCss: '.on + .row .cell { color: red }',
      );
      final styled = _restyleAfterClass(doc, 'r4', 'row on');
      expect(styled, lessThan(40));
      final cell = doc.arena.firstChildIdx[doc.byId('r5')];
      expect(doc.styleOf(cell).color, 0xFFFF0000);
      _restyleAfterClass(doc, 'r4', 'row');
      expect(doc.styleOf(cell).color, isNot(0xFFFF0000));
    });
  });
}
