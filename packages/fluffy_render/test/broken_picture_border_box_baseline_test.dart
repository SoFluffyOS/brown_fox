import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load, shows no alt text and is given a height under
// `box-sizing: border-box` stands that height below the top of its content,
// not on the bottom of its content box: Chrome's fallback box is as tall as
// the height given, whatever the padding and border take from it (probe
// t1103 c / e / l). Under `content-box` the two agree.
void main() {
  double offset(String style) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add(
      'body { margin: 0; font: 16px/20px sans-serif } '
      '#b { display: inline-block; width: 1px; height: 0 }',
    );
    document.loadString(
      '<!DOCTYPE html><div><span id="b"></span><img id="i" '
      'src="missing.png" style="$style"></div>',
    );
    document.pump(800, 600);
    return document.layout.y(document.byId('b')) -
        document.layout.y(document.byId('i'));
  }

  const edges = 'padding:5px;border:3px solid';

  test('a border-box height stands below the content top', () {
    expect(
      offset('width:80px;height:40px;$edges;box-sizing:border-box'),
      8 + 40,
    );
  });

  test('with a ratio, and cut by a max-height', () {
    expect(
      offset('aspect-ratio:2/1;height:40px;$edges;box-sizing:border-box'),
      8 + 40,
    );
    expect(
      offset(
        'aspect-ratio:2/1;height:40px;max-height:30px;$edges;'
        'box-sizing:border-box',
      ),
      8 + 30,
    );
  });

  test('a height attribute gives the height as CSS does', () {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add(
      'body { margin: 0; font: 16px/20px sans-serif } '
      '#b { display: inline-block; width: 1px; height: 0 }',
    );
    document.loadString(
      '<!DOCTYPE html><div><span id="b"></span><img id="i" '
      'src="missing.png" width="80" height="40" '
      'style="$edges;box-sizing:border-box"></div>',
    );
    document.pump(800, 600);
    expect(
      document.layout.y(document.byId('b')) -
          document.layout.y(document.byId('i')),
      8 + 40,
    );
  });

  test('a content-box height is its content box', () {
    expect(offset('width:80px;height:40px;$edges'), 8 + 40);
  });
}
