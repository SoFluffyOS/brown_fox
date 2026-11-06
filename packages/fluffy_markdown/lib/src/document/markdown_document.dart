import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/block/block.dart';
import 'package:fluffy_markdown/src/document/arena_patch.dart';
import 'package:fluffy_markdown/src/document/markdown_source_map.dart';
import 'package:fluffy_markdown/src/editing/editing.dart';
import 'package:fluffy_markdown/src/emit/emit.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// One Markdown document in a [DocumentArena], built as the elements
/// GitHub's cmark-gfm writes, and built again from the first block an edit
/// reaches as its text changes: a reply streamed into a chat grows at its
/// end, so each update parses its last blocks alone.
///
/// An update keeps the nodes of the top-level blocks before the block that
/// holds the first changed line and the one before it, and parses the rest
/// again, in place of the old. It builds the document whole instead when
/// the link reference definitions or the footnote labels the text defines
/// change, which reach blocks anywhere.
final class MarkdownDocument implements PatchingBuilder, EditableSource {
  MarkdownDocument({
    this.gfm = true,
    this.rawHtml = true,
    this.marker,
    this.forEditing = false,
  });

  /// Whether GitHub's extensions are read: tables, task lists,
  /// strikethrough, extended autolinks, the tag filter and footnotes.
  final bool gfm;

  /// Whether raw HTML makes elements; without, it shows as text.
  final bool rawHtml;

  /// The host's mark, built as its element, or `null`.
  final MarkdownMarker? marker;

  /// Whether the document is built to be edited where it shows: blank lines
  /// show the empty paragraphs they hold, as an editor such as Typora
  /// writes them, each a `<p>` with a `<br>` over its line, so a caret
  /// stands on it and Enter makes another. Markdown shows none of them.
  final bool forEditing;

  MarkdownBuilder? _builder;
  HtmlParseResult? _result;

  // The update [prepareUpdate] readied: the top-level block it goes on
  // from, its first node and the elements open there.
  var _pendingBlock = -1;
  var _pendingCut = DocumentArena.noNode;

  // Whether the update readied changes nothing.
  var _pendingSame = false;
  List<int> _pendingOpen = const [];

  /// The Markdown last built.
  @override
  String get text => _builder?.text ?? '';

  MarkdownEditing? _editing;

  /// Edits of the document as built last, made when first asked for.
  MarkdownEditing? get editing => _editing ??= switch (sourceMap) {
    final map? => MarkdownEditing(map),
    null => null,
  };

  @override
  int? caretOffset(int node, int offset) => editing?.caretOffset(node, offset);

  @override
  (int, int)? characterRange(int node, int index) =>
      editing?.characterRange(node, index);

  @override
  (int, int)? atomNextTo(int offset, {required bool backward}) =>
      editing?.atomNextTo(offset, backward: backward);

  /// Where the place [index] of the code the code block [pre] shows, its
  /// text without the last line ending, is in the Markdown: an editor of
  /// the code shown in place of the block edits the Markdown there.
  int? codeOffset(int pre, int index) => editing?.codeOffset(pre, index);

  @override
  DocumentCaret caretAt(int offset) =>
      editing?.caretAt(offset) ?? const GapCaret(DocumentArena.noNode);

  @override
  SourceChange? change(SourceIntent intent) =>
      editing?.change(intent)?.forIntent(intent);

  /// The HTML of the document between the places [start] and [end], as
  /// the elements the range crosses, cut at its ends (see [RangeHtml]).
  String htmlBetween({required ArenaPoint start, required ArenaPoint end}) =>
      switch (sourceMap) {
        final map? => RangeHtml.of(map.arena, start: start, end: end),
        null => '',
      };

  /// The HTML of what the Markdown from offset [start] to [end] shows, or
  /// `''` when an end stands where nothing shows, such as between blocks.
  @override
  String htmlOfSource(int start, int end) {
    final from = _pointAt(start);
    final to = _pointAt(end);
    if (from == null || to == null || end <= start) return '';
    return htmlBetween(start: from, end: to);
  }

  ArenaPoint? _pointAt(int offset) => switch (caretAt(offset)) {
    TextCaret(:final node, offset: final index) => (node: node, offset: index),
    ElementCaret(:final node) => (node: node, offset: 0),
    GapCaret() => null,
  };

