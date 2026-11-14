import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// A form control scrolls over its padding box, not its border box, when
/// nothing overflows; a single-line text field's client box is its inner
/// editor, its content width from inside its padding, and it scrolls as far
/// as its value's text reaches; a textarea scrolls as tall as its lines and
/// padding, as Chrome measures them (probe t1086). Ahem is 10px a glyph.
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_control_scroll');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// `[scrollWidth, scrollHeight, clientWidth, clientHeight, clientLeft,
  /// offsetWidth, offsetHeight]` of `#e` in [body].
  List<Object?> read(String body) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><body style="margin:0;font:10px/10px Ahem">'
      '<style>input, textarea { font: 10px/10px Ahem }</style>'
      '<div style="width:400px">$body</div><script>'
      'var e = document.getElementById("e");'
      'console.log(JSON.stringify([e.scrollWidth, e.scrollHeight, '
      'e.clientWidth, e.clientHeight, e.clientLeft, e.offsetWidth, '
      'e.offsetHeight]));'
      '</script></body>',
    );
    preview.document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  const field = 'width:100px;height:10px;padding:2px 5px;border:3px solid';

  test('a text field reads its inner editor as its client box', () {
    expect(read('<input id="e" style="$field">'), [
      100,
      14,
      100,
      14,
      8,
      116,
      20,
    ]);
  });

  test('a text field scrolls as far as its value reaches', () {
    final values = read(
      '<input id="e" style="$field" value="abcdefghijklmnopqrst">',
    );
    expect(values.take(2), [200, 14]);
  });

  test('a textarea scrolls as tall as its lines and padding', () {
    const area =
        'width:100px;height:20px;padding:3px;border:2px solid;resize:none';
    const lines = 'a\nb\nc\nd\ne';
    expect(read('<textarea id="e" style="$area">$lines</textarea>').take(4), [
      106,
      56,
      106,
      26,
    ]);
    expect(
      read(
        '<textarea id="e" style="$area;overflow:hidden">$lines</textarea>',
      ).take(2),
      [106, 56],
    );
    // One that does not wrap reaches as far as its longest line.
    expect(
      read(
        '<textarea id="e" wrap="off" style="$area">abcdefghijklmnop'
        '</textarea>',
      ).take(2),
      [166, 26],
    );
  });

  test('a button or a select scrolls over its padding box', () {
    final button = read(
      '<input id="e" type="submit" value="go" '
      'style="padding:0 4px;border:3px solid">',
    );
    expect(button[0], button[2]);
    expect(button[1], button[3]);
    expect(button[0], (button[5] as int) - 6);
    final select = read(
      '<select id="e" style="border:4px solid"><option>one</option>'
      '</select>',
    );
    expect(select[0], (select[5] as int) - 8);
    expect(select[1], (select[6] as int) - 8);
  });

  test('a list box scrolls as tall as its rows and padding', () {
    // Rows of 13px (1.2em and a pixel of padding), six of them below a 2px
    // padding, in a box of two rows (probe t1100 c).
    final values = read(
      '<select id="e" size="2" style="padding:2px;font:10px Ahem">'
      '<option>1</option><option>2</option><option>3</option>'
      '<option>4</option><option>5</option><option>6</option></select>',
    );
    expect(values[3], 2 * 13 + 4);
    expect(values[1], 6 * 13 + 4);
  });
}
