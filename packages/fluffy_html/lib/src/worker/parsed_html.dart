import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';

/// A document parsed on a worker isolate, ready to be adopted by an arena on
/// the isolate that shows it.
///
/// The atom ids in its lanes are those of a copy of [AtomTable.shared] as it
/// was when the parse was asked for, with [newAtoms] added from [atomBase]
/// on. [adoptInto] maps them to the adopting arena's table, which is a cheap
/// pass over the lanes only when the two disagree.
final class ParsedHtml {
  const ParsedHtml({
    required this.text,
    required this.lanes,
    required this.root,
    required this.bufferId,
    required this.styleNodes,
    required this.scriptNodes,
    required this.linkNodes,
    required this.quirksMode,
    required this.hasDeclarativeShadow,
    required this.atomBase,
    required this.newAtoms,
  });

  /// The decoded markup the spans index into.
  final String text;
  final ArenaLanes lanes;
  final int root;

  /// The source id the spans name, as the worker's arena gave it out.
  final int bufferId;
  final Int32List styleNodes;
  final Int32List scriptNodes;
  final Int32List linkNodes;
  final bool quirksMode;

  /// Whether a `<template shadowrootmode>` is in the page, so attaching
  /// declarative shadow roots needs a walk of the tree.
  final bool hasDeclarativeShadow;

  /// The length of the shared table the parse started from.
  final int atomBase;

  /// Names the parse interned beyond [atomBase], in id order.
  final List<String> newAtoms;

  /// Number of nodes parsed.
  int get nodeCount => lanes.nodeCount;

  /// Makes the parsed nodes [arena]'s own and returns what the parse found.
  /// [arena] must be empty, new or [DocumentArena.reset].
  HtmlParseResult adoptInto(DocumentArena arena) {
    _mapAtoms(arena.atoms);
    final buffer = arena.registerSource(StringSourceText(text));
    if (buffer != bufferId) _moveBuffer(bufferId, buffer);
    arena.adoptLanes(lanes);
    return HtmlParseResult(
      root: root,
      bufferId: buffer,
      styleNodes: styleNodes.toList(),
      scriptNodes: scriptNodes.toList(),
      linkNodes: linkNodes.toList(),
      quirksMode: quirksMode,
    );
  }

  void _mapAtoms(AtomTable atoms) {
    // Ids below the base mean the same names when the table was copied from
    // the shared one after it had them; the seeded ids always do.
    final start = switch (atoms.hasPrefixOf(AtomTable.shared, atomBase)) {
      true => atomBase,
      false => Atoms.seed.length,
    };
    final count = atomBase + newAtoms.length - start;
    if (count <= 0) return;
    final map = Int32List(count);
    var same = true;
    for (var index = 0; index < count; index++) {
      final id = start + index;
      final name = switch (id < atomBase) {
        true => AtomTable.shared.resolve(id),
        false => newAtoms[id - atomBase],
      };
      final mapped = atoms.intern(name);
      map[index] = mapped;
      if (mapped != id) same = false;
    }
    if (!same) lanes.remapAtoms(start, map);
  }

  void _moveBuffer(int from, int to) {
    void move(Int32List lane, int count) {
      for (var index = 0; index < count; index++) {
        if (lane[index] == from) lane[index] = to;
      }
    }

    move(lanes.bufferId, lanes.nodeCount);
    move(lanes.attrBuffer, lanes.attrCount);
  }
}
