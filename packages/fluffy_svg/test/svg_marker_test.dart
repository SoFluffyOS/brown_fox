import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg markers', () {
    test('start, mid and end markers stand on the vertices', () async {
      final px = await renderSvg(
        svg(
          '<marker id="m" markerUnits="userSpaceOnUse" markerWidth="10" '
          'markerHeight="10" refX="5" refY="5">'
          '<rect width="10" height="10" fill="#ff0000"/></marker>'
          '<polyline points="20,20 50,20 80,20" fill="none" stroke="none" '
          'marker-start="url(#m)" marker-mid="url(#m)" marker-end="url(#m)"/>',
        ),
      );
      expect(px.at(20, 20), 0xFFFF0000);
      expect(px.at(50, 20), 0xFFFF0000);
      expect(px.at(80, 20), 0xFFFF0000);
      expect(px.at(35, 20), 0xFFFFFFFF);
    });

    test('orient auto turns the marker along the path', () async {
      final px = await renderSvg(
        svg(
          '<marker id="m" markerUnits="userSpaceOnUse" markerWidth="20" '
          'markerHeight="6" refX="0" refY="3" orient="auto">'
          '<rect width="20" height="6" fill="#0000ff"/></marker>'
          '<path d="M50 20 L50 80" stroke="none" marker-start="url(#m)"/>',
        ),
      );
      // Pointing down from (50, 20): it covers (50, 30), not (60, 20).
      expect(px.at(50, 30), 0xFF0000FF);
      expect(px.at(60, 21), 0xFFFFFFFF);
    });

    test('markerUnits strokeWidth scales by the stroke width', () async {
      final px = await renderSvg(
        svg(
          '<marker id="m" markerWidth="3" markerHeight="3" refX="1.5" '
          'refY="1.5"><rect width="3" height="3" fill="#00ff00"/></marker>'
          '<path d="M50 50 L90 50" stroke="#000000" stroke-width="10" '
          'stroke-opacity="0" marker-start="url(#m)"/>',
        ),
      );
      expect(px.at(36, 50), 0xFF00FF00);
      expect(px.at(64, 50), 0xFF00FF00);
      expect(px.at(50, 36), 0xFF00FF00);
    });
  });

  test('a marker whose rect has a negative height draws nothing, and the '
      'shape is drawn', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<marker id="m" markerWidth="32" markerHeight="32">'
      '<rect fill="red" width="100" height="-1"/></marker>'
      '<path fill="#008000" d="M10 10 h80 v80 h-80 z" '
      'marker-start="url(#m)"/></svg>',
    );
    expect(px.at(50, 50), 0xFF008000);
  });
}
