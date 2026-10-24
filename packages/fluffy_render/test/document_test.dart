import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument make(String html, {Map<String, String> files = const {}}) {
  final document = FluffyDocument(fonts: FontResolver(sansSerif: 'Ahem'));
  document.resolveStyleSheet = (href) => files[href];
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

void main() {
  test('linked stylesheets apply in document order with style elements', () {
    final doc = make(
      '<html><head><link rel="stylesheet" href="a.css"><style>p { color: blue }</style><link rel="stylesheet" href="css/b.css"></head><body><p id="p">x</p></body></html>',
      files: {
        'a.css': 'p { color: red; width: 10px }',
        'css/b.css': 'p { height: 5px }',
      },
    );
    final style = doc.styles.styleOf(doc.byId('p'));
    expect(style.color, 0xFF0000FF);
    expect(style.pxOf(Prop.width), 10);
    expect(style.pxOf(Prop.height), 5);
    expect(doc.dependencies, {'a.css', 'css/b.css'});
  });

  test('@import is loaded relative to the importing sheet and comes first', () {
    final doc = make(
      '<link rel="stylesheet" href="css/main.css"><p id="p">x</p>',
      files: {
        'css/main.css': '@import "base.css"; p { margin-top: 3px }',
        'css/base.css': 'p { margin-top: 9px; padding-top: 4px }',
      },
    );
    final style = doc.styles.styleOf(doc.byId('p'));
    expect(style.pxOf(Prop.marginTop), 3);
    expect(style.pxOf(Prop.paddingTop), 4);
    expect(doc.dependencies, containsAll(['css/main.css', 'css/base.css']));
  });

  test('media attributes scope a sheet', () {
    final doc = make(
      '<style media="(min-width: 5000px)">p { color: red }</style><p id="p">x</p>',
    );
    expect(doc.styles.styleOf(doc.byId('p')).color, 0xFF000000);
  });

  test('missing sheets are skipped and styles reload after a change', () {
    final doc = make(
      '<link rel="stylesheet" href="gone.css"><style>p { color: red }</style><p id="p">x</p>',
    );
    expect(doc.styles.styleOf(doc.byId('p')).color, 0xFFFF0000);
    final style = doc.byTag('style');
    doc.arena.clearChildren(style);
    doc.reloadStyles();
    expect(doc.styles.styleOf(doc.byId('p')).color, 0xFF000000);
  });

  test('the pumped viewport drives vh units and media queries', () {
    final doc = make(
      '<style>body { padding-top: 25vh } @media (max-width: 500px) { p { color: red } }</style><p id="p">x</p>',
    );
    doc.pump(800, 400);
    // Quirks mode drops the paragraph's own top margin below the padding.
    expect(doc.layout.borderBoxInDocument(doc.byId('p')).top, 100);
    expect(doc.styles.styleOf(doc.byId('p')).color, 0xFF000000);
    doc.pump(400, 200);
    expect(doc.layout.borderBoxInDocument(doc.byId('p')).top, 50);
    expect(doc.styles.styleOf(doc.byId('p')).color, 0xFFFF0000);
  });

  test('a resize that touches no media rule or viewport unit keeps styles', () {
    final doc = make('<style>p { color: red }</style><p id="p">x</p>');
    doc.pump(800, 600);
    final before = doc.styles.stats.nodesStyled;
    doc.pump(700, 500);
    expect(doc.styles.stats.nodesStyled, before);
  });

  test('@import with a media query only applies when it matches', () {
    final doc = make(
      '<html><head><link rel="stylesheet" href="main.css"></head><body><p id="p">x</p></body></html>',
      files: {
        'main.css':
            '@import url("light.css"); @import url("dark.css") (prefers-color-scheme: dark);',
        'light.css': 'p { width: 11px }',
        'dark.css': 'p { width: 22px }',
      },
    );
    doc.pump(400, 300);
    expect(doc.layout.width(doc.byId('p')), 11);
  });
}
