import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Eight copies of [child] in one box, the page laid out 600px wide.
String _page(String child) =>
    '<div id="holder" style="position:relative">'
    '${List.filled(8, child).join()}</div>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The box holding each transformed child records how far the child
  // reaches, and how far what it holds in flow reaches when out-of-flow
  // boxes in it reach further: one transform serves all four edges. A
  // holder of absolute boxes records its overflow again once they are
  // placed, so their transforms are worked out twice a layout.
  const children = {
    'blocks': (
      '<div style="height:10px;transform:rotate(10deg)">x</div>',
      8,
    ),
    'blocks holding an absolute box past them': (
      '<div style="height:10px;transform:scale(1.5)">'
          '<div style="position:absolute;left:500px;width:20px;height:20px">'
          '</div></div>',
      16,
    ),
    'inline blocks': (
      '<span style="display:inline-block;transform:translateX(4px)">x'
          '</span> ',
      8,
    ),
    'inline blocks holding an absolute box past them': (
      '<span style="display:inline-block;transform:skewX(10deg)">x'
          '<span style="position:absolute;left:500px;width:9px;height:9px">'
          '</span></span> ',
      16,
    ),
    'absolute boxes': (
      '<div style="position:absolute;top:0;transform:translateY(4px)">x'
          '</div>',
      16,
    ),
  };

  group('each transform is worked out once for the overflow it adds', () {
    children.forEach((name, page) {
      final (child, transforms) = page;
      test(name, () {
        final document = layoutHtml(_page(child), width: 600);
        expect(document.layout.boxTransforms, transforms);
      });
    });
  });

  test('a rotated box adds where it is drawn to its holder\'s overflow', () {
    final document = layoutHtml(
      '<div id="holder" style="width:100px;height:20px">'
      '<div style="width:100px;height:20px;transform:rotate(90deg)"></div>'
      '</div>',
      width: 600,
    );
    final engine = document.layout;
    final holder = document.byId('holder');
    expect(engine.store.overflowBottom[holder], closeTo(60, 0.01));
    expect(engine.store.overflowRight[holder], closeTo(100, 0.01));
  });
}
