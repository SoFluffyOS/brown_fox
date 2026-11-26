import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

const int green = 0xFF00FF00;
const int white = 0xFFFFFFFF;

void main() {
  test('a circle with a negative radius draws nothing', () async {
    final px = await renderSvg(
      svg('<circle cx="50" cy="50" r="-30" fill="#00ff00"/>'),
    );
    expect(px.at(50, 50), white);
  });

  test('a length with a unit it does not know is an error, and units are '
      'read in any case', () async {
    final px = await renderSvg(
      svg(
        '<rect x="10" y="10" width="44mmx" height="80" fill="#00ff00"/>'
        '<rect x="0" y="0" width="80Q" height="10q" fill="#00ff00"/>',
      ),
    );
    expect(px.at(30, 50), white);
    // 80Q is 20 mm, 75.6 pixels.
    expect(px.at(70, 5), green);
    expect(px.at(78, 5), white);
  });

  test('vw, vh, vmin and vmax are of the size the picture is shown at in '
      'CSS pixels, not of its user space', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" '
      'viewBox="0 0 100 50">'
      '<rect width="25vw" height="10vh" fill="#00ff00"/>'
      '<rect y="20" width="10vmax" height="10vmin" fill="#00ff00"/></svg>',
      width: 200,
      height: 100,
    );
    // 25vw is 50 user units, 100 pixels; 10vh 10 units, 20 pixels.
    expect(px.at(90, 10), green);
    expect(px.at(110, 10), white);
    expect(px.at(10, 25), white);
    // 10vmax 20 units, 10vmin 10 units, from 20 down.
    expect(px.at(35, 45), green);
    expect(px.at(45, 45), white);
    expect(px.at(35, 65), white);
  });

  test('a <style> of a type other than text/css is not read', () async {
    final px = await renderSvg(
      svg(
        '<style type="no-a-css">.a { fill: red }</style>'
        '<style type="Text/CSS">.b { fill: #00ff00 }</style>'
        '<rect class="a" width="50" height="50" fill="#00ff00"/>'
        '<rect class="b" x="50" width="50" height="50" fill="red"/>',
      ),
    );
    expect(px.at(25, 25), green);
    expect(px.at(75, 25), green);
  });

  test('the width and height of a rect may come from CSS, which outranks '
      'the attributes', () async {
    final px = await renderSvg(
      svg(
        '<style>#b { width: 30px }</style>'
        '<rect id="a" width="20" style="height: 40px" fill="#00ff00"/>'
        '<rect id="b" x="50" width="10" height="10%" fill="#00ff00"/>',
      ),
    );
    expect(px.at(10, 30), green);
    expect(px.at(10, 45), white);
    expect(px.at(75, 5), green);
    expect(px.at(75, 15), white);
  });

  test('a points list with something other than numbers in it draws '
      'nothing', () async {
    final px = await renderSvg(
      svg(
        '<polygon points="0 0 100 0 0 100 text" fill="red"/>'
        '<polygon points="0,100 100-100 100 100" fill="#00ff00"/>',
      ),
    );
    expect(px.at(20, 20), white);
    expect(px.at(80, 80), green);
  });

  test('paint-order paints the stroke under the fill when it comes first, '
      'and a part named twice is an error', () async {
    final px = await renderSvg(
      svg(
        '<rect x="20" y="10" width="60" height="30" fill="#00ff00" '
        'stroke="red" stroke-width="10" paint-order="stroke"/>'
        '<rect x="20" y="60" width="60" height="30" fill="#00ff00" '
        'stroke="red" stroke-width="10" paint-order="stroke stroke"/>',
      ),
    );
    // Inside the edge, the fill covers the inner half of the stroke.
    expect(px.at(22, 25), green);
    expect(px.at(22, 75), 0xFFFF0000);
  });

  test('shapes in shape-rendering crispEdges or optimizeSpeed are drawn '
      'without anti-aliasing, as Chrome draws them', () async {
    // A rect from 10.5 to 30.5 covers half of the pixels along its edges.
    final px = await renderSvg(
      svg(
        '<g shape-rendering="crispEdges">'
        '<rect x="10.5" y="10.5" width="20" height="20" fill="#00ff00"/>'
        '<rect x="40.5" y="10.5" width="20" height="20" fill="none" '
        'stroke="#00ff00" stroke-width="3" shape-rendering="optimizeSpeed"/>'
        '<rect x="70.5" y="10.5" width="20" height="20" fill="#00ff00" '
        'shape-rendering="geometricPrecision"/></g>',
      ),
    );
    bool solid(int x, int y) => px.at(x, y) == green || px.at(x, y) == white;
    for (var y = 9; y < 33; y++) {
      expect(solid(10, y), isTrue, reason: 'crisp fill row $y');
      expect(solid(39, y), isTrue, reason: 'crisp stroke row $y');
    }
    expect(solid(70, 20), isFalse);
  });
}
