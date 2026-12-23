import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_svg/engine.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> pixels(void Function(ui.Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(100, 100);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data?.buffer.asUint8List() ?? Uint8List(0);
}

/// The pixels of which some channel differs by more than antialiasing may.
int differing(Uint8List a, Uint8List b) {
  var count = 0;
  for (var at = 0; at < a.length; at += 4) {
    final differs = [
      for (var channel = 0; channel < 4; channel++)
        (a[at + channel] - b[at + channel]).abs() > 48,
    ].contains(true);
    if (differs) count++;
  }
  return count;
}

void main() {
  const box = ui.Rect.fromLTWH(20, 25, 60, 50);
  final outlines = <String, SvgOutline>{
    'a rectangle': SvgRectOutline(ui.RRect.fromRectXY(box, 0, 0)),
    'a rounded rectangle': SvgRectOutline(ui.RRect.fromRectXY(box, 12, 8)),
    'an ellipse': const SvgOvalOutline(box),
  };

  for (final MapEntry(key: name, value: outline) in outlines.entries) {
    test('$name is drawn as its path is, filled and stroked', () async {
      expect(outline.bounds, box);
      final paints = [
        ui.Paint(),
        for (final join in ui.StrokeJoin.values)
          ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 14
            ..strokeJoin = join,
      ];
      for (final paint in paints) {
        final direct = await pixels((canvas) => outline.draw(canvas, paint));
        final byPath = await pixels(
          (canvas) => canvas.drawPath(outline.path, paint),
        );
        expect(direct.any((channel) => channel != 0), isTrue);
        expect(differing(direct, byPath), 0, reason: '$paint');
      }
    });
  }

  test('a miter limit too low for a corner cuts it in both', () async {
    final outline = SvgRectOutline(ui.RRect.fromRectXY(box, 0, 0));
    final paint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeMiterLimit = 1;
    final direct = await pixels((canvas) => outline.draw(canvas, paint));
    final byPath = await pixels(
      (canvas) => canvas.drawPath(outline.path, paint),
    );
    expect(differing(direct, byPath), 0);
  });

  test('a rect with dashes and one filled by a gradient still draw', () async {
    final image = SvgImage.parse(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<linearGradient id="g"><stop stop-color="#0f0"/>'
      '<stop offset="1" stop-color="#0f0"/></linearGradient>'
      '<rect x="20" y="20" width="60" height="60" fill="url(#g)" '
      'stroke="#f00" stroke-width="10" stroke-dasharray="20 20"/></svg>',
    );
    final drawn = await pixels(
      (canvas) => image?.paint(canvas, const ui.Rect.fromLTWH(0, 0, 100, 100)),
    );
    int alphaAt(int x, int y) => drawn[(y * 100 + x) * 4 + 3];
    final middle = drawn.sublist((50 * 100 + 50) * 4).sublist(0, 4);
    expect(middle, [0, 255, 0, 255]);
    final top = [for (var x = 25; x < 75; x++) alphaAt(x, 17)];
    expect(top, contains(255), reason: 'a dash');
    expect(top, contains(0), reason: 'a gap');
  });
}
