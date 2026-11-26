import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('writing-mode and text-orientation are inherited keywords', () {
    final doc = StyledDocument(
      '<div id="d"><p id="p">x</p></div><div id="e"></div><div id="f"></div>',
      extraCss:
          '#d { writing-mode: vertical-rl; text-orientation: upright } '
          '#e { writing-mode: bogus } #f { writing-mode: sideways-lr }',
    );
    expect(doc.styleOfId('d').writingMode, Kw.verticalRl);
    expect(doc.styleOfId('p').writingMode, Kw.verticalRl);
    expect(doc.styleOfId('p').keywordOf(Prop.textOrientation), Kw.upright);
    expect(doc.styleOfId('e').writingMode, Kw.horizontalTb);
    expect(doc.styleOfId('e').writesVertically, isFalse);
    expect(doc.styleOfId('f').writingMode, Kw.sidewaysLr);
    expect(doc.engine.usesVerticalWriting, isTrue);
  });

  test('text-combine-upright is an inherited keyword', () {
    final doc = StyledDocument(
      '<div id="d"><b id="b">12</b></div><div id="e"></div>',
      extraCss:
          '#d { text-combine-upright: all } '
          '#e { text-combine-upright: digits 2 }',
    );
    expect(doc.styleOfId('d').keywordOf(Prop.textCombineUpright), Kw.all);
    expect(doc.styleOfId('b').keywordOf(Prop.textCombineUpright), Kw.all);
    expect(doc.styleOfId('e').keywordOf(Prop.textCombineUpright), Kw.none);
  });

  test('a style read under other names keeps its values', () {
    final doc = StyledDocument(
      '<div id="d"></div>',
      extraCss: '#d { width: 10px; height: 20px }',
    );
    final pool = doc.engine.pool;
    final from = [for (var prop = 0; prop < Prop.count; prop++) prop];
    from[Prop.width] = Prop.height;
    from[Prop.height] = Prop.width;
    final id = doc.arena.styleId[doc.byId('d')];
    final turned = pool[pool.permuted(id, from)];
    expect(turned.pxOf(Prop.width), 20);
    expect(turned.pxOf(Prop.height), 10);
    expect(pool.permuted(id, from), pool.permuted(id, from));
  });
}
