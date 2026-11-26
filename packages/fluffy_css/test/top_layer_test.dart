import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void _enter(StyledDocument doc, String id, int kind) {
  final node = doc.byId(id);
  doc.arena.topLayer.add(node, kind);
  doc.arena.stateFlags[node] |= StateFlags.topLayer;
  doc.arena.markDirty(node, DirtyFlags.style);
  doc.engine.resolveDirty();
}

void main() {
  test('a dialog is hidden until it is open and fixed once modal', () {
    final doc = StyledDocument(
      '<dialog id="d" open>x</dialog><dialog id="c">y</dialog>',
    );
    expect(doc.styleOfId('d').position, Kw.absolute);
    expect(doc.styleOfId('d').display, Kw.block);
    expect(doc.styleOfId('c').isDisplayNone, isTrue);
    _enter(doc, 'd', TopLayerKind.modal);
    expect(doc.styleOfId('d').position, Kw.fixed);
  });

  test(':modal and :popover-open follow the top layer', () {
    final doc = StyledDocument(
      '<dialog id="d" open>x</dialog><div id="p" popover>y</div>',
      extraCss: ':modal { color: red } :popover-open { color: blue }',
    );
    expect(doc.styleOfId('d').color, isNot(0xFFFF0000));
    expect(doc.styleOfId('p').isDisplayNone, isTrue);
    _enter(doc, 'd', TopLayerKind.modal);
    _enter(doc, 'p', TopLayerKind.popover);
    expect(doc.styleOfId('d').color, 0xFFFF0000);
    expect(doc.styleOfId('p').color, 0xFF0000FF);
    expect(doc.styleOfId('p').isDisplayNone, isFalse);
    expect(doc.styleOfId('p').position, Kw.fixed);
  });

  test('the top layer takes a static box out of the flow', () {
    final doc = StyledDocument(
      '<div id="a" popover style="position: static">x</div>',
    );
    _enter(doc, 'a', TopLayerKind.popover);
    expect(doc.styleOfId('a').position, Kw.absolute);
  });

  test('::backdrop is styled for elements of the top layer only', () {
    final doc = StyledDocument(
      '<dialog id="d" open>x</dialog><div id="p" popover>y</div>',
      extraCss: '#p::backdrop { background-color: green }',
    );
    expect(doc.engine.backdropOf(doc.byId('d')), isNull);
    _enter(doc, 'd', TopLayerKind.modal);
    _enter(doc, 'p', TopLayerKind.popover);
    expect(
      doc.engine.backdropOf(doc.byId('d'))?.style.backgroundColor,
      0x1A000000,
    );
    expect(
      doc.engine.backdropOf(doc.byId('p'))?.style.backgroundColor,
      0xFF008000,
    );
    doc.arena.topLayer.remove(doc.byId('p'));
    doc.arena.stateFlags[doc.byId('p')] &= ~StateFlags.topLayer;
    doc.arena.markDirty(doc.byId('p'), DirtyFlags.style);
    doc.engine.resolveDirty();
    expect(doc.engine.backdropOf(doc.byId('p')), isNull);
  });
}
