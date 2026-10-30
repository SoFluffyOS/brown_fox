import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _fontFiles = {
  'Liberation Sans': [
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
  ],
  'Liberation Serif': [
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf',
  ],
  'DejaVu Sans Mono': ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf'],
};

final _available = _fontFiles.values
    .expand((files) => files)
    .every((path) => File(path).existsSync());

FluffyDocument _document(
  String html, {
  required bool dart,
  String css = '',
}) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'Liberation Sans',
      serif: 'Liberation Serif',
      monospace: 'DejaVu Sans Mono',
    ),
  );
  // Repeated paragraphs would be answered by the script cache instead.
  document.layout.scripts.enabled = false;
  document.layout.plainLines
    ..enabled = dart
    ..verify = dart;
  // A raised sup is a box of its own, which only a native paragraph places,
  // so here it stays on the baseline as text in a smaller font.
  document.extraSheets.add(
    'html { font: 16px serif } body { margin: 0 } '
    'code { font-family: monospace; font-size: 0.875em } '
    'sup { font-size: 0.8em; vertical-align: baseline } '
    'small { font-size: 11px } $css',
  );
  document.loadString(html);
  return document;
}

/// Every element's box, as the engine laid it out.
List<String> _boxes(FluffyDocument document) {
  final arena = document.arena;
  final engine = document.layout;
  return [
    for (var node = 0; node < arena.length; node++)
      if (arena.isElement(node))
        '${arena.atoms.resolve(arena.tagAtom[node])} '
            '${engine.x(node)} ${engine.y(node)} '
            '${engine.width(node)} ${engine.height(node)}',
  ];
}

const _words = [
  'layout',
  'cascade',
  'the',
  'a',
  'paragraph',
  'of',
  'text',
  'wraps',
  'fox',
  'jumps',
  'over',
  'lazy',
  'dog.',
  'brown,',
  'AVATAR',
  'Type',
  'Café',
  'it’s',
  '“quoted”',
  '42',
  'into',
  'lines',
  'Wave',
  'width',
];

/// Inline elements in other fonts, sizes and weights, some padded.
const _wraps = [
  ('<b>', '</b>'),
  ('<i>', '</i>'),
  ('<code>', '</code>'),
  ('<a href="#">', '</a>'),
  ('<small>', '</small>'),
  ('<span class="big">', '</span>'),
  ('<code class="pad">', '</code>'),
  ('<a class="pill" href="#">', '</a>'),
];

/// Paragraphs whose words are wrapped in inline elements here and there,
/// alone or a few at a time, with references after full stops.
String _paragraphs(int count) {
  final out = StringBuffer();
  for (var index = 0; index < count; index++) {
    out.write('<p>');
    final length = 3 + index * 7 % 37;
    for (var word = 0; word < length; word++) {
      final text = _words[(index * 5 + word * 3) % _words.length];
      if (word > 0) out.write(' ');
      final pick = (index + word * 7) % 13;
      if (pick < _wraps.length) {
        final (open, close) = _wraps[pick];
        final next = _words[(index + word) % _words.length];
        final pair = switch (pick.isEven) {
          true => text,
          false => '$text $next',
        };
        out.write('$open$pair$close');
        continue;
      }
      out.write(text);
      if (pick == 11) out.write('<sup>[${index % 40}]</sup>');
    }
    out.write('</p>');
  }
  return out.toString();
}

