import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// The sheets of the `<style>` elements of [arena].
List<String> _sheets(DocumentArena arena) => [
  for (var node = 0; node < arena.length; node++)
    if (arena.tagAtom[node] == Atoms.style) arena.textContent(node),
];

/// [source] styled by a picture's walk, and by the walk a page's engine
/// restyles with, over one pool.
({DocumentArena arena, List<int> walked, List<int> restyled, StylePool pool})
_styledTwice(String source) {
  final pool = StylePool();
  StyleEngine engine(DocumentArena arena) {
    final engine = StyleEngine.svg(arena, pool: pool, sharedAtoms: true)
      ..styleOnDemand = false;
    for (final sheet in _sheets(arena)) {
      engine.addAuthorSheet(sheet);
    }
    return engine;
  }

  final atoms = svgDocumentAtoms();
  final walkedArena = DocumentArena.xml(atoms);
  SvgXmlParser(walkedArena).parse(source);
  engine(walkedArena).resolveAll();
  final restyledArena = DocumentArena.xml(atoms);
  SvgXmlParser(restyledArena).parse(source);
  engine(restyledArena)
    ..flagAll()
    ..resolveDirty();
  List<int> styles(DocumentArena arena) => [
    for (var node = 0; node < arena.length; node++)
      if (arena.isElement(node)) arena.styleId[node],
  ];
  return (
    arena: walkedArena,
    walked: styles(walkedArena),
    restyled: styles(restyledArena),
    pool: pool,
  );
}

void main() {
  test('a picture is styled as a page restyles it, over the corpus', () {
    final files = [
      for (final entity in Directory('tool/corpus').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.svg')) entity,
    ];
    expect(files, isNotEmpty);
    for (final file in files) {
      final styled = _styledTwice(file.readAsStringSync());
      expect(styled.walked, styled.restyled, reason: file.path);
    }
  });

  test('sheets, nesting, media, importance and presentation attributes', () {
    const source = '''
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40">
  <style>
    :root { --tone: teal; color: navy }
    @media (min-width: 1px) { rect.a { fill: var(--tone) } }
    @media (max-width: 1px) { rect.a { fill: red } }
    g { stroke: green; & > circle { stroke-width: 3 } }
    #b { fill: orange !important }
    rect:first-child { opacity: 0.5 }
    g circle + rect { stroke: currentColor }
    @property --size { syntax: '<length>'; inherits: false; initial-value: 2px }
  </style>
  <rect class="a" width="4" height="4" fill="blue"/>
  <g fill="purple" style="--tone: gold">
    <circle id="b" r="2" fill="black" style="fill: lime"/>
    <rect class="a" width="2" height="2" stroke-width="var(--size)"/>
  </g>
</svg>''';
    final styled = _styledTwice(source);
    expect(styled.walked, styled.restyled);
    final values = {
      for (final id in styled.walked) styled.pool[id].numberOf(Prop.fill),
    };
    expect(values.length, greaterThan(2));
  });
}
