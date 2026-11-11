import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolutely positioned box inside an inline box that holds nothing
// else, so takes no line, is drawn where its insets put it, as Chrome
// draws it: the guardian's carousel arrow, a positioned box in an empty
// span. It was laid out but never drawn.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String inner) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div id="box">$inner</div>',
      css:
          'body { margin: 0; background: white } #box { position: relative; '
          'width: 100px; height: 40px } .a { position: absolute; top: 0; '
          'right: 0; width: 20px; height: 20px; background: rgb(255, 0, 0) }',
      width: 100,
      height: 40,
    ),
    width: 100,
    height: 40,
  );

  test('a positioned box in an empty span is drawn', () async {
    final pixels = await render('<span><div class="a"></div></span>');
    expect(pixels.at(90, 10), 0xFFFF0000);
    expect(pixels.at(70, 10), 0xFFFFFFFF);
  });

  test('so is one two inline boxes deep', () async {
    final pixels = await render('<span><b><i class="a"></i></b></span>');
    expect(pixels.at(90, 10), 0xFFFF0000);
  });
}