const _styles = [
  '.big { font-size: 22px } .pad { padding: 0 3px } '
      '.pill { padding: 0 4px; margin-right: 2px }',
  'p { line-height: 1.6 } .big { font-size: 20px; font-weight: bold } '
      '.pad { padding: 1px 2px; border: 1px solid }',
  'p { font: 15px/22px sans-serif } .big { font-size: 26px } '
      '.pill { padding-left: 5px }',
  'p { font-size: 13px } .big { font-size: 9px }',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!_available) return;
    for (final MapEntry(key: family, value: files) in _fontFiles.entries) {
      final loader = FontLoader(family);
      for (final path in files) {
        loader.addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      }
      await loader.load();
    }
  });

  test('text in several fonts breaks into the lines a native paragraph '
      'gives, as tall and on the same baseline', () {
    for (final css in _styles) {
      for (final width in [151.0, 287.0, 433.0]) {
        final html = _paragraphs(90);
        final dart = _document(html, dart: true, css: css)..pump(width, 600);
        final native = _document(html, dart: false, css: css)..pump(width, 600);
        final reason = '$css at $width';
        expect(_boxes(dart), _boxes(native), reason: reason);
        final lines = dart.layout.plainLines;
        expect(lines.mismatches, 0, reason: reason);
        expect(lines.answeredStyled, greaterThan(20), reason: reason);
      }
    }
  }, skip: !_available);

  test('shrink-to-fit boxes measure text in several fonts as native '
      'paragraphs do', () {
    final html = StringBuffer();
    for (var index = 0; index < 40; index++) {
      html.write(
        '<div style="float:left;clear:left">${_paragraphs(index + 1).split('<p>').last}'
        '</div><span style="display:inline-block">a <b>bold</b> and '
        '<i>slanted</i> word $index</span>',
      );
    }
    final dart = _document('$html', dart: true, css: _styles.first)
      ..pump(700, 600);
    final native = _document('$html', dart: false, css: _styles.first)
      ..pump(700, 600);
    expect(_boxes(dart), _boxes(native));
    expect(dart.layout.plainLines.mismatches, 0);
  }, skip: !_available);

  test('the end of a padded box after a space hangs with the space at the '
      'end of a line, in Dart as in a native paragraph', () {
    final html = StringBuffer();
    for (var width = 0; width < 40; width++) {
      html.write(
        '<p style="width:${90 + width * 5}px">some words and '
        '<code class="pad">a code span </code>then <a class="pill" '
        'href="#">a link\n</a>\n<a class="pill" href="#">another one </a>'
        'and the rest of it</p>',
      );
    }
    for (final css in _styles) {
      final dart = _document('$html', dart: true, css: css)..pump(500, 600);
      final native = _document('$html', dart: false, css: css)..pump(500, 600);
      expect(_boxes(dart), _boxes(native), reason: css);
      final lines = dart.layout.plainLines;
      expect(lines.mismatches, 0, reason: css);
      expect(lines.answeredStyled, greaterThan(20), reason: css);
    }
  }, skip: !_available);

  test('a line holding only smaller text stands as tall as the strut', () {
    const html =
        '<p id="p">words <small>and then a long stretch of small text that '
        'fills the next line of the paragraph entirely</small></p>';
    for (final css in [
      '',
      'p { line-height: 1.5 }',
      'p { line-height: 30px }',
    ]) {
      final dart = _document(html, dart: true, css: css)..pump(200, 600);
      final native = _document(html, dart: false, css: css)..pump(200, 600);
      expect(_boxes(dart), _boxes(native), reason: css);
      expect(dart.layout.plainLines.mismatches, 0, reason: css);
      expect(dart.layout.plainLines.answeredStyled, greaterThan(0));
    }
  }, skip: !_available);

  test('a reference after a full stop and a slash after a space are not '
      'broken before as a space would be', () {
    final html = StringBuffer();
    for (var width = 0; width < 30; width++) {
      html.write(
        '<p style="width:${120 + width * 4}px">It runs in browsers.'
        '<sup>[32]</sup> Then top / right / bottom / left and '
        '(<code>code</code>) follow.</p>',
      );
    }
    final dart = _document('$html', dart: true)..pump(500, 600);
    final native = _document('$html', dart: false)..pump(500, 600);
    expect(_boxes(dart), _boxes(native));
    expect(dart.layout.plainLines.mismatches, 0);
  }, skip: !_available);
}
