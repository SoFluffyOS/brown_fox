import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `mix-blend-mode` lays a box over what is behind it in its stacking
/// context as its mode says, instead of covering it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const square = 'width:60px;height:60px';

  /// A red square under a square of [color] shifted 30px right and blended
  /// with [mode], over a white page.
  Future<Pixels> overRed(String mode, String color, {String extra = ''}) {
    final doc = layoutHtml(
      '<div style="$square;background:#f00"></div>'
      '<div style="$square;margin:-60px 0 0 30px;background:$color;'
      'mix-blend-mode:$mode;$extra"></div>',
      css: 'body { margin: 0; background: #fff }',
    );
    return renderPixels(doc, width: 100, height: 100);
  }

  test(
    'multiply darkens what is behind and keeps its colour over white',
    () async {
      final px = await overRed('multiply', '#0f0');
      expect(px.at(40, 30), 0xFF000000);
      expect(px.at(80, 30), 0xFF00FF00);
      expect(px.at(10, 30), 0xFFFF0000);
    },
  );

  test('screen lightens what is behind', () async {
    final px = await overRed('screen', '#00f');
    expect(px.at(40, 30), 0xFFFF00FF);
    expect(px.at(80, 30), 0xFFFFFFFF);
  });

  test('difference inverts white and cancels the same colour', () async {
    final px = await overRed('difference', '#f00');
    expect(px.at(40, 30), 0xFF000000);
    expect(px.at(80, 30), 0xFF00FFFF);
  });

  test('darken and lighten keep the darker and the lighter channels', () async {
    final dark = await overRed('darken', '#0ff');
    expect(dark.at(40, 30), 0xFF000000);
    final light = await overRed('lighten', '#0ff');
    expect(light.at(40, 30), 0xFFFFFFFF);
  });

  test('a mode that is not known leaves the box covering', () async {
    final px = await overRed('sparkle', '#0f0');
    expect(px.at(40, 30), 0xFF00FF00);
  });

  test('normal covers', () async {
    final px = await overRed('normal', '#0f0');
    expect(px.at(40, 30), 0xFF00FF00);
  });

  test('a half transparent box blends after its opacity applies', () async {
    final px = await overRed('multiply', '#0f0', extra: 'opacity:0.5');
    final color = px.at(40, 30);
    // Half of the multiplied black over the red.
    expect(color >> 16 & 0xFF, closeTo(0x80, 2));
    expect(color >> 8 & 0xFF, 0);
  });

  test('a box blends with the content of its stacking context', () async {
    final doc = layoutHtml(
      '<div style="$square;background:#f00"></div>'
      '<div style="position:relative;z-index:1;margin-top:-60px">'
      '<div style="$square;margin-left:30px;background:#0f0;'
      'mix-blend-mode:multiply"></div></div>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(doc, width: 100, height: 100);
    // The stacking context holds nothing else, so there is nothing to
    // multiply with.
    expect(px.at(40, 30), 0xFF00FF00);
  });

  test(
    'isolation: isolate keeps a blend inside it from the page behind',
    () async {
      final doc = layoutHtml(
        '<div style="$square;background:#f00"></div>'
        '<div style="isolation:isolate;margin-top:-60px">'
        '<div style="$square;margin-left:30px;background:#0f0;'
        'mix-blend-mode:multiply"></div></div>',
        css: 'body { margin: 0 }',
      );
      final px = await renderPixels(doc, width: 100, height: 100);
      expect(px.at(40, 30), 0xFF00FF00);
    },
  );

  test(
    'isolation: isolate blends the boxes inside it with each other',
    () async {
      final doc = layoutHtml(
        '<div style="isolation:isolate">'
        '<div style="$square;background:#f00"></div>'
        '<div style="$square;margin:-60px 0 0 30px;background:#0f0;'
        'mix-blend-mode:multiply"></div></div>',
        css: 'body { margin: 0 }',
      );
      final px = await renderPixels(doc, width: 100, height: 100);
      expect(px.at(40, 30), 0xFF000000);
    },
  );

  test(
    'a blended box nested in a blended box blends inside it first',
    () async {
      final doc = layoutHtml(
        '<div style="$square;background:#f00"></div>'
        '<div style="margin-top:-60px;mix-blend-mode:screen">'
        '<div style="$square;margin-left:30px;background:#00f"></div></div>',
        css: 'body { margin: 0 }',
      );
      final px = await renderPixels(doc, width: 100, height: 100);
      expect(px.at(40, 30), 0xFFFF00FF);
    },
  );

  test('over a page with no background of its own a blend has nothing to '
      'blend with', () async {
    final doc = layoutHtml(
      '<div style="$square;mix-blend-mode:difference;background:#0ff"></div>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(doc, width: 100, height: 100);
    expect(px.at(30, 30), 0xFF00FFFF);
  });

  /// A red square at the left behind (negative z-index) and a cyan square
  /// 30px right of it that multiplies; [extra] wraps them in a context.
  Future<Pixels> negative(
    String markup, {
    String css = 'body { margin: 0 }',
  }) {
    final doc = layoutHtml(markup, css: css);
    return renderPixels(doc, width: 100, height: 100);
  }

  const behind =
      'position:absolute;z-index:-1;left:0;top:0;width:60px;height:60px;'
      'background:#f00';
  const blender =
      'width:60px;height:60px;margin-left:30px;background:#0ff;'
      'mix-blend-mode:multiply';

  test(
    'a box blends with the negative z-index boxes of the root context',
    () async {
      final px = await negative(
        '<div style="$behind"></div><div style="$blender"></div>',
        css: 'body { margin: 0; background: #fff }',
      );
      expect(px.at(40, 30), 0xFF000000);
      expect(px.at(80, 30), 0xFF00FFFF);
    },
  );

  test('over a page with no background the box blends with the negative '
      'z-index boxes of the root context', () async {
    final px = await negative(
      '<div style="$behind"></div><div style="$blender"></div>',
    );
    expect(px.at(40, 30), 0xFF000000);
    expect(px.at(80, 30), 0xFF00FFFF);
  });

  test('a box blends with the negative z-index boxes and the background of '
      'its own stacking context', () async {
    final px = await negative(
      '<div style="position:relative;z-index:0;height:60px;background:#ff0">'
      '<div style="$behind"></div><div style="$blender"></div></div>',
    );
    expect(px.at(10, 30), 0xFFFF0000);
    expect(px.at(40, 30), 0xFF000000);
    expect(px.at(80, 30), 0xFF00FF00);
  });

  test('a box deeper in a stacking context blends with its negative z-index '
      'boxes', () async {
    final px = await negative(
      '<div style="isolation:isolate;height:60px"><div style="$behind"></div>'
      '<div><div style="$blender"></div></div></div>',
    );
    expect(px.at(40, 30), 0xFF000000);
  });

  test('a positioned box blends with the negative z-index boxes of its '
      'context', () async {
    final px = await negative(
      '<div style="isolation:isolate;height:60px"><div style="$behind"></div>'
      '<div style="$blender;position:relative"></div></div>',
    );
    expect(px.at(40, 30), 0xFF000000);
  });

  test('a box blends with the negative z-index boxes inside a clipping '
      'context', () async {
    final px = await negative(
      '<div style="position:relative;overflow:hidden;z-index:0;height:60px;'
      'width:100px"><div style="$behind"></div><div style="$blender"></div>'
      '</div>',
    );
    expect(px.at(40, 30), 0xFF000000);
  });
}
