import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A picture with no ratio of its own, such as an image with an empty alt
// and no source, takes the height its aspect-ratio gives its width, as
// Chrome sizes it, in a block, a grid or a flex container. It was 0 tall:
// lego.com's card pictures wait for a source that never loads, and Chrome
// still keeps their 1.444/1 boxes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('aspect-ratio sizes a picture with no ratio of its own', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<style>img{aspect-ratio:2/1} div{width:200px}</style>'
      '<div><img alt="" id="a" style="display:block;width:100%"></div>'
      '<div style="display:grid"><img alt="" id="b" style="width:100px">'
      '</div>'
      '<div style="display:flex"><img alt="" id="c" style="width:100%">'
      '</div>'
      '<div style="display:grid"><img alt="" id="d"></div>',
    );
    expect(doc.rect('a'), [0, 0, 200, 100]);
    expect(doc.rect('b'), [0, 100, 100, 50]);
    expect(doc.rect('c'), [0, 150, 200, 100]);
    // Without a width it has nothing to take a height from.
    expect(doc.rect('d'), [0, 250, 0, 0]);
  });
}
