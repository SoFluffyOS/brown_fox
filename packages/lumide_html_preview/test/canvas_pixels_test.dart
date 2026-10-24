import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late RecordingPreviewHost host;
  late PreviewSession session;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_canvas_pixels');
    host = RecordingPreviewHost();
    session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
  });

  tearDown(() {
    session.dispose();
    directory.deleteSync(recursive: true);
  });

  /// Runs [script] against a 100 by 60 canvas `c` with context `g` and
  /// returns what it logged.
  List<String> run(
    String script, {
    String attributes = 'width="100" height="60"',
  }) {
    session.reload(
      '<html><body style="margin:0"><canvas id="c" $attributes></canvas>'
      '<script>const c = document.getElementById("c"); const g = c.getContext("2d");'
      'const px = (x, y) => Array.from(g.getImageData(x, y, 1, 1).data).join(",");'
      '$script</script></body></html>',
    );
    expect(host.reports, isEmpty, reason: host.reports.join('\n'));
    return host.consoleLines;
  }

  group('ImageData', () {
    test('a plain fill reads back exactly', () {
      final lines = run(
        'g.fillStyle = "#ff0000"; g.fillRect(10, 10, 30, 20);'
        'console.log(px(20, 20), px(9, 20), px(40, 20), px(10, 10), px(39, 29));'
        'const d = g.getImageData(0, 0, 3, 2);'
        'console.log(d.width, d.height, d.data.length, d.data instanceof Uint8ClampedArray, d instanceof ImageData);',
      );
      expect(lines[0], '255,0,0,255 0,0,0,0 0,0,0,0 255,0,0,255 255,0,0,255');
      expect(lines[1], '3 2 24 true true');
    });

    test('translucent colours come back straight, not premultiplied', () {
      final lines = run(
        'g.fillStyle = "rgba(255, 0, 0, 0.5)"; g.fillRect(0, 0, 10, 10);'
        'g.fillStyle = "#0000ff"; g.globalAlpha = 0.5; g.fillRect(20, 0, 10, 10);'
        'console.log(px(5, 5), px(25, 5));',
      );
      expect(lines.single, '255,0,0,128 0,0,255,128');
    });

    test('createImageData and the constructor make transparent images', () {
      final lines = run(
        'const a = g.createImageData(4, 3); const b = new ImageData(2, 2);'
        'const raw = new Uint8ClampedArray(16); raw[0] = 9;'
        'const d = new ImageData(raw, 2);'
        'console.log(a.width, a.height, a.data.length, b.data.length, d.height, d.data[0], g.createImageData(a).width);'
        'try { new ImageData(0, 5); } catch (e) { console.log(e.name); }'
        'try { g.getImageData(0, 0, 0, 5); } catch (e) { console.log(e.name); }',
      );
      expect(lines, ['4 3 48 16 2 9 4', 'IndexSizeError', 'IndexSizeError']);
    });

    test('putImageData writes pixels back, ignoring alpha blending', () {
      final lines = run(
        'g.fillStyle = "#00ff00"; g.fillRect(0, 0, 100, 60);'
        'const d = g.createImageData(2, 2);'
        'for (let i = 0; i < 4; i++) { d.data[i * 4] = 200; d.data[i * 4 + 3] = 255; }'
        'd.data[3] = 128;'
        'g.putImageData(d, 10, 10);'
        'console.log(px(10, 10), px(11, 10), px(11, 11), px(12, 10), px(9, 10));',
      );
      expect(
        lines.single,
        '199,0,0,128 200,0,0,255 200,0,0,255 0,255,0,255 0,255,0,255',
      );
    });

    test('putImageData honours the dirty rectangle and negative origins', () {
      final lines = run(
        'const d = g.createImageData(4, 4); d.data.fill(255);'
        'g.putImageData(d, 10, 10, 1, 1, 2, 2);'
        'g.putImageData(d, -2, -2);'
        'console.log(px(10, 10), px(11, 11), px(12, 12), px(13, 13), px(0, 0), px(2, 2));',
      );
      expect(
        lines.single,
        '0,0,0,0 255,255,255,255 255,255,255,255 0,0,0,0 255,255,255,255 0,0,0,0',
      );
    });

    test('getImageData outside the canvas is transparent', () {
      final lines = run(
        'g.fillStyle = "#fff"; g.fillRect(0, 0, 100, 60);'
        'const d = g.getImageData(-1, -1, 2, 2);'
        'console.log(Array.from(d.data).join(","));',
      );
      expect(lines.single, '0,0,0,0,0,0,0,0,0,0,0,0,255,255,255,255');
    });

    test('reads survive a flattened display list and later drawing', () {
      final lines = run(
        'g.fillStyle = "#ff0000"; for (let i = 0; i < 2000; i++) { g.fillRect(i % 90, 0, 1, 10); }'
        'g.fillStyle = "#0000ff"; g.fillRect(0, 30, 20, 20);'
        'console.log(px(5, 5), px(10, 40));'
        'g.fillStyle = "#00ff00"; g.fillRect(0, 30, 5, 5);'
        'console.log(px(2, 32), px(5, 5));',
      );
      expect(lines, ['255,0,0,255 0,0,255,255', '0,255,0,255 255,0,0,255']);
    });

    test('a canvas that outgrew its CPU copy recovers after a clear', () {
      final lines = run(
        'g.fillStyle = "#f00"; for (let i = 0; i < 7000; i++) { g.fillRect(i % 90, 0, 1, 10); }'
        'g.clearRect(0, 0, 100, 60); g.fillStyle = "#00f"; g.fillRect(0, 0, 5, 5);'
        'console.log(px(2, 2), px(20, 5));',
      );
      expect(lines.single, '0,0,255,255 0,0,0,0');
    });

    test('a full clearRect empties the readback', () {
      final lines = run(
        'g.fillStyle = "#f00"; g.fillRect(0, 0, 100, 60); g.clearRect(0, 0, 100, 60);'
        'console.log(px(5, 5)); g.fillStyle = "#00f"; g.fillRect(0, 0, 2, 2); console.log(px(1, 1));',
      );
      expect(lines, ['0,0,0,0', '0,0,255,255']);
    });

    test('resizing the canvas wipes the readback', () {
      final lines = run(
        'g.fillStyle = "#f00"; g.fillRect(0, 0, 100, 60); c.width = 50;'
        'console.log(px(5, 5), g.getImageData(0, 0, 1, 1).data.length);',
      );
      expect(lines.single, '0,0,0,0 4');
    });

    test('a big ImageData is typed bytes, not boxed numbers', () {
      final lines = run(
        'const d = g.createImageData(1000, 1000); d.data[3999999] = 7;'
        'console.log(d.data.length, d.data.byteLength, d.data[3999999]);',
      );
      expect(lines.single, '4000000 4000000 7');
    });
  });

  group('paths', () {
    test('a triangle fills and strokes with joins and caps', () {
      final lines = run(
        'g.fillStyle = "#0f0"; g.beginPath(); g.moveTo(10, 10); g.lineTo(50, 10); g.lineTo(30, 40); g.closePath(); g.fill();'
        'g.strokeStyle = "#00f"; g.lineWidth = 4; g.beginPath(); g.moveTo(60, 30); g.lineTo(95, 30); g.stroke();'
        'console.log(px(30, 18), px(80, 30), px(80, 35), px(60, 30), px(59, 30));',
      );
      expect(
        lines.single,
        '0,255,0,255 0,0,255,255 0,0,0,0 0,0,255,255 0,0,0,0',
      );
    });

    test('round and square caps extend a line', () {
      final lines = run(
        'g.lineWidth = 10; g.lineCap = "square"; g.beginPath(); g.moveTo(20, 10); g.lineTo(40, 10); g.stroke();'
        'g.lineCap = "round"; g.beginPath(); g.moveTo(20, 30); g.lineTo(40, 30); g.stroke();'
        'g.lineCap = "butt"; g.beginPath(); g.moveTo(20, 50); g.lineTo(40, 50); g.stroke();'
        'console.log(px(16, 10).split(",")[3] != "0", px(16, 30).split(",")[3] != "0", px(16, 50).split(",")[3], px(11, 30).split(",")[3]);',
      );
      expect(lines.single, 'true true 0 0');
    });

    test('miter joins reach past the vertex, bevel joins do not', () {
      final lines = run(
        'g.lineWidth = 10; g.lineJoin = "miter"; g.beginPath(); g.moveTo(10, 40); g.lineTo(30, 10); g.lineTo(50, 40); g.stroke();'
        'g.lineJoin = "bevel"; g.beginPath(); g.moveTo(60, 40); g.lineTo(80, 10); g.lineTo(100, 40); g.stroke();'
        'console.log(px(30, 5).split(",")[3], px(80, 5).split(",")[3]);',
      );
      expect(lines.single, '255 0');
    });

    test('an arc fills a circle and antialiases its edge', () {
      final lines = run(
        'g.fillStyle = "#f0f"; g.beginPath(); g.arc(30, 30, 20, 0, Math.PI * 2); g.fill();'
        'const edge = g.getImageData(49, 30, 1, 1).data[3];'
        'console.log(px(30, 30), px(30, 11), px(5, 5), px(10, 10), edge > 0 && edge < 255);',
      );
      expect(lines.single, '255,0,255,255 255,0,255,255 0,0,0,0 0,0,0,0 true');
    });

    test('evenodd leaves holes and nonzero fills them', () {
      final lines = run(
        'g.fillStyle = "#f00"; g.beginPath(); g.rect(0, 0, 40, 40); g.rect(10, 10, 20, 20); g.fill("evenodd");'
        'g.beginPath(); g.rect(50, 0, 40, 40); g.rect(60, 10, 20, 20); g.fill();'
        'console.log(px(20, 20), px(5, 5), px(70, 20));',
      );
      expect(lines.single, '0,0,0,0 255,0,0,255 255,0,0,255');
    });

    test('clip limits later drawing', () {
      final lines = run(
        'g.beginPath(); g.rect(10, 10, 20, 20); g.clip();'
        'g.fillStyle = "#f00"; g.fillRect(0, 0, 100, 60);'
        'console.log(px(5, 5), px(20, 20), px(35, 20));'
        'g.restore();',
      );
      expect(lines.single, '0,0,0,0 255,0,0,255 0,0,0,0');
    });

    test('save and restore bring the clip back', () {
      final lines = run(
        'g.save(); g.beginPath(); g.rect(0, 0, 10, 10); g.clip(); g.fillStyle = "#f00"; g.fillRect(0, 0, 50, 50); g.restore();'
        'g.fillStyle = "#00f"; g.fillRect(20, 20, 5, 5);'
        'console.log(px(5, 5), px(15, 15), px(22, 22));',
      );
      expect(lines.single, '255,0,0,255 0,0,0,0 0,0,255,255');
    });

    test('setLineDash leaves gaps', () {
      final lines = run(
        'g.strokeStyle = "#000"; g.lineWidth = 4; g.setLineDash([10, 10]);'
        'g.beginPath(); g.moveTo(0, 10); g.lineTo(100, 10); g.stroke();'
        'console.log(px(5, 10), px(15, 10), px(25, 10), g.getLineDash().join(","));'
        'g.setLineDash([3]); console.log(g.getLineDash().join(","));',
      );
      expect(lines[0], '0,0,0,255 0,0,0,0 0,0,0,255 10,10');
      expect(lines[1], '3,3');
    });

    test('arcTo draws a rounded corner', () {
      final lines = run(
        'g.lineWidth = 2; g.beginPath(); g.moveTo(0, 1); g.arcTo(50, 1, 50, 51, 20); g.lineTo(50, 51); g.stroke();'
        'console.log(px(10, 1).split(",")[3], px(44, 6).split(",")[3] != "0", px(49, 2).split(",")[3], px(50, 40).split(",")[3] != "0");',
      );
      expect(lines.single, '255 true 0 true');
    });

    test('roundRect rounds its corners', () {
      final lines = run(
        'g.fillStyle = "#000"; g.beginPath(); g.roundRect(10, 10, 40, 30, 10); g.fill();'
        'g.beginPath(); g.roundRect(60, 10, 30, 30, [15, 0, 15, 0]); g.fill();'
        'console.log(px(10, 10), px(30, 25), px(20, 10), px(60, 10), px(89, 10), px(60, 39));',
      );
      expect(
        lines.single,
        '0,0,0,0 0,0,0,255 0,0,0,255 0,0,0,0 0,0,0,255 0,0,0,255',
      );
    });

    test('ellipse is rotated and counter-clockwise sweeps work', () {
      final lines = run(
        'g.fillStyle = "#000"; g.beginPath(); g.ellipse(50, 30, 30, 10, Math.PI / 2, 0, Math.PI * 2); g.fill();'
        'console.log(px(50, 50).split(",")[3], px(75, 30).split(",")[3]);',
      );
      expect(lines.single, '255 0');
    });

    test('closePath then lineTo continues from the subpath start', () {
      final lines = run(
        'g.lineWidth = 2; g.beginPath(); g.moveTo(10, 10); g.lineTo(30, 10); g.lineTo(30, 30); g.closePath(); g.lineTo(10, 40); g.stroke();'
        'console.log(px(10, 25).split(",")[3] != "0");',
      );
      expect(lines.single, 'true');
    });
  });

  group('Path2D', () {
    test('builds from an SVG string, another path and its own methods', () {
      final lines = run(
        'g.fillStyle = "#f00";'
        'const a = new Path2D("M10 10 h20 v20 h-20 z"); g.fill(a);'
        'const b = new Path2D(a); b.rect(50, 10, 10, 10); g.fill(b);'
        'const d = new Path2D(); d.moveTo(70, 10); d.lineTo(90, 10); d.lineTo(80, 30); d.closePath(); g.fill(d);'
        'console.log(px(20, 20), px(55, 15), px(80, 15), px(5, 5));',
      );
      expect(
        lines.single,
        '255,0,0,255 255,0,0,255 255,0,0,255 0,0,0,0',
      );
    });

    test('addPath takes a DOMMatrix', () {
      final lines = run(
        'g.fillStyle = "#00f"; const a = new Path2D(); a.rect(0, 0, 10, 10);'
        'const b = new Path2D(); b.addPath(a, new DOMMatrix([1, 0, 0, 1, 40, 20])); b.addPath(a);'
        'g.fill(b);'
        'console.log(px(45, 25), px(5, 5), px(20, 20));',
      );
      expect(lines.single, '0,0,255,255 0,0,255,255 0,0,0,0');
    });

    test('stroke and clip accept a Path2D', () {
      final lines = run(
        'const a = new Path2D(); a.moveTo(0, 10); a.lineTo(100, 10);'
        'g.lineWidth = 6; g.strokeStyle = "#000"; g.stroke(a);'
        'const clipPath = new Path2D(); clipPath.rect(0, 30, 20, 20); g.clip(clipPath);'
        'g.fillStyle = "#f00"; g.fillRect(0, 0, 100, 60);'
        'console.log(px(50, 10), px(10, 40), px(30, 40), px(10, 8));',
      );
      expect(lines.single, '0,0,0,255 255,0,0,255 0,0,0,0 0,0,0,255');
    });

    test('isPointInPath and isPointInStroke work with and without a path', () {
      final lines = run(
        'const a = new Path2D("M10 10 h20 v20 h-20 z");'
        'console.log(g.isPointInPath(a, 20, 20), g.isPointInPath(a, 40, 20), g.isPointInStroke(a, 10, 20), g.isPointInStroke(a, 20, 20));'
        'g.beginPath(); g.rect(0, 0, 10, 10);'
        'console.log(g.isPointInPath(5, 5), g.isPointInPath(15, 5));'
        'g.lineWidth = 6; console.log(g.isPointInStroke(11, 5), g.isPointInStroke(14, 5));',
      );
      expect(lines, ['true false true false', 'true false', 'true false']);
    });

    test('Path2D is a class and needs new', () {
      final lines = run(
        'console.log(typeof Path2D, new Path2D() instanceof Path2D);'
        'try { Path2D(); } catch (e) { console.log(e.name); }',
      );
      expect(lines, ['function true', 'TypeError']);
    });
  });

  group('paint sources', () {
    test('gradients read back with their stops', () {
      final lines = run(
        'const l = g.createLinearGradient(0, 0, 100, 0); l.addColorStop(0, "#ff0000"); l.addColorStop(1, "#0000ff");'
        'g.fillStyle = l; g.fillRect(0, 0, 100, 20);'
        'const r = g.createRadialGradient(50, 40, 0, 50, 40, 10); r.addColorStop(0, "#00ff00"); r.addColorStop(1, "#000000");'
        'g.fillStyle = r; g.fillRect(40, 30, 20, 20);'
        'const k = g.createConicGradient(0, 80, 40); k.addColorStop(0, "#ff0000"); k.addColorStop(1, "#0000ff");'
        'g.fillStyle = k; g.fillRect(70, 30, 20, 20);'
        'const a = g.getImageData(0, 10, 100, 1).data; const b = px(50, 40); const q = g.getImageData(85, 40, 1, 1).data;'
        'console.log(a[2 * 4], a[2 * 4 + 2], a[97 * 4], a[97 * 4 + 2], b, q[0] < 20 || q[2] > 0);'
        'try { l.addColorStop(0, "nonsense"); } catch (e) { console.log(e.name); }'
        'try { l.addColorStop(2, "red"); } catch (e) { console.log(e.name); }',
      );
      final first = lines[0].split(' ');
      expect(int.parse(first[0]), greaterThan(240));
      expect(int.parse(first[1]), lessThan(15));
      expect(int.parse(first[2]), lessThan(15));
      expect(int.parse(first[3]), greaterThan(240));
      expect(first[4], startsWith('0,23'));
      expect(lines.sublist(1), ['SyntaxError', 'IndexSizeError']);
    });

    test('a canvas works as a repeating pattern', () {
      final lines = run(
        'const tile = document.createElement("canvas"); tile.width = 10; tile.height = 10;'
        'const t = tile.getContext("2d"); t.fillStyle = "#f00"; t.fillRect(0, 0, 5, 10); t.fillStyle = "#00f"; t.fillRect(5, 0, 5, 10);'
        'const p = g.createPattern(tile, "repeat"); g.fillStyle = p; g.fillRect(0, 0, 100, 60);'
        'console.log(px(2, 2), px(7, 2), px(52, 33), px(57, 33), typeof p.setTransform);'
        'const once = g.createPattern(tile, "no-repeat"); g.clearRect(0, 0, 100, 60); g.fillStyle = once; g.fillRect(0, 0, 100, 60);'
        'console.log(px(2, 2), px(12, 2), px(2, 12));'
        'try { g.createPattern(tile, "wrong"); } catch (e) { console.log(e.name); }',
      );
      expect(
        lines[0],
        '255,0,0,255 0,0,255,255 255,0,0,255 0,0,255,255 function',
      );
      expect(lines[1], '255,0,0,255 0,0,0,0 0,0,0,0');
      expect(lines[2], 'SyntaxError');
    });

    test('a pattern transform moves the tile', () {
      final lines = run(
        'const tile = document.createElement("canvas"); tile.width = 10; tile.height = 10;'
        'const t = tile.getContext("2d"); t.fillStyle = "#f00"; t.fillRect(0, 0, 10, 10);'
        'const p = g.createPattern(tile, "no-repeat"); p.setTransform(new DOMMatrix([1, 0, 0, 1, 20, 20]));'
        'g.fillStyle = p; g.fillRect(0, 0, 100, 60);'
        'console.log(px(5, 5), px(25, 25), px(35, 25));',
      );
      expect(lines.single, '0,0,0,0 255,0,0,255 0,0,0,0');
    });

    test('fillStyle takes gradients and patterns and gives them back', () {
      final lines = run(
        'const l = g.createLinearGradient(0, 0, 1, 1); g.fillStyle = l; console.log(g.fillStyle === l);'
        'g.fillStyle = "#123456"; g.fillStyle = {}; console.log(g.fillStyle);',
      );
      expect(lines, ['true', '#123456']);
    });
  });

  group('compositing and state', () {
    test('globalCompositeOperation changes how pixels combine', () {
      final lines = run(
        'g.fillStyle = "#f00"; g.fillRect(0, 0, 30, 30);'
        'g.globalCompositeOperation = "destination-out"; g.fillRect(10, 10, 10, 10);'
        'g.globalCompositeOperation = "destination-over"; g.fillStyle = "#00f"; g.fillRect(0, 0, 40, 40);'
        'console.log(px(5, 5), px(15, 15), px(35, 35));'
        'g.globalCompositeOperation = "source-atop"; g.fillStyle = "#0f0"; g.fillRect(0, 0, 100, 60);'
        'console.log(px(5, 5), px(50, 50));'
        'g.globalCompositeOperation = "lighter"; g.fillStyle = "#010000"; g.fillRect(0, 0, 10, 10);'
        'console.log(px(5, 5));'
        'g.globalCompositeOperation = "copy"; g.fillStyle = "#fff"; g.fillRect(0, 0, 5, 5); console.log(px(2, 2));'
        'g.globalCompositeOperation = "bogus"; console.log(g.globalCompositeOperation);',
      );
      expect(lines[0], '255,0,0,255 0,0,255,255 0,0,255,255');
      expect(lines[1], '0,255,0,255 0,0,0,0');
      expect(lines[2], '1,255,0,255');
      expect(lines[3], '255,255,255,255');
      expect(lines[4], 'copy');
    });

    test('transforms apply to what is read back', () {
      final lines = run(
        'g.translate(10, 20); g.scale(2, 2); g.fillStyle = "#f00"; g.fillRect(0, 0, 5, 5);'
        'console.log(px(15, 25), px(25, 35), px(5, 5));'
        'const m = g.getTransform(); console.log(m.a, m.d, m.e, m.f, m instanceof DOMMatrix);'
        'g.setTransform(new DOMMatrix([1, 0, 0, 1, 60, 0])); g.fillStyle = "#00f"; g.fillRect(0, 0, 5, 5); console.log(px(62, 2));'
        'g.resetTransform(); console.log(g.getTransform().isIdentity);'
        'g.setTransform(1, 0, 0, 1, 0, 40); console.log(g.getTransform().f);'
        'g.setTransform({ a: 2, d: 3, e: 4, f: 5 }); const n = g.getTransform(); console.log(n.a, n.d, n.e, n.f);',
      );
      expect(lines[0], '255,0,0,255 0,0,0,0 0,0,0,0');
      expect(lines[1], '2 2 10 20 true');
      expect(lines[2], '0,0,255,255');
      expect(lines[3], 'true');
      expect(lines[4], '40');
      expect(lines[5], '2 3 4 5');
    });

    test('rotation and skew read back where they land', () {
      final lines = run(
        'g.translate(50, 30); g.rotate(Math.PI / 2); g.fillStyle = "#f00"; g.fillRect(0, 0, 20, 10);'
        'console.log(px(45, 40), px(55, 40), px(60, 30));',
      );
      expect(lines.single, '255,0,0,255 0,0,0,0 0,0,0,0');
    });

    test('shadow, smoothing and quality properties hold their values', () {
      final lines = run(
        'g.shadowBlur = 5; g.shadowColor = "rgba(0,0,0,0.5)"; g.shadowOffsetX = 3; g.shadowOffsetY = -2;'
        'g.imageSmoothingEnabled = false; g.imageSmoothingQuality = "high";'
        'console.log(g.shadowBlur, g.shadowColor, g.shadowOffsetX, g.shadowOffsetY, g.imageSmoothingEnabled, g.imageSmoothingQuality);'
        'g.fillStyle = "#f00"; g.fillRect(0, 0, 10, 10); console.log(px(5, 5));'
        'g.shadowBlur = -1; console.log(g.shadowBlur);',
      );
      expect(lines[0], '5 rgba(0, 0, 0, 0.5) 3 -2 false high');
      expect(lines[1], '255,0,0,255');
      expect(lines[2], '5');
    });

    test('reset clears the drawing and the state', () {
      final lines = run(
        'g.fillStyle = "#f00"; g.lineWidth = 7; g.fillRect(0, 0, 100, 60); g.reset();'
        'console.log(px(5, 5), g.lineWidth, g.fillStyle);',
      );
      expect(lines.single, '0,0,0,0 1 #000000');
    });

    test('one canvas drawn onto another reads back', () {
      final lines = run(
        'const o = document.createElement("canvas"); o.width = 20; o.height = 20;'
        'const t = o.getContext("2d"); t.fillStyle = "#f00"; t.fillRect(0, 0, 20, 20);'
        'g.drawImage(o, 40, 20); g.drawImage(o, 0, 0, 20, 20, 0, 0, 40, 10);'
        'console.log(px(50, 30), px(39, 30), px(30, 5), px(30, 15));',
      );
      expect(lines.single, '255,0,0,255 0,0,0,0 255,0,0,255 0,0,0,0');
    });
  });

  group('measureText', () {
    test('reports width and bounding boxes', () {
      final lines = run(
        'g.font = "20px sans-serif";'
        'const m = g.measureText("AB");'
        'const r2 = Math.round;'
        'console.log(r2(m.width), m.actualBoundingBoxLeft, r2(m.actualBoundingBoxRight));'
        'console.log(m.actualBoundingBoxAscent > 0, m.actualBoundingBoxDescent >= 0, m.fontBoundingBoxAscent > 0, m.alphabeticBaseline);'
        'g.textAlign = "center"; const c = g.measureText("AB");'
        'console.log(r2(c.actualBoundingBoxLeft), r2(c.actualBoundingBoxRight));'
        'g.textAlign = "right"; const r = g.measureText("AB");'
        'console.log(r2(r.actualBoundingBoxLeft), r2(r.actualBoundingBoxRight));'
        'g.textAlign = "left"; g.textBaseline = "top"; const t = g.measureText("AB");'
        'console.log(t.actualBoundingBoxAscent, t.actualBoundingBoxDescent > m.actualBoundingBoxDescent);',
      );
      expect(lines[0], '40 0 40');
      expect(lines[1], 'true true true 0');
      expect(lines[2], '20 20');
      expect(lines[3], '40 0');
      expect(lines[4], '0 true');
    });
  });

  group('toDataURL', () {
    ({int width, int height, Uint8List pixels}) decodePng(String url) {
      expect(url, startsWith('data:image/png;base64,'));
      final bytes = base64Decode(
        url.substring('data:image/png;base64,'.length),
      );
      expect(bytes.sublist(0, 8), [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ]);
      final data = ByteData.sublistView(bytes);
      final width = data.getUint32(16);
      final height = data.getUint32(20);
      expect(data.getUint8(24), 8);
      expect(data.getUint8(25), 6);
      final length = data.getUint32(33);
      expect(String.fromCharCodes(bytes.sublist(37, 41)), 'IDAT');
      final raw = ZLibCodec().decode(bytes.sublist(41, 41 + length));
      final pixels = Uint8List(width * height * 4);
      for (var y = 0; y < height; y++) {
        expect(raw[y * (width * 4 + 1)], 0);
        pixels.setRange(
          y * width * 4,
          (y + 1) * width * 4,
          raw,
          y * (width * 4 + 1) + 1,
        );
      }
      return (width: width, height: height, pixels: pixels);
    }

    test('encodes the canvas as a PNG', () {
      final lines = run(
        'g.fillStyle = "#ff0000"; g.fillRect(1, 1, 2, 2); console.log(c.toDataURL());',
        attributes: 'width="4" height="3"',
      );
      final image = decodePng(lines.single);
      expect((image.width, image.height), (4, 3));
      int at(int x, int y) {
        final i = (y * 4 + x) * 4;
        return (image.pixels[i + 3] << 24) |
            (image.pixels[i] << 16) |
            (image.pixels[i + 1] << 8) |
            image.pixels[i + 2];
      }

      expect(at(1, 1), 0xFFFF0000);
      expect(at(2, 2), 0xFFFF0000);
      expect(at(0, 0), 0);
      expect(at(3, 2), 0);
    });

    test('a canvas nothing drew on still encodes', () {
      final lines = run(
        'console.log(document.createElement("canvas").toDataURL("image/png"));',
      );
      final image = decodePng(lines.single);
      expect((image.width, image.height), (300, 150));
      expect(image.pixels.every((byte) => byte == 0), isTrue);
    });
  });

  group('painting', () {
    Future<Pixels> paint(String script) async {
      session.reload(
        '<html><body style="margin:0"><canvas id="c" width="100" height="60" style="display:block"></canvas>'
        '<script>const c = document.getElementById("c"); const g = c.getContext("2d"); $script</script></body></html>',
      );
      expect(host.reports, isEmpty, reason: host.reports.join('\n'));
      final document = session.document..pump(200, 100);
      return renderPixels(document, width: 200, height: 100);
    }

    test('Path2D, roundRect and arcTo reach the screen', () async {
      final px = await paint(
        'g.fillStyle = "#f00"; g.fill(new Path2D("M10 10 h20 v20 h-20 z"));'
        'g.fillStyle = "#00f"; g.beginPath(); g.roundRect(50, 10, 30, 30, 15); g.fill();'
        'g.strokeStyle = "#000"; g.lineWidth = 2; g.beginPath(); g.moveTo(0, 50); g.arcTo(40, 50, 40, 59, 5); g.stroke();',
      );
      expect(px.at(20, 20), 0xFFFF0000);
      expect(px.at(65, 25), 0xFF0000FF);
      expect(px.at(51, 11), 0xFFFFFFFF);
    });

    test('a pattern paints its tile', () async {
      final px = await paint(
        'const t = document.createElement("canvas"); t.width = 10; t.height = 10;'
        'const x = t.getContext("2d"); x.fillStyle = "#f00"; x.fillRect(0, 0, 5, 10);'
        'g.fillStyle = g.createPattern(t, "repeat"); g.fillRect(0, 0, 100, 60);',
      );
      expect(px.at(2, 2), 0xFFFF0000);
      expect(px.at(7, 2), 0xFFFFFFFF);
      expect(px.at(52, 33), 0xFFFF0000);
    });

    test('putImageData paints once its pixels are decoded', () async {
      session.reload(
        '<html><body style="margin:0"><canvas id="c" width="100" height="60" style="display:block"></canvas>'
        '<script>const g = document.getElementById("c").getContext("2d");'
        'const d = g.createImageData(10, 10); for (let i = 0; i < 100; i++) { d.data[i * 4] = 255; d.data[i * 4 + 3] = 255; }'
        'g.fillStyle = "#00f"; g.fillRect(0, 0, 100, 60); g.putImageData(d, 20, 20);</script></body></html>',
      );
      expect(host.reports, isEmpty, reason: host.reports.join('\n'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final document = session.document..pump(200, 100);
      final px = await renderPixels(document, width: 200, height: 100);
      expect(px.at(25, 25), 0xFFFF0000);
      expect(px.at(15, 25), 0xFF0000FF);
    });
  });
}
