import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';

/// A page whose text is all at hand, parsed into the arena that shows it a
/// piece at a time, as a browser's parser goes through a page.
///
/// [advance] adds nodes in document order and stops right after a script
/// the parser waits for, so the script runs with the nodes before it in the
/// tree and none after, or once its time is up, so a long page does not hold
/// the isolate in one block. The page's host runs the script and calls
/// [advance] again. The finished tree is the one [HtmlParser.parse] makes of
/// the same text.
final class SlicedHtml {
  SlicedHtml(this.arena, SourceText source)
    : _source = source,
      _parser = HtmlParser(arena) {
    _parser.begin(source);
  }

  final DocumentArena arena;
  final SourceText _source;
  final HtmlParser _parser;

  /// How much text one step of [advance] reads before it looks at the
  /// clock; doubled while a construct longer than that, such as a large
  /// inline script, keeps a step from parsing anything.
  static const int stepLength = 16 * 1024;

  var _step = stepLength;
  var _end = stepLength;
  var _complete = false;

  /// Whether every node is in the tree.
  bool get isComplete => _complete;

  /// How far the text is parsed.
  int get parsedLength => _parser.parsedLength;

  /// What the parse found; its node lists grow as nodes are added. Made on
  /// first read, which should follow the first [advance], so the page's
  /// quirks mode is known.
  late final HtmlParseResult result = _parser.result;

  /// Adds nodes in document order up to and including the first script the
  /// parser stops at, up to the end of the page, or, with a [budget], until
  /// that much time went by; at least one step is parsed. Returns the first
  /// new node, the new nodes running from there to the arena's end, and the
  /// script that stopped the parse, or [DocumentArena.noNode].
  ({int first, int blockingScript}) advance({Duration? budget}) {
    final first = arena.length;
    if (_complete) return (first: first, blockingScript: DocumentArena.noNode);
    final script = _parse(budget);
    _settle(first);
    return (first: first, blockingScript: script);
  }

  /// Leaves the tree as a streamed page's is between its chunks: the open
  /// elements hold every node after them, an element that was there before
  /// and took children is dirty, and what scripts cached of the tree, such
  /// as live collections, is read again.
  void _settle(int first) {
    final length = arena.length;
    for (final node in _parser.openElements) {
      arena.subtreeSize[node] = length - node;
    }
    var marked = DocumentArena.noNode;
    for (var node = first; node < length; node++) {
      final parent = arena.parentIdx[node];
      if (parent >= first || parent == marked) continue;
      if (parent == DocumentArena.noNode) continue;
      arena.markDirty(parent, DirtyFlags.all);
      marked = parent;
    }
    arena
      ..structureVersion += 1
      ..attributeVersion += 1;
  }

  int _parse(Duration? budget) {
    final clock = Stopwatch()..start();
    while (true) {
      final from = _parser.parsedLength;
      final script = _parser.feedTo(_end);
      if (script != DocumentArena.noNode) return script;
      if (_end >= _source.length) {
        _parser.finish();
        _complete = true;
        return DocumentArena.noNode;
      }
      _step = switch (_parser.parsedLength > from) {
        true => stepLength,
        false => _step * 2,
      };
      _end += _step;
      if (budget != null && clock.elapsed >= budget) {
        return DocumentArena.noNode;
      }
    }
  }

  /// Whether the page holds a `<template shadowrootmode>`.
  bool get hasDeclarativeShadow {
    final mode = arena.atoms.lookup('shadowrootmode');
    if (mode < 0) return false;
    for (var node = 0; node < arena.length; node++) {
      if (arena.tagAtom[node] == Atoms.template &&
          arena.hasAttribute(node, mode)) {
        return true;
      }
    }
    return false;
  }
}
