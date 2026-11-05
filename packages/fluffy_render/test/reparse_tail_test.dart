import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

import 'streamed_markdown.dart';

const _sheet =
    'html { font-size: 10px } pre { padding: 4px; background: #eee } '
    'table { border-collapse: collapse } td, th { border: 1px solid #999 } '
    'li:last-child { margin-bottom: 3px }';

final _fonts = FontResolver(
  sansSerif: 'Ahem',
  monospace: 'Ahem',
  serif: 'Ahem',
);
final _atoms = documentAtoms();
final _pool = StylePool();

FluffyDocument _document() => FluffyDocument(
  fonts: _fonts,
  styleOnDemand: false,
  atoms: _atoms,
  stylePool: _pool,
)..extraSheets.add(_sheet);

String _page(String html) => '<!doctype html>$html';

FluffyDocument _whole(String html) => _document()
  ..parse(StringSourceText(_page(html)))
  ..applyStyles()
  ..pump(400, 600);

/// What a document's tree, styles and layout come to, node by node.
List<String> _snapshot(FluffyDocument document) {
  final arena = document.arena;
  final engine = document.layout;
  String rect(ui.Rect box) => [
    box.left,
    box.top,
    box.width,
    box.height,
  ].map((value) => value.toStringAsFixed(2)).join(',');
  return [
    'height ${engine.documentHeight}',
    for (var node = 0; node < arena.length; node++)
      [
        node,
        arena.atoms.resolve(arena.tagAtom[node]),
        arena.parentIdx[node],
        arena.subtreeSize[node],
        if (arena.tagAtom[node] == Atoms.text) arena.textOf(node),
        if (arena.isElement(node)) ...[
          arena.styleId[node],
          rect(engine.borderBoxInDocument(node)),
        ],
        for (final run in engine.store.runs[node] ?? const <InlineRun>[])
          'run ${run.x},${run.y},${run.width},${run.height}',
      ].join(' '),
  ];
}

void main() {
  test('every step of a streamed reply lays out as the whole page does', () {
    final steps = streamedHtml();
    final streamed = _document()
      ..parse(StringSourceText(_page(steps.first)))
      ..applyStyles()
      ..pump(400, 600);
    var kept = 0;
    var whole = 0;
    for (final html in steps.skip(1)) {
      final cut = streamed.reparseTail(StringSourceText(_page(html)));
      switch (cut == DocumentArena.noNode) {
        case true:
          whole++;
          streamed
            ..parse(StringSourceText(_page(html)))
            ..applyStyles();
        case false:
          kept++;
      }
      streamed.pump(400, 600);
      expect(streamed.arena.isLinear, isTrue);
      final fresh = _whole(html);
      expect(_snapshot(streamed), _snapshot(fresh), reason: html);
      fresh.dispose();
    }
    // Only the first steps, before the body has a block that ended, are
    // parsed whole.
    expect(kept, greaterThan(steps.length * 9 ~/ 10));
    expect(whole, lessThan(5));
    streamed.dispose();
  });

  test('the blocks before the change keep their nodes, styles and '
      'paragraphs', () {
    final steps = streamedHtml();
    final before = steps[steps.length ~/ 2];
    final after = steps[steps.length ~/ 2 + 1];
    final document = _document()
      ..parse(StringSourceText(_page(before)))
      ..applyStyles()
      ..pump(400, 600);
    final runs = {
      for (final MapEntry(key: node, value: list)
          in document.layout.store.runs.entries)
        node: list,
    };
    final styled = document.styles.stats.nodesStyled;
    final cut = document.reparseTail(StringSourceText(_page(after)));
    expect(cut, greaterThan(runs.keys.reduce(math.min)));
    document.pump(400, 600);
    final newNodes = document.arena.length - cut;
    // The new nodes, the block before them and the boxes holding them.
    expect(
      document.styles.stats.nodesStyled - styled,
      lessThanOrEqualTo(newNodes + 4),
    );
    for (final MapEntry(key: node, value: list) in runs.entries) {
      if (node >= cut) continue;
      expect(identical(document.layout.store.runs[node], list), isTrue);
    }
    document.dispose();
  });
}
