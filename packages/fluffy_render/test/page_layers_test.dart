import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _width = 200;
const _height = 120;

Future<Pixels> _raster(void Function(ui.Canvas canvas) paint) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, _width.toDouble(), _height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  paint(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return Pixels(_width, _height, data ?? ByteData(0));
}

/// Paints [document] through [tiles], as the view does every frame.
Future<Pixels> _throughTiles(
  FluffyDocument document,
  PageTiles tiles,
  HtmlPainter painter,
) => _raster(
  (canvas) => tiles.paint(
    canvas,
    ui.Rect.fromLTWH(0, 0, _width.toDouble(), _height.toDouble()),
    painter: painter,
    changes: document.changeCount,
    repaints: document.repaintCount,
    zoom: 1,
  ),
);

int _differing(Pixels a, Pixels b) {
  var count = 0;
  for (var y = 0; y < a.height; y++) {
    for (var x = 0; x < a.width; x++) {
      if (a.at(x, y) != b.at(x, y)) count++;
    }
  }
  return count;
}

const _keyframes =
    '@keyframes slide { from { transform: translateX(0px) } '
    'to { transform: translateX(100px) } }'
    '@keyframes fade { from { opacity: 1 } to { opacity: 0.2 } }'
    '.box { width: 20px; height: 20px; background: #0a0 }'
    '.slide { animation: slide 1s linear infinite }'
    '.fade { animation: fade 1s linear infinite }';

/// Frames of the animations on [html], each painted through the tiles and
/// directly; returns how many frames recorded the page again.
Future<int> _frames(String html, {String css = ''}) async {
  final document = layoutHtml(html, css: '$_keyframes$css', width: 200);
  document.animations.tick(0);
  document.pump(_width.toDouble(), _height.toDouble());
  final tiles = PageTiles();
  final painter = HtmlPainter(document, showScrollbars: false);
  await _throughTiles(document, tiles, painter);
  final recordedAtStart = tiles.recorded;
  for (final time in [250.0, 500.0, 900.0]) {
    document.animations.tick(time);
    document.notifyTick();
    final shown = await _throughTiles(document, tiles, painter);
    final direct = await renderPixels(
      document,
      width: _width,
      height: _height,
      showScrollbars: false,
    );
    expect(_differing(shown, direct), 0, reason: 'at $time ms');
  }
  tiles.dispose();
  return tiles.recorded - recordedAtStart;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('animated boxes move without the page being recorded again', () async {
    final again = await _frames(
      '<p>text before</p><div class="box slide"></div>'
      '<div class="box fade"></div><p>text after</p>',
    );
    expect(again, 0);
  });

  test('a box over the animated one stays on top of it', () async {
    final again = await _frames(
      '<div class="box slide" style="position:absolute;top:0;left:0"></div>'
      '<div style="position:absolute;top:5px;left:40px;width:30px;'
      'height:10px;background:#00f"></div>',
    );
    expect(again, 0);
  });

  test('an animated box inside a clip keeps the clip', () async {
    final again = await _frames(
      '<div style="width:60px;height:30px;overflow:hidden">'
      '<div class="box slide"></div></div>',
    );
    expect(again, 0);
  });

  test('an animated box inside a layer is recorded again', () async {
    final again = await _frames(
      '<div style="opacity:0.5"><div class="box slide"></div></div>',
    );
    expect(again, greaterThan(0));
  });

  test('an animated box inside another is recorded again', () async {
    final again = await _frames(
      '<div class="box fade" style="width:150px">'
      '<div class="box slide"></div></div>',
    );
    expect(again, greaterThan(0));
  });
}
