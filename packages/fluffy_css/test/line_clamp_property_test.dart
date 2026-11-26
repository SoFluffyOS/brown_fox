import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  const clamp = '-webkit-box-orient:vertical;-webkit-line-clamp:2';

  test('a vertical -webkit-box with a line clamp is a flow root cut to it', () {
    final doc = StyledDocument(
      '<div id=c style="display:-webkit-box;$clamp"></div>'
      '<span id=i style="display:-webkit-inline-box;$clamp"></span>'
      '<div id=h style="display:-webkit-box;-webkit-line-clamp:2"></div>'
      '<div id=b style="display:block;$clamp"></div>'
      '<div id=n style="display:-webkit-box;-webkit-box-orient:vertical"></div>',
    );
    final box = doc.styleOfId('c');
    expect(box.keywordOf(Prop.display), Kw.flowRoot);
    expect(box.lineClamp, 2);
    expect(box.numberOf(Prop.webkitLineClamp), 2);
    final inline = doc.styleOfId('i');
    expect(inline.keywordOf(Prop.display), Kw.inlineBlock);
    expect(inline.lineClamp, 2);
    final horizontal = doc.styleOfId('h');
    expect(horizontal.keywordOf(Prop.display), Kw.webkitBox);
    expect(horizontal.display, Kw.flex);
    expect(horizontal.lineClamp, 0);
    expect(doc.styleOfId('b').lineClamp, 0);
    expect(doc.styleOfId('b').numberOf(Prop.webkitLineClamp), 2);
    final unclamped = doc.styleOfId('n');
    expect(unclamped.keywordOf(Prop.display), Kw.webkitBox);
    expect(unclamped.kindOf(Prop.webkitLineClamp), ValueKind.none);
    expect(unclamped.keywordOf(Prop.webkitBoxOrient), Kw.vertical);
  });

  test('-webkit-line-clamp takes none or a whole number of at least one', () {
    final doc = StyledDocument(
      '<div id=z style="-webkit-line-clamp:3;-webkit-line-clamp:0"></div>'
      '<div id=f style="-webkit-line-clamp:3;-webkit-line-clamp:1.5"></div>'
      '<div id=o style="-webkit-box-orient:block-axis"></div>',
    );
    expect(doc.styleOfId('z').numberOf(Prop.webkitLineClamp), 3);
    expect(doc.styleOfId('f').numberOf(Prop.webkitLineClamp), 3);
    expect(doc.styleOfId('o').keywordOf(Prop.webkitBoxOrient), Kw.vertical);
  });
}