  /// What the last build or update made.
  HtmlParseResult? get result => _result;

  /// How the nodes map to the Markdown they come from.
  MarkdownSourceMap? get sourceMap => switch (_builder) {
    final builder? => MarkdownSourceMap(
      builder.arena,
      buffer: builder.buffer,
      text: builder.text,
    ),
    null => null,
  };

  @override
  HtmlParseResult build(DocumentArena arena, String text) {
    final builder = switch (_builder) {
      final kept? when identical(kept.arena, arena) => kept,
      _ => MarkdownBuilder(
        arena,
        gfm: gfm,
        rawHtml: rawHtml,
        marker: marker,
        forEditing: forEditing,
      ),
    };
    _builder = builder;
    _pendingBlock = -1;
    _editing = null;
    final result = builder.build(text);
    _result = result;
    return result;
  }

  /// The arena and builder [patch] builds the new text in, to tell
  /// whether it makes the same elements.
  DocumentArena? _scratchArena;
  MarkdownBuilder? _scratch;

  @override
  List<int>? patch(DocumentArena arena, String text) {
    final builder = _builder;
    if (builder == null || !identical(builder.arena, arena)) return null;
    if (builder.text == text) return const [];
    final scratchArena = switch (_scratchArena) {
      final kept? when identical(kept.atoms, arena.atoms) => kept,
      _ => DocumentArena(arena.atoms, capacity: arena.length + 16),
    };
    if (!identical(scratchArena, _scratchArena)) _scratch = null;
    _scratchArena = scratchArena;
    scratchArena.reset();
    final scratch = _scratch ??= MarkdownBuilder(
      scratchArena,
      gfm: gfm,
      rawHtml: rawHtml,
      marker: marker,
      forEditing: forEditing,
    );
    scratch.build(text);
    final before = builder.text;
    final start = _commonPrefix(before, text);
    final end = before.length - _commonSuffix(before, text, start);
    final changed = ArenaPatch.apply(
      arena,
      scratchArena,
      {
        DocumentArena.noBuffer: DocumentArena.noBuffer,
        scratch.buffer: builder.buffer,
        scratch.constants: builder.constants,
      },
      changeStart: start,
      changeEnd: end,
      shift: text.length - before.length,
    );
    if (changed == null) return null;
    builder.adopt(text, scratch);
    _editing = null;
    _pendingBlock = -1;
    return changed;
  }

  @override
  int prepareUpdate(DocumentArena arena, String text) {
    _pendingBlock = -1;
    final builder = _builder;
    if (builder == null || !identical(builder.arena, arena)) {
      return DocumentArena.noNode;
    }
    final before = builder.text;
    _pendingSame = before == text;
    if (_pendingSame) return arena.length;
    final kept = _commonPrefix(before, text);
    final first = _firstBlockToParse(
      builder,
      text,
      kept,
      appends: kept == before.length,
    );
    if (first < 0) return DocumentArena.noNode;
    final topLevel = builder.topLevel;
    final cut = topLevel.firstNode[first];
    final open = _openElements(arena, topLevel.parent[first]);
    final canCut =
        open.isNotEmpty && cut < arena.length && arena.canTruncate(cut);
    if (!canCut) return DocumentArena.noNode;
    if (!builder.parseTail(text, first)) return DocumentArena.noNode;
    _pendingBlock = first;
    _pendingCut = cut;
    _pendingOpen = open;
    return cut;
  }

  @override
  HtmlParseResult buildTail(DocumentArena arena) {
    final builder = _builder;
    final first = _pendingBlock;
    final unchanged = _result;
    if (_pendingSame && unchanged != null) {
      _pendingSame = false;
      return unchanged;
    }
    if (builder == null || first < 0) {
      throw StateError('buildTail without an update prepared');
    }
    _pendingBlock = -1;
    _editing = null;
    arena.truncate(_pendingCut);
    final result = builder.writeTail(first, _pendingOpen);
    _result = result;
    return result;
  }

  /// Shows [text] in place of the Markdown built last: builds again from
  /// the first block the change reaches, or whole. Returns the first node
  /// made again; `0` when the document was built whole.
  int update(DocumentArena arena, String text) {
    final cut = prepareUpdate(arena, text);
    if (cut == DocumentArena.noNode) {
      arena.reset();
      build(arena, text);
      return 0;
    }
    buildTail(arena);
    return cut;
  }

