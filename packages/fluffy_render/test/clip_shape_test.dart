import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const int _red = 0xFFFF0000;
const int _white = 0xFFFFFFFF;

Future<Pixels> _render(String html) async {
  final doc = layoutHtml(html, css: 'body { margin: 0 }');
  return renderPixels(doc, width: 200, height: 100);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('clip: rect(0 0 0 0) hides an absolutely positioned box', () async {
    final px = await _render(
      '<div style="position:absolute;left:0;top:0;width:100px;height:50px;'
      'background:red;clip:rect(0 0 0 0)">text</div>',
    );
    expect(px.at(10, 10), _white);
    expect(px.at(90, 40), _white);
  });

  test('clip: rect() keeps the part it names', () async {
    final px = await _render(
      '<div style="position:absolute;left:0;top:0;width:100px;height:50px;'
      'background:red;clip:rect(0px, 50px, auto, 0px)"></div>',
    );
    expect(px.at(10, 10), _red);
    expect(px.at(90, 40), _white);
  });

  test('clip applies only to an absolutely positioned box', () async {
    final px = await _render(
      '<div style="width:100px;height:50px;background:red;clip:rect(0 0 0 0)"></div>',
    );
    expect(px.at(10, 10), _red);
  });

  test('clip-path: inset() cuts the border box', () async {
    final px = await _render(
      '<div style="width:100px;height:50px;background:red;'
      'clip-path:inset(0 50% 0 0)"></div>',
    );
    expect(px.at(10, 25), _red);
    expect(px.at(90, 25), _white);
  });

  test('clip-path: inset(50%) hides the box and what it holds', () async {
    final px = await _render(
      '<div style="width:100px;height:50px;background:red;clip-path:inset(50%)">'
      '<div style="position:absolute;left:0;top:0;width:20px;height:20px;background:red"></div></div>',
    );
    expect(px.at(5, 5), _white);
    expect(px.at(50, 25), _white);
  });

  test('clip-path: circle() leaves the corners out', () async {
    final px = await _render(
      '<div style="width:100px;height:100px;background:red;clip-path:circle(50%)"></div>',
    );
    expect(px.at(50, 50), _red);
    expect(px.at(3, 3), _white);
  });

  test('clip-path: polygon() draws a triangle', () async {
    final px = await _render(
      '<div style="width:100px;height:100px;background:red;'
      'clip-path:polygon(0 0, 100% 0, 0 100%)"></div>',
    );
    expect(px.at(10, 10), _red);
    expect(px.at(90, 90), _white);
  });
}
