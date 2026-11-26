import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('a corner keeps both radii of an ellipse', () {
    final doc = StyledDocument(
      '<div id="a" style="border-radius:40px/20px"></div>'
      '<div id="b" style="border-radius:10px 20px / 30px 40px 50px"></div>'
      '<div id="c" style="border-top-left-radius:50px 25%"></div>'
      '<div id="d" style="border-radius:12px"></div>',
    );
    final a = doc.styleOfId('a');
    expect(a.pxOf(Prop.borderTopLeftRadius), 40);
    expect(a.pxOf(Prop.borderTopLeftRadiusY), 20);
    expect(a.pxOf(Prop.borderBottomLeftRadiusY), 20);
    final b = doc.styleOfId('b');
    expect(b.pxOf(Prop.borderTopRightRadius), 20);
    expect(b.pxOf(Prop.borderBottomRightRadius), 10);
    expect(b.pxOf(Prop.borderTopLeftRadiusY), 30);
    expect(b.pxOf(Prop.borderTopRightRadiusY), 40);
    expect(b.pxOf(Prop.borderBottomRightRadiusY), 50);
    expect(b.pxOf(Prop.borderBottomLeftRadiusY), 40);
    final c = doc.styleOfId('c');
    expect(c.pxOf(Prop.borderTopLeftRadius), 50);
    expect(c.percentOf(Prop.borderTopLeftRadiusY), 25);
    // A circle's vertical radius is its horizontal one.
    final d = doc.styleOfId('d');
    expect(d.kindOf(Prop.borderTopLeftRadiusY), ValueKind.auto);
  });

  test('a later circle drops an earlier ellipse, and inherit takes both', () {
    final doc = StyledDocument(
      '<div id="p" style="border-radius:8px/4px">'
      '<div id="a" style="border-radius:40px/20px;border-top-left-radius:6px">'
      '</div><div id="b" style="border-radius:inherit"></div></div>',
    );
    final a = doc.styleOfId('a');
    expect(a.pxOf(Prop.borderTopLeftRadius), 6);
    expect(a.kindOf(Prop.borderTopLeftRadiusY), ValueKind.auto);
    expect(a.pxOf(Prop.borderTopRightRadiusY), 20);
    final b = doc.styleOfId('b');
    expect(b.pxOf(Prop.borderBottomRightRadiusY), 4);
  });

  test('pages cannot name the vertical radii', () {
    final doc = StyledDocument(
      '<div id="a" style="-internal-border-top-left-radius-y:9px"></div>',
    );
    expect(
      doc.styleOfId('a').kindOf(Prop.borderTopLeftRadiusY),
      ValueKind.auto,
    );
  });
}