  /// How many characters [a] and [b] end alike with, not reaching into
  /// the [prefix] they start alike with.
  static int _commonSuffix(String a, String b, int prefix) {
    final most = switch (a.length < b.length) {
      true => a.length - prefix,
      false => b.length - prefix,
    };
    var count = 0;
    while (count < most &&
        a.codeUnitAt(a.length - 1 - count) ==
            b.codeUnitAt(b.length - 1 - count)) {
      count++;
    }
    return count;
  }

  static int _commonPrefix(String a, String b) {
    final length = switch (a.length < b.length) {
      true => a.length,
      false => b.length,
    };
    var index = 0;
    while (index < length && a.codeUnitAt(index) == b.codeUnitAt(index)) {
      index++;
    }
    return index;
  }

  /// The top-level block to parse again from for a text that reads as the
  /// last up to [kept], or `-1` for the whole: the block holding the line
  /// [kept] is on, and the one before it when that line starts a block, as
  /// a changed line may join the block before it, as a lazy line or a
  /// setext underline does. Text that only [appends] to the last cannot
  /// make a line join a block a blank line closed, nor indent it; only a
  /// list a blank line leaves open takes a line that grows into an item.
  static int _firstBlockToParse(
    MarkdownBuilder builder,
    String text,
    int kept, {
    required bool appends,
  }) {
    var lineStart = kept;
    while (lineStart > 0 && !Chars.isLineEnd(text.codeUnitAt(lineStart - 1))) {
      lineStart--;
    }
    final topLevel = builder.topLevel;
    final blocks = builder.blocks;
    var holder = -1;
    for (var index = 0; index < topLevel.length; index++) {
      if (blocks.lineStart[topLevel.block[index]] > lineStart) break;
      holder = index;
    }
    if (holder < 0) return -1;
    var first = holder;
    final startsBlock = blocks.lineStart[topLevel.block[holder]] == lineStart;
    final closedBefore =
        appends &&
        _followsBlankLine(text, lineStart) &&
        !(holder > 0 &&
            blocks.kind[topLevel.block[holder - 1]] == BlockKind.list &&
            _mayStartItem(text, lineStart));
    if (startsBlock && !closedBefore) first--;
    // Blocks that start on the same line go together.
    while (first > 0 &&
        blocks.lineStart[topLevel.block[first - 1]] ==
            blocks.lineStart[topLevel.block[first]]) {
      first--;
    }
    return first;
  }

  /// Whether the line at [lineStart] may grow into a list item, which joins
  /// a list a blank line does not close.
  static bool _mayStartItem(String text, int lineStart) {
    var cursor = lineStart;
    while (cursor < text.length &&
        Chars.isSpaceOrTab(text.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor >= text.length) return true;
    final unit = text.codeUnitAt(cursor);
    return unit == Chars.dash ||
        unit == Chars.plus ||
        unit == Chars.star ||
        Chars.isDigit(unit);
  }

  /// Whether the line before the one at [lineStart] is blank.
  static bool _followsBlankLine(String text, int lineStart) {
    var cursor = lineStart;
    if (cursor == 0) return false;
    cursor--;
    if (text.codeUnitAt(cursor) == Chars.lineFeed &&
        cursor > 0 &&
        text.codeUnitAt(cursor - 1) == Chars.carriageReturn) {
      cursor--;
    }
    while (cursor > 0) {
      final unit = text.codeUnitAt(cursor - 1);
      if (Chars.isLineEnd(unit)) return true;
      if (!Chars.isSpaceOrTab(unit)) return false;
      cursor--;
    }
    return true;
  }

  /// The elements open where the block went in: [parent] and those above
  /// it, outermost first; none when that is not inside the body.
  static List<int> _openElements(DocumentArena arena, int parent) {
    final open = <int>[];
    var inBody = false;
    for (
      var node = parent;
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    ) {
      if (arena.tagAtom[node] == Atoms.body) inBody = true;
      open.add(node);
    }
    if (!inBody) return const [];
    return open.reversed.toList();
  }
}
