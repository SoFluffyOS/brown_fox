import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/document/markdown_source_map.dart';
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
final class MarkdownDocument implements DocumentBuilder {
  MarkdownDocument({this.gfm = true});

  /// Whether GitHub's extensions are read: tables, task lists,
  /// strikethrough, extended autolinks, the tag filter and footnotes.
  final bool gfm;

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
  String get text => _builder?.text ?? '';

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
      _ => MarkdownBuilder(arena, gfm: gfm),
    };
    _builder = builder;
    _pendingBlock = -1;
    final result = builder.build(text);
    _result = result;
    return result;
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
    final first = _firstBlockToParse(builder, text, kept);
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
  /// setext underline does.
  static int _firstBlockToParse(
    MarkdownBuilder builder,
    String text,
    int kept,
  ) {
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
    if (blocks.lineStart[topLevel.block[holder]] == lineStart) first--;
    // Blocks that start on the same line go together.
    while (first > 0 &&
        blocks.lineStart[topLevel.block[first - 1]] ==
            blocks.lineStart[topLevel.block[first]]) {
      first--;
    }
    return first;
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
