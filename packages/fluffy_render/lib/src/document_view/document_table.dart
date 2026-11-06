import 'dart:ui';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';

/// A table of a page: its element and its border box in the view's
/// coordinates, for a host to anchor a control to or to read the table of.
final class DocumentTable {
  const DocumentTable({required this.node, required this.rect});

  /// The `table` element's node in the document the view shows.
  final int node;

  final Rect rect;

  @override
  bool operator ==(Object other) =>
      other is DocumentTable && other.node == node && other.rect == rect;

  @override
  int get hashCode => Object.hash(node, rect);

  @override
  String toString() => 'DocumentTable($node, $rect)';
}

/// Finds the tables of a laid-out document.
abstract final class DocumentTables {
  /// Every table that has a box, in document order, so a table comes
  /// before the tables inside it.
  static List<DocumentTable> read(FluffyDocument document) {
    final arena = document.arena;
    final engine = document.layout;
    return [
      for (var node = 0; node < arena.length; node++)
        if (arena.tagAtom[node] == Atoms.table)
          if (engine.borderBoxInDocument(node) case final rect
              when !rect.isEmpty)
            DocumentTable(node: node, rect: rect),
    ];
  }

  /// The innermost table at [position] of a laid-out [document], or `null`.
  static DocumentTable? at(FluffyDocument document, Offset position) {
    final arena = document.arena;
    var node = HitTester(
      document.layout,
    ).hitTest(position.dx, position.dy);
    while (node > 0) {
      if (arena.tagAtom[node] == Atoms.table) {
        final rect = document.layout.borderBoxInDocument(node);
        return switch (rect.contains(position)) {
          true => DocumentTable(node: node, rect: rect),
          false => null,
        };
      }
      node = arena.parentIdx[node];
    }
    return null;
  }

  /// The innermost of [tables] holding [position].
  static DocumentTable? within(List<DocumentTable> tables, Offset position) {
    for (var index = tables.length - 1; index >= 0; index--) {
      if (tables[index].rect.contains(position)) return tables[index];
    }
    return null;
  }
}
