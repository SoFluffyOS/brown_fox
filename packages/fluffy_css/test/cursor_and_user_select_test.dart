import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('every cursor keyword browsers take is kept', () {
    const cursors = {
      'grabbing': Kw.grabbing,
      'zoom-in': Kw.zoomIn,
      'ns-resize': Kw.nsResize,
      'col-resize': Kw.colResize,
      'nwse-resize': Kw.nwseResize,
      'progress': Kw.progress,
      'none': Kw.none,
    };
    for (final MapEntry(key: name, value: keyword) in cursors.entries) {
      final doc = StyledDocument(
        '<div id="d"><span id="s">x</span></div>',
        extraCss: '#d { cursor: $name }',
      );
      expect(doc.styleOfId('d').keywordOf(Prop.cursor), keyword, reason: name);
      expect(doc.styleOfId('s').keywordOf(Prop.cursor), keyword, reason: name);
    }
  });

  test('a cursor with an image falls back to the keyword after it', () {
    final doc = StyledDocument(
      '<div id="d"></div>',
      extraCss: '#d { cursor: url(hand.png) 4 4, pointer }',
    );
    expect(doc.styleOfId('d').keywordOf(Prop.cursor), Kw.pointer);
  });

  test('user-select reaches the text inside, prefixed or not', () {
    final doc = StyledDocument(
      '<div id="d"><p id="p">x</p></div><div id="w"></div><div id="n"></div>',
      extraCss: '#d { user-select: none } #w { -webkit-user-select: none }',
    );
    expect(doc.styleOfId('d').keywordOf(Prop.userSelect), Kw.none);
    expect(doc.styleOfId('p').keywordOf(Prop.userSelect), Kw.none);
    expect(doc.styleOfId('w').keywordOf(Prop.userSelect), Kw.none);
    expect(doc.styleOfId('n').keywordOf(Prop.userSelect), Kw.auto);
  });
}
