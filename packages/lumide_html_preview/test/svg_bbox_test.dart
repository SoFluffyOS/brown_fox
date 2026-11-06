import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

// Recorded from Chrome 155.
void main() {
  test('getBBox measures an SVG element in its own user space, through the '
      'view box and the transforms above it', () {
    final directory = Directory.systemTemp.createTempSync('fluffy_bbox');
    final host = RecordingPreviewHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    preview.reload(
      '<body style="margin:0"><div style="padding:20px">'
      '<svg width="300" height="200" viewBox="0 0 150 100">'
      '<g transform="translate(10,20)">'
      '<rect id="r" x="5" y="6" width="30" height="10" transform="scale(2)"/>'
      '<path id="p" d="M10 10 L50 30 L20 40Z" transform="translate(5,5)"/>'
      '<g id="e"></g></g>'
      '<circle id="c" cx="100" cy="50" r="10" transform="rotate(45 100 50)"/>'
      '</svg></div><script>'
      'console.log(["r", "p", "c", "e"].map(function (id) {'
      '  var b = document.getElementById(id).getBBox();'
      '  return [b.x, b.y, b.width, b.height].map(Math.round).join(",");'
      '}).join(" "));</script>',
    );
    expect(host.consoleLines, ['5,6,30,10 10,10,40,30 90,40,20,20 0,0,0,0']);
    preview.dispose();
    directory.deleteSync(recursive: true);
  });

  test('getBBox leaves out the CSS transform of the element itself', () {
    final directory = Directory.systemTemp.createTempSync('fluffy_bbox');
    final host = RecordingPreviewHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    preview.reload(
      '<body style="margin:0"><svg width="16" height="16">'
      '<path id="p" d="M -6 -6 L 6 -6 L 6 6 L -6 6 Z" '
      'style="transform: translate(50%, 50%)"/></svg><script>'
      'var b = document.getElementById("p").getBBox();'
      'var r = document.getElementById("p").getBoundingClientRect();'
      'console.log([b.x, b.y, b.width, b.height, r.x, r.y].join(","));'
      '</script>',
    );
    expect(host.consoleLines, ['-6,-6,12,12,2,2']);
    preview.dispose();
    directory.deleteSync(recursive: true);
  });

  test('an empty group is a point at the origin of its user space', () {
    final directory = Directory.systemTemp.createTempSync('fluffy_bbox');
    final host = RecordingPreviewHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    preview.reload(
      '<body style="margin:0"><svg width="100" height="100">'
      '<g transform="translate(10,20)"><g id="e"></g></g></svg><script>'
      'var r = document.getElementById("e").getBoundingClientRect();'
      'console.log([r.x, r.y, r.width, r.height].join(","));'
      '</script>',
    );
    expect(host.consoleLines, ['10,20,0,0']);
    preview.dispose();
    directory.deleteSync(recursive: true);
  });
}
