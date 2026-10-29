import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// What `scrollHeight` answers for the root, the body and the scrolling
/// element when the root or the body is as tall as the window and the page
/// overflows it: the scrollable overflow reaches the content, not the box.
/// Expected values are headless Chrome 155's.
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_root_scroll');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  List<Object?> read(String html, String body, {bool quirks = false}) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '${switch (quirks) {
        true => '',
        false => '<!doctype html>',
      }}<html style="$html">$body<script>'
      'var d = document.documentElement, b = document.body, '
      's = document.scrollingElement;'
      'console.log(JSON.stringify([d.scrollHeight, b.scrollHeight, '
      's.scrollHeight, d.clientHeight, b.clientHeight, s === b]));'
      '</script></html>',
    );
    final document = preview.document;
    document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  const tall = '<div style="height:3000px"></div>';

  test('html and body at height 100% report the content height', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0">$tall</body>',
      ).take(3),
      [3000, 3000, 3000],
    );
  });

  test('html at height 100% with a body that grows reports the content', () {
    expect(
      read('height:100%', '<body style="margin:0">$tall</body>'),
      [3000, 3000, 3000, 600, 3000, false],
    );
  });

  test('a body at height 100% under a content-sized html', () {
    expect(
      read('', '<body style="height:100%;margin:0">$tall</body>').take(3),
      [3000, 3000, 3000],
    );
  });

  test('body padding is part of the overflow it reaches', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0;padding:10px 0 20px">$tall</body>',
      ).take(3),
      [3010, 3010, 3010],
    );
  });

  test('an absolute box far down reaches the root', () {
    final values = read(
      'height:100%',
      '<body style="height:100%;margin:0"><div style="position:absolute;'
          'top:2500px;height:100px;width:10px"></div></body>',
    );
    expect([values[0], values[2], values[4]], [2600, 2600, 600]);
  });

  test('the page scrolls over all of what overflows a 100% root', () {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><html style="height:100%"><body style="height:100%;'
      'margin:0">$tall</body></html>',
    );
    expect(preview.document.pump(800, 600), 3000);
  });

  test('a negative margin and a border shift the body overflow', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0;border:5px solid"><div '
            'style="height:3000px;margin-top:-100px"></div></body>',
      ).take(3),
      [2905, 2900, 2905],
    );
  });

  test('a transformed box counts where it is drawn', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0"><div style="height:100px;'
            'transform:translateY(2000px)"></div></body>',
      ).take(3),
      [2100, 2100, 2100],
    );
  });

  test('an empty box after a margin adds no overflow', () {
    expect(
      read(
        'height:100%',
        '<body style="margin:0">$tall<p></p></body>',
      ).take(3),
      [3000, 3000, 3000],
    );
  });

  test('a short page reports the window', () {
    expect(
      read('height:100%', '<body style="height:100%;margin:0"></body>'),
      [600, 600, 600, 600, 600, false],
    );
  });

  const far = 'position:absolute;top:2500px;height:100px;width:10px';

  test('an absolute box placed against the viewport is not in the body', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0"><div style="$far"></div></body>',
      ).take(3),
      [2600, 600, 2600],
    );
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0"><div><div style="$far"></div>'
            '</div><div style="overflow:hidden;height:20px"><div style="$far">'
            '</div></div></body>',
      ).take(3),
      [2600, 600, 2600],
    );
  });

  test('an absolute box is in the body when a box in it contains it', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0;position:relative">'
            '<div style="$far"></div></body>',
      ).take(2),
      [2600, 2600],
    );
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0"><div style="position:relative;'
            'height:10px"><div><div style="$far"></div></div></div></body>',
      ).take(2),
      [2600, 2600],
    );
  });

  test('a fixed box is not in the body', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0">'
            '<div style="${far.replaceFirst('absolute', 'fixed')}"></div>'
            '</body>',
      ).take(2),
      [600, 600],
    );
  });

  test('in quirks mode the body is the scrolling element', () {
    expect(
      read(
        'height:100%',
        '<body style="height:100%;margin:0">$tall</body>',
        quirks: true,
      ),
      [3000, 3000, 3000, 600, 600, true],
    );
  });
}
