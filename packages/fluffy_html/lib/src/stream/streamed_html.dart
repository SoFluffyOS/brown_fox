import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';
import 'package:fluffy_html/src/stream/parsed_chunk.dart';

/// A page put together from the [ParsedChunk]s of a parse that runs while
/// it downloads, in the arena that shows it.
///
/// Chunks are taken as they arrive with [receive]; [advance] adds their
/// nodes in document order and stops right after a script the parser would
/// wait for, so the script runs with the nodes before it in the tree and
/// none after, as in a browser. The page's host runs it and calls
/// [advance] again. Nodes are added past the end of [arena].
final class StreamedHtml {
  StreamedHtml(this.arena, {required bool quirksMode}) {
    _buffer = arena.registerSource(source);
    _applier = ArenaChunkApplier(arena, _buffer);
    result = HtmlParseResult(
      root: 0,
      bufferId: _buffer,
      styleNodes: [],
      scriptNodes: [],
      linkNodes: [],
      quirksMode: quirksMode,
    );
  }

  final DocumentArena arena;

  /// The text of every chunk so far.
  final GrowableSourceText source = GrowableSourceText(64 * 1024);
  late final int _buffer;
  late final ArenaChunkApplier _applier;

  /// What the parse found so far; its node lists grow as nodes are added.
  late final HtmlParseResult result;

  final List<ParsedChunk> _waiting = [];

  /// The parser's id of the next node to add from the first waiting chunk.
  var _next = 0;
  var _received = false;
  var _lastReceived = false;
  var _declarativeShadow = false;

  /// Atom ids of the parse from [_mapStart] on, as [arena]'s table has them.
  Int32List? _atomMap;
  var _mapStart = -1;
  var _mapped = 0;
  var _atomsIdentical = true;

  /// Whether the last chunk arrived and every node is in the tree.
  bool get isComplete => _lastReceived && _waiting.isEmpty;

  /// Whether the last chunk arrived.
  bool get isFullyReceived => _lastReceived;

  /// Whether nodes wait to be added.
  bool get hasWaitingNodes => _waiting.isNotEmpty;

  /// Whether the page holds a `<template shadowrootmode>`, once the last
  /// chunk is in.
  bool get hasDeclarativeShadow => _declarativeShadow;

  /// Ends the page with what arrived, for a parse that failed on the way.
  void endEarly() => _lastReceived = true;

  /// Takes [chunk]'s text and atoms; its nodes wait for [advance].
  void receive(ParsedChunk chunk) {
    source.append(chunk.text);
    _mapAtoms(chunk);
    if (chunk.done) {
      _lastReceived = true;
      _declarativeShadow = chunk.hasDeclarativeShadow;
    }
    if (!_received) {
      _received = true;
      _next = chunk.nodes.firstNode;
    }
    if (chunk.nodes.nodeCount == 0 && _waiting.isEmpty) return;
    _waiting.add(chunk);
  }

  /// Adds waiting nodes in document order, up to and including the first
  /// script the parser stops at, and returns the first new node; the new
  /// nodes run from there to the arena's end. The script's element is the
  /// last node added when one stopped it.
  ({int first, int blockingScript}) advance() {
    final first = arena.length;
    while (_waiting.isNotEmpty) {
      final chunk = _waiting.first;
      final nodes = chunk.nodes;
      final stop = _nextStop(nodes, _next);
      final end = switch (stop) {
        DocumentArena.noNode => nodes.endNode,
        _ => _scriptEnd(nodes, stop),
      };
      final from = _applier.apply(nodes, from: _next, to: end);
      _collect(from);
      _next = end;
      if (_next >= nodes.endNode) {
        _waiting.removeAt(0);
        if (_waiting.isNotEmpty) _next = _waiting.first.nodes.firstNode;
      }
      if (stop != DocumentArena.noNode) {
        return (first: first, blockingScript: _applier.nodeFor(stop));
      }
    }
    return (first: first, blockingScript: DocumentArena.noNode);
  }

  /// The first script at or after the parser's [from] that the parser
  /// would wait for: a classic one without `async` or `defer`, or
  /// [DocumentArena.noNode].
  int _nextStop(ArenaChunk nodes, int from) {
    for (var node = from; node < nodes.endNode; node++) {
      if (nodes.tagAtom[node - nodes.firstNode] != Atoms.script) continue;
      if (_blocksParser(nodes, node)) return node;
    }
    return DocumentArena.noNode;
  }

  bool _blocksParser(ArenaChunk nodes, int node) {
    final type = _attribute(nodes, node, Atoms.typeAttr)?.trim().toLowerCase();
    final isClassic =
        type == null || type.isEmpty || type.contains('javascript');
    if (!isClassic) return false;
    final hasSource =
        nodes.findAttribute(node, Atoms.srcAttr) != DocumentArena.noNode;
    if (!hasSource) return true;
    final atoms = arena.atoms;
    final isAsync =
        nodes.findAttribute(node, atoms.intern('async')) !=
        DocumentArena.noNode;
    final isDeferred =
        nodes.findAttribute(node, atoms.intern('defer')) !=
        DocumentArena.noNode;
    return !isAsync && !isDeferred;
  }

  String? _attribute(ArenaChunk nodes, int node, int name) {
    final slot = nodes.findAttribute(node, name);
    if (slot == DocumentArena.noNode) return null;
    final local = slot - nodes.firstAttr;
    final start = nodes.attrStart[local];
    return decodeHtmlEntities(
      source.slice(start, start + nodes.attrLength[local]),
      inAttribute: true,
    );
  }

  /// One past the script element [script] and its text.
  static int _scriptEnd(ArenaChunk nodes, int script) {
    final next = script + 1;
    final hasText =
        next < nodes.endNode &&
        nodes.parentIdx[next - nodes.firstNode] == script;
    return switch (hasText) {
      true => next + 1,
      false => next,
    };
  }

  void _collect(int from) {
    for (var node = from; node < arena.length; node++) {
      switch (arena.tagAtom[node]) {
        case Atoms.script:
          result.scriptNodes.add(node);
        case Atoms.style:
          result.styleNodes.add(node);
        case Atoms.link:
          result.linkNodes.add(node);
      }
    }
  }

  /// Rewrites [chunk]'s atom ids to [arena]'s, which is a pass over its lanes
  /// only when the two tables disagree.
  void _mapAtoms(ParsedChunk chunk) {
    final atoms = arena.atoms;
    final base = chunk.atomBase;
    if (_mapStart < 0) {
      _mapStart = switch (atoms.hasPrefixOf(AtomTable.shared, base)) {
        true => base,
        false => Atoms.seed.length,
      };
      for (var id = _mapStart; id < base; id++) {
        _record(id, atoms.intern(AtomTable.shared.resolve(id)));
      }
    }
    for (var index = 0; index < chunk.newAtoms.length; index++) {
      final id = chunk.firstNewAtom + index;
      _record(id, atoms.intern(chunk.newAtoms[index]));
    }
    final map = _atomMap;
    if (_atomsIdentical || map == null) return;
    chunk.nodes.remapAtoms(_mapStart, Int32List.sublistView(map, 0, _mapped));
  }

  void _record(int id, int mapped) {
    final index = id - _mapStart;
    var map = _atomMap ??= Int32List(256);
    if (index >= map.length) {
      var capacity = map.length * 2;
      while (capacity <= index) {
        capacity *= 2;
      }
      map = _atomMap = Int32List(capacity)..setRange(0, map.length, map);
    }
    map[index] = mapped;
    if (index >= _mapped) _mapped = index + 1;
    if (mapped != id) _atomsIdentical = false;
  }
}
