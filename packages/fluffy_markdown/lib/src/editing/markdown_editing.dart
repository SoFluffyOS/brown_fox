import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/document/markdown_source_map.dart';
import 'package:fluffy_markdown/src/editing/block_edits.dart';
import 'package:fluffy_markdown/src/editing/edit_list.dart';
import 'package:fluffy_markdown/src/editing/editing_context.dart';
import 'package:fluffy_markdown/src/editing/markdown_tree.dart';

/// Edits a Markdown document where it is shown: maps carets between its
/// text nodes and its Markdown, and turns each [SourceIntent] into the
/// edits of the Markdown that do it. See `MarkdownCarets` for where typed
/// text goes at the edges of emphasis, code and links.
final class MarkdownEditing {
  MarkdownEditing(MarkdownSourceMap map)
    : context = EditingContext(MarkdownTree(map));

  final EditingContext context;
  late final BlockEdits _blocks = BlockEdits(context);

  String get text => context.text;

  int? caretOffset(int node, int offset) =>
      context.carets.caretOffset(node, offset);

  (int, int)? characterRange(int node, int index) =>
      context.carets.characterRange(node, index);

  (int, int)? atomNextTo(int offset, {required bool backward}) =>
      context.carets.atomNextTo(_clamp(offset), backward: backward);

  DocumentCaret caretAt(int offset) =>
      context.carets.caretAt(offset.clamp(0, text.length));

  SourceChange? change(SourceIntent intent) => switch (intent) {
    ReplaceText(:final start, :final end, text: final inserted) => _replace(
      _clamp(start),
      _clamp(end),
      inserted,
    ),
    JoinBlock(:final offset, :final backward) => _blocks.join(
      _clamp(offset),
      backward: backward,
    ),
    SplitBlock(:final start, :final end) => _ordered(start, end, _blocks.split),
    BreakLine(:final start, :final end) => _ordered(
      start,
      end,
      _blocks.breakLine,
    ),
    IndentItems(:final start, :final end, :final outdent) => _ordered(
      start,
      end,
      (from, to) => _blocks.lists.indent(from, to, outdent: outdent),
    ),
    ToggleTask(:final node) => _toggle(node),
  };

  int _clamp(int offset) => offset.clamp(0, text.length);

  SourceChange? _ordered(
    int start,
    int end,
    SourceChange? Function(int start, int end) edit,
  ) {
    final from = _clamp(start);
    final to = _clamp(end);
    return switch (from <= to) {
      true => edit(from, to),
      false => edit(to, from),
    };
  }

  SourceChange? _replace(int start, int end, String inserted) {
    final from = switch (start <= end) {
      true => start,
      false => end,
    };
    final to = switch (start <= end) {
      true => end,
      false => start,
    };
    if (from == to && inserted.isEmpty) return null;
    final edits = EditList();
    context.removeRange(
      edits,
      from,
      to,
      keep: switch (inserted.isEmpty) {
        true => null,
        false => from,
      },
    );
    edits.insert(from, _typed(inserted, from));
    if (edits.isEmpty) return null;
    return edits.changeWithCaret(from);
  }

  /// [inserted] as it goes in at [offset]: its lines stay in the quotes
  /// and items around, and text typed on a line of its own after a block
  /// starts a block of its own.
  String _typed(String inserted, int offset) {
    final continued = context.continued(inserted, offset);
    final caret = context.carets.caretAt(offset);
    if (caret is! GapCaret || continued.isEmpty) return continued;
    final tree = context.tree;
    final line = tree.lineStart(offset);
    final previousLine = switch (line) {
      0 => -1,
      _ => tree.lineStart(line - 1),
    };
    final followsText =
        previousLine >= 0 &&
        !tree.showsNothing(previousLine) &&
        context.text.substring(line, offset).trim().isEmpty;
    if (!followsText) return continued;
    return '\n$continued';
  }

  SourceChange? _toggle(int node) {
    final tree = context.tree;
    if (node < 0 || node >= tree.arena.length) return null;
    var item = node;
    while (item != EditingContext.noNode && tree.tagOf(item) != Atoms.li) {
      item = tree.parentOf(item);
    }
    if (item == EditingContext.noNode) return null;
    return _blocks.lists.toggle(item);
  }
}
