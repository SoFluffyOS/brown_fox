import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  double heightOf(StyledDocument doc, String id) =>
      doc.styleOfId(id).pxOf(Prop.height);

  test('lh is the line height of the element, rlh the root\'s', () {
    final doc = StyledDocument(
      '<style>html{line-height:25px} div{height:1lh;width:2rlh}</style>'
      '<div id=n style="font-size:15px;line-height:1.5"></div>'
      '<div id=l style="line-height:22px"></div>'
      '<div id=p style="font-size:13px;line-height:150%"></div>'
      '<div id=c style="line-height:10px;height:calc(2lh + 1px)"></div>'
      '<div id=m style="font-size:14px;line-height:20px;height:auto;min-height:1lh"></div>',
    );
    expect(heightOf(doc, 'n'), 22.5);
    expect(heightOf(doc, 'l'), 22);
    expect(heightOf(doc, 'p'), 19.5);
    expect(heightOf(doc, 'c'), 21);
    expect(doc.styleOfId('m').pxOf(Prop.minHeight), 20);
    expect(doc.styleOfId('l').pxOf(Prop.width), 50);
  });

  test('lh in line-height and font-size is the parent\'s line height', () {
    final doc = StyledDocument(
      '<div style="line-height:10px">'
      '<p id=f style="font-size:1lh;height:1lh;margin:0"></p></div>'
      '<div style="line-height:18px"><p id=l style="line-height:2lh;height:1lh"></p></div>',
    );
    expect(doc.styleOfId('f').fontSize, 10);
    expect(heightOf(doc, 'f'), 10);
    expect(heightOf(doc, 'l'), 36);
  });

  test('lh under a normal line height is the font\'s, when it is measured', () {
    final doc = StyledDocument(
      '<div id=n style="font-size:20px;height:1lh"></div>',
    );
    expect(heightOf(doc, 'n'), 24);
  });
}
