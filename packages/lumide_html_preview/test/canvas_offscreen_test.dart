import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late RecordingPreviewHost host;
  late PreviewSession session;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_offscreen');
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

  /// Runs [script] on a page with a 40 by 20 canvas `c` (context `g`) and
  /// the helper `px(context, x, y)`; returns what it logged.
  List<String> run(String script) {
    session.reload(
      '<html><body style="margin:0"><canvas id="c" width="40" height="20"></canvas>'
      '<script>const c = document.getElementById("c"); const g = c.getContext("2d");'
      'const px = (ctx, x, y) => Array.from(ctx.getImageData(x, y, 1, 1).data).join(",");'
      '$script</script></body></html>',
    );
    expect(host.reports, isEmpty, reason: host.reports.join('\n'));
    return host.consoleLines;
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  group('OffscreenCanvas', () {
    test('draws with the 2D context and reads pixels back', () {
      final lines = run('''
        const o = new OffscreenCanvas(30, 10);
        const ctx = o.getContext('2d');
        ctx.fillStyle = '#00ff00'; ctx.fillRect(5, 2, 10, 4);
        console.log(o.width, o.height, ctx.canvas === o, o.getContext('2d') === ctx, o.getContext('webgl'));
        console.log(px(ctx, 6, 3), px(ctx, 0, 0));
        console.log(Object.prototype.toString.call(o), typeof OffscreenCanvas);
      ''');
      expect(lines[0], '30 10 true true null');
      expect(lines[1], '0,255,0,255 0,0,0,0');
      expect(lines[2], '[object OffscreenCanvas] function');
    });

    test('changing the size wipes the drawing', () {
      final lines = run('''
        const o = new OffscreenCanvas(10, 10);
        const ctx = o.getContext('2d');
        ctx.fillStyle = '#ff0000'; ctx.fillRect(0, 0, 10, 10);
        const before = px(ctx, 5, 5);
        o.width = 20;
        console.log(before, px(ctx, 5, 5), o.width, o.height);
      ''');
      expect(lines.single, '255,0,0,255 0,0,0,0 20 10');
    });

    test('is a drawImage source', () {
      final lines = run('''
        const o = new OffscreenCanvas(10, 10);
        const ctx = o.getContext('2d');
        ctx.fillStyle = '#0000ff'; ctx.fillRect(0, 0, 10, 10);
        g.drawImage(o, 5, 5);
        g.drawImage(o, 0, 0, 10, 10, 20, 0, 4, 4);
        console.log(px(g, 6, 6), px(g, 4, 4), px(g, 21, 1), px(g, 25, 1));
      ''');
      expect(lines.single, '0,0,255,255 0,0,0,0 0,0,255,255 0,0,0,0');
    });

    test('convertToBlob gives a PNG Blob', () async {
      final lines = run('''
        const o = new OffscreenCanvas(8, 8);
        o.getContext('2d').fillRect(0, 0, 8, 8);
        o.convertToBlob().then(b => console.log(b.type, b.size > 50, b instanceof Blob));
      ''');
      await settle();
      expect(lines.single, 'image/png true true');
    });

    test('transferToImageBitmap hands over the pixels and clears', () async {
      final lines = run('''
        const o = new OffscreenCanvas(4, 4);
        const ctx = o.getContext('2d');
        ctx.fillStyle = '#ff00ff'; ctx.fillRect(0, 0, 4, 4);
        const b = o.transferToImageBitmap();
        console.log(b.width, b.height, px(ctx, 1, 1));
        g.drawImage(b, 0, 0);
        console.log(px(g, 2, 2));
      ''');
      expect(lines[0], '4 4 0,0,0,0');
      expect(lines[1], '255,0,255,255');
    });

    test('rejects a missing size', () {
      final lines = run('''
        try { new OffscreenCanvas(5) } catch (e) { console.log(e.name) }
        try { OffscreenCanvas(5, 5) } catch (e) { console.log(e.name) }
      ''');
      expect(lines, ['TypeError', 'TypeError']);
    });
  });

  group('createImageBitmap', () {
    test('from ImageData, then drawn', () async {
      final lines = run('''
        const d = new ImageData(new Uint8ClampedArray([255, 0, 0, 255, 0, 255, 0, 255]), 2);
        createImageBitmap(d).then(b => { g.drawImage(b, 10, 10); console.log(b.width, b.height, px(g, 10, 10), px(g, 11, 10)); });
      ''');
      await settle();
      expect(lines.single, '2 1 255,0,0,255 0,255,0,255');
    });

    test('from a canvas element and an offscreen canvas', () async {
      final lines = run('''
        g.fillStyle = '#ff8000'; g.fillRect(0, 0, 40, 20);
        const o = new OffscreenCanvas(6, 6);
        o.getContext('2d').fillStyle = '#123456';
        o.getContext('2d').fillRect(0, 0, 6, 6);
        Promise.all([createImageBitmap(c, 10, 5, 8, 8), createImageBitmap(o)]).then(([a, b]) => {
          console.log(a.width, a.height, b.width, b.height);
          g.clearRect(0, 0, 40, 20);
          g.drawImage(b, 0, 0);
          console.log(px(g, 1, 1));
        });
      ''');
      await settle();
      expect(lines[0], '8 8 6 6');
      expect(lines[1], '18,52,86,255');
    });

    test('from a Blob of PNG bytes', () async {
      final lines = run('''
        const o = new OffscreenCanvas(3, 3);
        o.getContext('2d').fillStyle = '#00ffff';
        o.getContext('2d').fillRect(0, 0, 3, 3);
        o.convertToBlob().then(blob => createImageBitmap(blob)).then(b => {
          g.drawImage(b, 0, 0);
          console.log(b.width, b.height, px(g, 1, 1));
        });
      ''');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(lines.single, '3 3 0,255,255,255');
    });

    test('rejects a source it cannot read', () async {
      final lines = run('''
        createImageBitmap(12).catch(e => console.log(e.name));
      ''');
      await settle();
      expect(lines.single, 'TypeError');
    });
  });
}
