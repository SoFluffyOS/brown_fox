import 'dart:io';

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
    directory = Directory.systemTemp.createTempSync('fluffy_canvas');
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

  Future<Pixels> render(
    String script, {
    String attributes = 'width="100" height="60"',
    String style = '',
  }) async {
    session.reload(
      '<html><body style="margin:0"><canvas id="c" $attributes style="display:block;$style"></canvas>'
      '<script>const c = document.getElementById("c"); const g = c.getContext("2d"); $script</script></body></html>',
    );
    expect(host.reports, isEmpty, reason: host.reports.join('\n'));
    final document = session.document..pump(200, 100);
    return renderPixels(document, width: 200, height: 100);
  }

  test('fillRect paints with the fill style', () async {
    final px = await render(
      'g.fillStyle = "#ff0000"; g.fillRect(10, 10, 30, 20);',
    );
    expect(px.at(20, 20), 0xFFFF0000);
    expect(px.at(50, 20), 0xFFFFFFFF);
  });

  test('paths fill and stroke', () async {
    final px = await render(
      'g.fillStyle = "#00ff00"; g.beginPath(); g.moveTo(10, 10); g.lineTo(50, 10); g.lineTo(30, 40); g.closePath(); g.fill();'
      'g.strokeStyle = "#0000ff"; g.lineWidth = 4; g.beginPath(); g.moveTo(60, 30); g.lineTo(95, 30); g.stroke();',
    );
    expect(px.at(30, 18), 0xFF00FF00);
    expect(px.at(80, 30), 0xFF0000FF);
    expect(px.at(80, 45), 0xFFFFFFFF);
  });

  test('arc draws a filled circle', () async {
    final px = await render(
      'g.fillStyle = "#ff00ff"; g.beginPath(); g.arc(50, 30, 20, 0, Math.PI * 2); g.fill();',
    );
    expect(px.at(50, 30), 0xFFFF00FF);
    expect(px.at(50, 12), 0xFFFF00FF);
    expect(px.at(5, 5), 0xFFFFFFFF);
  });

  test('transforms move later drawing and restore undoes them', () async {
    final px = await render(
      'g.save(); g.translate(50, 10); g.fillStyle = "#ff0000"; g.fillRect(0, 0, 10, 10); g.restore();'
      'g.fillStyle = "#0000ff"; g.fillRect(0, 0, 10, 10);',
    );
    expect(px.at(55, 15), 0xFFFF0000);
    expect(px.at(5, 5), 0xFF0000FF);
    expect(px.at(55, 5), 0xFFFFFFFF);
  });

  test('gradients fill shapes', () async {
    final px = await render(
      'const grad = g.createLinearGradient(0, 0, 100, 0); grad.addColorStop(0, "#ff0000"); grad.addColorStop(1, "#0000ff");'
      'g.fillStyle = grad; g.fillRect(0, 0, 100, 60);',
    );
    expect((px.at(3, 30) >> 16) & 0xFF, greaterThan(220));
    expect(px.at(96, 30) & 0xFF, greaterThan(220));
  });

  test('clearRect over everything wipes the drawing', () async {
    final px = await render(
      'g.fillStyle = "#ff0000"; g.fillRect(0, 0, 100, 60); g.clearRect(0, 0, 100, 60); g.fillStyle = "#00ff00"; g.fillRect(0, 0, 10, 10);',
    );
    expect(px.at(50, 30), 0xFFFFFFFF);
    expect(px.at(5, 5), 0xFF00FF00);
  });

  test('a partial clearRect cuts a hole', () async {
    final px = await render(
      'g.fillStyle = "#ff0000"; g.fillRect(0, 0, 100, 60); g.clearRect(20, 20, 20, 20);',
    );
    expect(px.at(10, 10), 0xFFFF0000);
    expect(px.at(30, 30), 0xFFFFFFFF);
  });

  test('the element size scales the drawing buffer', () async {
    final px = await render(
      'g.fillStyle = "#ff0000"; g.fillRect(0, 0, 50, 30);',
      style: 'width:200px;height:120px',
    );
    expect(px.at(90, 50), 0xFFFF0000);
    expect(px.at(110, 70), 0xFFFFFFFF);
  });

  test('text and measureText', () async {
    final px = await render(
      'g.font = "20px sans-serif"; g.fillStyle = "#000000"; g.fillText("AB", 5, 30);'
      'console.log(Math.round(g.measureText("AB").width));',
    );
    expect(host.consoleLines.single, '40');
    expect(px.inkIn(0, 0, 100, 60), greaterThan(100));
  });

  test('state accessors read back what was set', () async {
    await render(
      'g.fillStyle = "#336699"; g.lineWidth = 3; g.globalAlpha = 0.5;'
      'console.log(g.fillStyle, g.lineWidth, g.globalAlpha, c.width, c.height);',
    );
    expect(host.consoleLines.single, '#336699 3 0.5 100 60');
  });

  test('one canvas can be drawn onto another', () async {
    session.reload(
      '<html><body style="margin:0"><canvas id="a" width="20" height="20" style="display:none"></canvas>'
      '<canvas id="b" width="100" height="60" style="display:block"></canvas>'
      '<script>const a = document.getElementById("a").getContext("2d"); a.fillStyle = "#ff0000"; a.fillRect(0, 0, 20, 20);'
      'const b = document.getElementById("b").getContext("2d"); b.drawImage(document.getElementById("a"), 40, 20);</script></body></html>',
    );
    final px = await renderPixels(
      session.document..pump(200, 100),
      width: 200,
      height: 100,
    );
    expect(px.at(50, 30), 0xFFFF0000);
    expect(px.at(10, 10), 0xFFFFFFFF);
  });

  test('a long list is flattened and still draws', () async {
    final px = await render(
      'g.fillStyle = "#ff0000"; for (let i = 0; i < 2000; i++) { g.fillRect(i % 90, 0, 1, 10); }'
      'g.fillStyle = "#0000ff"; g.fillRect(0, 30, 20, 20);',
    );
    expect(px.at(5, 5), 0xFFFF0000);
    expect(px.at(10, 40), 0xFF0000FF);
  });

  test('getContext on a non-canvas or with another type gives null', () async {
    await render(
      'console.log(c.getContext("webgl"), document.body.getContext && document.body.getContext("2d"));',
    );
    expect(host.consoleLines.single, 'null null');
  });

  test('an image is clipped to its border radius', () async {
    session.reload(
      '<html><body style="margin:0"><img id="i" width="40" height="40" '
      'style="display:block;border-radius:20px" '
      'src=\'data:image/svg+xml,<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect width="40" height="40" fill="red"/></svg>\'>'
      '</body></html>',
    );
    final document = session.document..pump(200, 100);
    final px = await renderPixels(document, width: 200, height: 100);
    expect(px.at(20, 20), 0xFFFF0000);
    expect(px.at(1, 1), 0xFFFFFFFF);
  });
}
