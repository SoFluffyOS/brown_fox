import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/block/block.dart';
import 'package:fluffy_markdown/src/emit/emit.dart';
import 'package:fluffy_markdown/src/inline/inline.dart';
import 'package:fluffy_markdown/src/refs/refs.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// Writes a Markdown document into a [DocumentArena] as the elements
/// GitHub's cmark-gfm would write as HTML: blocks from the [BlockTable],
/// inlines from the [InlineTree] of each leaf, raw HTML through the HTML
/// parser in place. Text and attribute values are spans of the Markdown
/// source wherever the source reads as they do.
final class MarkdownBuilder {
  MarkdownBuilder(
    this.arena, {
    this.gfm = true,
    this.rawHtml = true,
    this.marker,
    this.forEditing = false,
  }) : atoms = MarkdownAtoms.of(arena.atoms) {
    _blockParser
      ..gfm = gfm
      ..htmlBlocks = rawHtml;
    _inlines
      ..gfm = gfm
      ..rawHtml = rawHtml;
    if (marker case final mark?) {
      _inlines
        ..markerOpen = mark.openUnit
        ..markerClose = mark.closeUnit;
      _markerTag = arena.atoms.intern(mark.tag);
      _markerAttribute = arena.atoms.intern(mark.attribute);
    }
  }

  final DocumentArena arena;
  final MarkdownAtoms atoms;

  /// Whether GitHub's extensions are read.
  final bool gfm;

  /// Whether raw HTML in the Markdown makes elements; without, it shows as
  /// the text it is, as a chat that shows what was written does.
  final bool rawHtml;

  /// The host's mark, built as its element, or `null`.
  final MarkdownMarker? marker;
  var _markerTag = -1;

  /// Whether the document is built to be edited where it shows: see
  /// [_writeEmptyLines].
  final bool forEditing;
  var _markerAttribute = -1;

  final BlockTable blocks = BlockTable(8);
  final LinkDefinitions definitions = LinkDefinitions();
  late final BlockParser _blockParser = BlockParser(blocks, definitions);
  // Scratch for one leaf at a time, shared by every builder of the isolate
  // so a document kept for its updates holds none of it.
  static final InlineTree _tree = InlineTree();
  late final InlineParser _inlines = InlineParser(_tree, definitions);
  static final Subject _subject = Subject();
  final Footnotes footnotes = Footnotes();

  /// The top-level blocks as they were written, for updates.
  final TopLevelBlocks topLevel = TopLevelBlocks();

  late HtmlParser _html;
  var _text = '';
  var _buffer = DocumentArena.noBuffer;
  var _constants = DocumentArena.noBuffer;

  /// The source buffer the document's spans point into.
  int get buffer => _buffer;

  /// The Markdown last built.
  String get text => _text;

  /// The buffer of the text the builder writes where Markdown holds none.
  int get constants => _constants;

  /// Takes [text] as the Markdown built, its nodes made in place by
  /// another builder's build of it, [built]: reads its blocks again for
  /// later updates, without writing any.
  void adopt(String text, MarkdownBuilder built) {
    _text = text;
    arena.replaceSource(_buffer, StringSourceText(text));
    definitions.clear();
    footnotes.clear();
    _blockParser
      ..begin(text)
      ..parseLines(0)
      ..finish();
    footnotes.collect(text, blocks);
    topLevel.clear();
    var block = blocks.firstChild[0];
    for (var index = 0; index < built.topLevel.length; index++) {
      topLevel.add(
        block: block,
        firstNode: built.topLevel.firstNode[index],
        parent: built.topLevel.parent[index],
        footnoteMark: built.topLevel.footnoteMark[index],
      );
      if (block != BlockTable.none) block = blocks.next[block];
    }
  }

  /// Builds [text] into the arena, which must be empty or reset.
  HtmlParseResult build(String text) {
    _text = text;
    _html = HtmlParser(arena)..beginHosted(StringSourceText(text));
    _buffer = _html.buffer;
    _constants = arena.registerSource(
      const StringSourceText(MarkdownConstants.text),
    );
    _prepareHtml();
    definitions.clear();
    footnotes.clear();
    _blockParser
      ..begin(text)
      ..parseLines(0)
      ..finish();
    footnotes.collect(text, blocks);
    topLevel.clear();
    _writeTopLevel(blocks.firstChild[0]);
    _writeFootnotes();
    return _html.finishHosted(end: text.length);
  }

  /// Parses the blocks of [text] from the [first]th top-level block on,
  /// keeping those before it and what they defined: [text] reads as the
  /// Markdown built last up to where that block's first line starts.
  /// Returns whether what the blocks before it read stays as it was: false
  /// when the link reference definitions or the footnote labels changed,
  /// and the document must be built whole.
  bool parseTail(String text, int first) {
    final block = topLevel.block[first];
    final restart = blocks.lineStart[block];
    final definitionsBefore = definitions.snapshot();
    final labelsBefore = footnotes.labels;
    definitions.forgetFrom(restart);
    _text = text;
    _blockParser
      ..resume(text, block)
      ..parseLines(restart)
      ..finish();
    if (!definitions.sameAs(definitionsBefore)) return false;
    footnotes.collect(text, blocks);
    return footnotes.sameLabels(labelsBefore);
  }

  /// Writes the blocks [parseTail] parsed into the arena, truncated at the
  /// first node of the [first]th top-level block, whose open elements there
  /// are [open], outermost first.
  HtmlParseResult writeTail(int first, List<int> open) {
    final block = topLevel.block[first];
    final source = StringSourceText(_text);
    arena.replaceSource(_buffer, source);
    _html = HtmlParser(arena)
      ..resumeHosted(
        source,
        buffer: _buffer,
        offset: blocks.lineStart[block],
        open: open,
      );
    _prepareHtml();
    footnotes.forgetFrom(topLevel.footnoteMark[first]);
    topLevel.truncate(first);
    var resumed = blocks.firstChild[0];
    while (resumed != BlockTable.none && resumed < block) {
      resumed = blocks.next[resumed];
    }
    _writeTopLevel(resumed);
    _writeFootnotes();
    return _html.finishHosted(end: _text.length);
  }

  void _prepareHtml() {
    if (gfm) _html.refusedTags = atoms.refusedTags;
  }

  void _writeTopLevel(int first) {
    var block = first;
    while (block != BlockTable.none) {
      topLevel.add(
        block: block,
        firstNode: arena.length,
        parent: _html.insertionParent,
        footnoteMark: footnotes.mark,
      );
      final next = blocks.next[block];
      _pendingBreakLine = -1;
      if (forEditing) {
        if (block == blocks.firstChild[0]) {
          _writeEmptyLines(0, blocks.lineStart[block], leading: true);
        }
        final to = switch (next) {
          BlockTable.none => _text.length,
          _ => blocks.lineStart[next],
        };
        _writeBlock(block);
        final end = math.max(_endOf(block), _pendingBreakLine);
        _writeEmptyLines(_lineAfter(end), to, leading: false);
      } else {
        _writeBlock(block);
      }
      block = next;
    }
  }

  /// Where [block]'s Markdown ends: an unclosed code block's blank lines at
  /// the end of the text are its own.
  int _endOf(int block) {
    final count = blocks.lineCount[block];
    if (count == 0) return blocks.end[block];
    final last = blocks.lineContentEnd[blocks.firstLine[block] + count - 1];
    return math.max(blocks.end[block], last);
  }

  /// The start of the line after the one [offset] is on, or past the
  /// text's end when it is on the last.
  int _lineAfter(int offset) {
    var cursor = offset.clamp(0, _text.length);
    while (cursor < _text.length &&
        !Chars.isLineEnd(_text.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor >= _text.length) return _text.length + 1;
    final crlf =
        _text.codeUnitAt(cursor) == Chars.carriageReturn &&
        cursor + 1 < _text.length &&
        _text.codeUnitAt(cursor + 1) == Chars.lineFeed;
    return cursor +
        switch (crlf) {
          true => 2,
          false => 1,
        };
  }

  /// Writes an empty paragraph, a `<p>` with a `<br>` that gives it its
  /// line, for each empty paragraph the blank lines from [from] up to [to]
  /// hold, as an editor such as Typora writes them: a blank line between
  /// two blank lines, the paragraphs' own, and at the end of the text one
  /// after a blank line; before the first block, a blank line before
  /// another. Each stands over its line, where a caret in it types. Markdown
  /// shows none of them, so the text stays as any other tool reads it.
  void _writeEmptyLines(int from, int to, {required bool leading}) {
    final atEnd = to >= _text.length;
    final starts = <int>[];
    var line = from;
    while (line < to || (atEnd && line == _text.length)) {
      final end = _lineAfter(line);
      final lineEnd = math.min(end, _text.length);
      var blank = true;
      for (var cursor = line; cursor < lineEnd; cursor++) {
        final unit = _text.codeUnitAt(cursor);
        if (Chars.isSpaceOrTab(unit) || Chars.isLineEnd(unit)) continue;
        blank = false;
        break;
      }
      if (!blank) starts.clear();
      if (blank) starts.add(line);
      if (end > _text.length) break;
      line = end;
    }
    final count = starts.length;
    for (
      var index = switch (leading) {
        true => 0,
        false => 1,
      };
      index < count;
      index += 2
    ) {
      final last = index + 1 >= count;
      if (last && !atEnd) break;
      final start = starts[index];
      _html.openElement(Atoms.p, start: start, end: start);
      _html.openElement(Atoms.br, start: start, end: start);
      _html.closeElement(Atoms.p, end: start);
    }
  }

  void _writeChildren(int parent) {
    var child = blocks.firstChild[parent];
    while (child != BlockTable.none) {
      _writeBlock(child);
      child = blocks.next[child];
    }
  }

  int _open(int tag, int block) {
    _pendingBreakLine = -1;
    return _html.openElement(
      tag,
      start: blocks.start[block],
      end: blocks.start[block],
    );
  }

  void _close(int tag, int block) {
    final end = math.max(blocks.end[block], _pendingBreakLine);
    _html.closeElement(
      tag,
      end: switch (end < blocks.start[block]) {
        true => blocks.start[block],
        false => end,
      },
    );
  }

  /// A rule is empty, so its element closes where its Markdown ends.
  void _writeRule(int block) {
    final start = blocks.start[block];
    _html.openElement(
      Atoms.hr,
      start: start,
      end: math.max(start, blocks.end[block]),
    );
  }

  void _writeBlock(int block) {
    switch (blocks.kind[block]) {
      case BlockKind.paragraph:
        _writeParagraph(block);
      case BlockKind.heading:
        final tag = Atoms.h1 + blocks.data0[block] - 1;
        _open(tag, block);
        _writeLines(block);
        _close(tag, block);
      case BlockKind.blockQuote:
        if (_alertOf(block) case final alert?) {
          _writeAlert(block, alert);
          return;
        }
        _open(Atoms.blockquote, block);
        _writeChildren(block);
        _close(Atoms.blockquote, block);
      case BlockKind.list:
        _writeList(block);
      case BlockKind.item:
        _writeItem(block);
      case BlockKind.thematicBreak:
        _writeRule(block);
      case BlockKind.codeBlock:
        _writeCode(block);
      case BlockKind.htmlBlock:
        _writeHtmlBlock(block);
      case BlockKind.table:
        _writeTable(block);
      case BlockKind.footnoteDefinition:
        break;
    }
  }

  /// The alert [quote] is, as GitHub reads one: a quote at the top of the
  /// document whose first paragraph starts with a line that is only the
  /// alert's marker, with more in the quote than that line.
  MarkdownAlert? _alertOf(int quote) {
    if (!gfm) return null;
    final parent = blocks.parent[quote];
    final isTopLevel =
        parent != BlockTable.none && blocks.kind[parent] == BlockKind.document;
    final paragraph = blocks.firstChild[quote];
    final startsWithParagraph =
        paragraph != BlockTable.none &&
        blocks.kind[paragraph] == BlockKind.paragraph &&
        blocks.lineCount[paragraph] > 0;
    if (!isTopLevel || !startsWithParagraph) return null;
    final holdsMore =
        blocks.lineCount[paragraph] > 1 ||
        blocks.next[paragraph] != BlockTable.none;
    if (!holdsMore) return null;
    final line = blocks.firstLine[paragraph];
    return MarkdownAlert.markedBy(
      _text,
      blocks.lineContentStart[line],
      blocks.lineContentEnd[line],
    );
  }

  /// An alert as GitHub writes it: a box over the quote's Markdown with the
  /// alert's title and icon, then the quote's content without its marker.
  void _writeAlert(int quote, MarkdownAlert alert) {
    final box = _open(Atoms.div, quote);
    arena.addAttributeValue(
      box,
      name: Atoms.classAttr,
      value: 'markdown-alert ${alert.className}',
    );
    _parseCopy(alert.titleMarkup);
    final paragraph = blocks.firstChild[quote];
    if (blocks.lineCount[paragraph] > 1) _writeParagraphAfterMarker(paragraph);
    var child = blocks.next[paragraph];
    while (child != BlockTable.none) {
      _writeBlock(child);
      child = blocks.next[child];
    }
    _close(Atoms.div, quote);
  }

  /// The paragraph an alert's marker starts, from the line after it.
  void _writeParagraphAfterMarker(int paragraph) {
    final second = blocks.firstLine[paragraph] + 1;
    final start = blocks.lineContentStart[second];
    _pendingBreakLine = -1;
    _html.openElement(Atoms.p, start: start, end: start);
    _writeLines(paragraph, paragraph: true, skippedLines: 1);
    final backrefs = footnotes.backrefsInParagraph(blocks, paragraph);
    if (backrefs >= 0) _writeBackrefs(backrefs);
    _close(Atoms.p, paragraph);
  }

  bool _isTight(int paragraph) {
    final parent = blocks.parent[paragraph];
    if (parent == BlockTable.none) return false;
    final grandparent = blocks.parent[parent];
    if (grandparent == BlockTable.none) return false;
    return blocks.kind[grandparent] == BlockKind.list &&
        blocks.hasFlag(grandparent, BlockTable.tight);
  }

  void _writeParagraph(int block) {
    final backrefs = footnotes.backrefsInParagraph(blocks, block);
    if (_isTight(block)) {
      _writeLines(block, paragraph: true);
      if (backrefs >= 0) _writeBackrefs(backrefs);
      return;
    }
    _open(Atoms.p, block);
    _writeLines(block, paragraph: true);
    if (backrefs >= 0) _writeBackrefs(backrefs);
    _close(Atoms.p, block);
  }

  void _writeList(int block) {
    final ordered = blocks.data0[block] > 0xFF;
    final tag = switch (ordered) {
      true => Atoms.ol,
      false => Atoms.ul,
    };
    final node = _open(tag, block);
    final start = blocks.data1[block];
    if (ordered && start != 1) {
      final written = start.toString();
      final at = blocks.start[block];
      final readsSame = _sourceReads(at, at + written.length, written);
      switch (readsSame) {
        case true:
          arena.addAttribute(
            node,
            name: atoms.start,
            buffer: _buffer,
            start: at,
            length: written.length,
          );
        case false:
          arena.addAttributeValue(node, name: atoms.start, value: written);
      }
    }
    _writeChildren(block);
    _close(tag, block);
  }

  void _writeItem(int block) {
    _open(Atoms.li, block);
    final task = blocks.data4[block];
    if (task != 0) {
      final input = _html.openElement(
        Atoms.input,
        start: blocks.start[block],
        end: blocks.start[block],
      );
      _constantAttribute(
        input,
        Atoms.typeAttr,
        MarkdownConstants.checkbox,
        8,
      );
      if (task == 2) {
        _constantAttribute(input, Atoms.checked, MarkdownConstants.empty, 0);
      }
      _constantAttribute(input, Atoms.disabled, MarkdownConstants.empty, 0);
      _html.addText(MarkdownConstants.spaces, 1, buffer: _constants);
    }
    _writeChildren(block);
    _close(Atoms.li, block);
  }

  void _constantAttribute(int node, int name, int start, int length) {
    arena.addAttribute(
      node,
      name: name,
      buffer: _constants,
      start: start,
      length: length,
    );
  }

  void _writeCode(int block) {
    _open(Atoms.pre, block);
    final code = _html.openElement(
      Atoms.code,
      start: blocks.start[block],
      end: blocks.start[block],
    );
    final fenced = blocks.data0[block] != 0;
    if (fenced && blocks.data4[block] > blocks.data3[block]) {
      final infoStart = blocks.data3[block];
      var wordEnd = infoStart;
      while (wordEnd < blocks.data4[block] &&
          !Chars.isAsciiSpace(_text.codeUnitAt(wordEnd))) {
        wordEnd++;
      }
      final language = Entities.unescape(_text, infoStart, wordEnd);
      arena.addAttributeValue(
        code,
        name: Atoms.classAttr,
        value: 'language-$language',
      );
    }
    _writeCodeText(block);
    _html.closeElement(Atoms.code, end: blocks.end[block]);
    _close(Atoms.pre, block);
  }

  /// The lines of a code block, each with its line ending: a span of the
  /// source when they follow each other there, a text of its own else.
  void _writeCodeText(int block) {
    final first = blocks.firstLine[block];
    final count = blocks.lineCount[block];
    if (count == 0) return;
    final last = first + count - 1;
    var adjacent = true;
    for (var line = first; line <= last; line++) {
      final end = blocks.lineContentEnd[line];
      final endsWithLineFeed =
          end < _text.length && _text.codeUnitAt(end) == Chars.lineFeed;
      final endsText = end >= _text.length && line == last;
      final followed =
          line == last || blocks.lineContentStart[line + 1] == end + 1;
      if (blocks.lineSpaces[line] > 0 ||
          !(endsWithLineFeed || endsText) ||
          !followed) {
        adjacent = false;
        break;
      }
    }
    final start = blocks.lineContentStart[first];
    final lastEnd = blocks.lineContentEnd[last];
    if (adjacent) {
      final lastHasLineFeed = lastEnd < _text.length;
      final spanEnd = switch (lastHasLineFeed) {
        true => lastEnd + 1,
        false => lastEnd,
      };
      _codeSpan(start, spanEnd);
      if (!lastHasLineFeed) {
        _html.addText(MarkdownConstants.newline, 1, buffer: _constants);
      }
      return;
    }
    final buffer = StringBuffer();
    for (var line = first; line <= last; line++) {
      for (var space = 0; space < blocks.lineSpaces[line]; space++) {
        buffer.writeCharCode(Chars.space);
      }
      buffer
        ..write(
          _text.substring(
            blocks.lineContentStart[line],
            blocks.lineContentEnd[line],
          ),
        )
        ..writeCharCode(Chars.lineFeed);
    }
    final node = _html.addText(start, lastEnd - start);
    arena.textOverrides[node] = buffer.toString().replaceAll(
      '\u0000',
      '\uFFFD',
    );
  }

  void _codeSpan(int start, int end) {
    if (end <= start) return;
    _span(start, end);
  }

  void _writeHtmlBlock(int block) {
    final first = blocks.firstLine[block];
    final count = blocks.lineCount[block];
    if (count == 0) return;
    final subject = _subject..readLines(_text, blocks, first, count);
    final end = blocks.lineContentEnd[first + count - 1];
    _html.breakBeforeBlock();
    if (subject.isSource) {
      // The block's text ends with its line ending, as cmark-gfm writes it.
      final endsWithLineFeed =
          end < _text.length && _text.codeUnitAt(end) == Chars.lineFeed;
      _html.parseMarkup(
        blocks.lineContentStart[first],
        switch (endsWithLineFeed) {
          true => end + 1,
          false => end,
        },
      );
      if (!endsWithLineFeed) _parseConstantNewline();
      return;
    }
    final joined = StringBuffer();
    for (var line = first; line < first + count; line++) {
      for (var space = 0; space < blocks.lineSpaces[line]; space++) {
        joined.writeCharCode(Chars.space);
      }
      joined.write(
        _text.substring(
          blocks.lineContentStart[line],
          blocks.lineContentEnd[line],
        ),
      );
      joined.writeCharCode(Chars.lineFeed);
    }
    _parseCopy(joined.toString());
  }

  void _parseConstantNewline() {
    _html.parseMarkup(
      MarkdownConstants.newline,
      MarkdownConstants.newline + 1,
      source: const StringSourceText(MarkdownConstants.text),
      buffer: _constants,
    );
  }

  void _parseCopy(String markup) {
    final source = StringSourceText(markup);
    final buffer = arena.registerSource(source);
    _html.parseMarkup(0, markup.length, source: source, buffer: buffer);
  }

  void _writeTable(int block) {
    final first = blocks.firstLine[block];
    final count = blocks.lineCount[block];
    final columns = blocks.data0[block];
    final alignments = <int>[];
    BlockScanners.tableRow(
      _text,
      blocks.lineContentStart[first + 1],
      blocks.lineContentEnd[first + 1],
      (start, end) {
        final left = end > start && _text.codeUnitAt(start) == Chars.colon;
        final right = end > start && _text.codeUnitAt(end - 1) == Chars.colon;
        alignments.add(switch ((left, right)) {
          (true, true) => 0x63,
          (true, false) => 0x6C,
          (false, true) => 0x72,
          _ => 0,
        });
      },
    );
    _open(Atoms.table, block);
    final headStart = blocks.lineContentStart[first];
    _html.openElement(Atoms.thead, start: headStart, end: headStart);
    _writeRow(first, Atoms.th, columns, alignments);
    _html.closeElement(Atoms.thead, end: blocks.lineContentEnd[first]);
    if (count > 2) {
      final bodyStart = blocks.lineContentStart[first + 2];
      _html.openElement(Atoms.tbody, start: bodyStart, end: bodyStart);
      for (var line = first + 2; line < first + count; line++) {
        _writeRow(line, Atoms.td, columns, alignments);
      }
      _html.closeElement(
        Atoms.tbody,
        end: blocks.lineContentEnd[first + count - 1],
      );
    }
    _close(Atoms.table, block);
  }

  void _writeRow(int line, int cellTag, int columns, List<int> alignments) {
    final start = blocks.lineContentStart[line];
    final end = blocks.lineContentEnd[line];
    _html.openElement(Atoms.tr, start: start, end: start);
    var written = 0;
    BlockScanners.tableRow(_text, start, end, (cellStart, cellEnd) {
      if (written >= columns) return;
      _writeCell(cellTag, cellStart, cellEnd, alignments, written);
      written++;
    });
    while (written < columns) {
      _writeCell(cellTag, end, end, alignments, written);
      written++;
    }
    _html.closeElement(Atoms.tr, end: end);
  }

  void _writeCell(
    int tag,
    int start,
    int end,
    List<int> alignments,
    int column,
  ) {
    final cell = _html.openElement(tag, start: start, end: start);
    final alignment = switch (column < alignments.length) {
      true => alignments[column],
      false => 0,
    };
    if (alignment != 0) {
      final (at, length) = MarkdownConstants.alignment(alignment);
      _constantAttribute(cell, atoms.align, at, length);
    }
    if (end > start) {
      _subject.readRange(_text, start, end);
      _inlines.inTableCell = true;
      final root = _inlines.parse(_subject);
      _inlines.inTableCell = false;
      _writeInlines(root, insideLink: false);
    }
    _html.closeElement(tag, end: end);
  }

  /// Where the line after a paragraph's last ends, when the paragraph is
  /// built for editing and ends with a line break written before it, which
  /// shows that line; -1 otherwise. The elements around the
  /// paragraph end there.
  var _pendingBreakLine = -1;

  /// Parses and writes the inlines of a leaf block's lines; a [paragraph]
  /// built for editing ends with its pending line break, if any.
  void _writeLines(
    int block, {
    bool paragraph = false,
    int skippedLines = 0,
  }) {
    final count = blocks.lineCount[block] - skippedLines;
    if (count <= 0) return;
    _subject.readLines(
      _text,
      blocks,
      blocks.firstLine[block] + skippedLines,
      count,
    );
    if (_subject.end <= _subject.start) return;
    final pending = switch (forEditing && paragraph) {
      true => _pendingBreak(block),
      false => null,
    };
    if (pending != null) _subject.end--;
    if (_subject.end > _subject.start) {
      final root = _inlines.parse(_subject);
      _writeInlines(root, insideLink: false);
    }
    if (pending case (final backslash, final line)) {
      _html.openElement(Atoms.br, start: backslash, end: line);
      _html.addText(MarkdownConstants.zeroWidthSpace, 1, buffer: _constants);
      _pendingBreakLine = line;
    }
  }

  /// The backslash a paragraph's text ends with and the end of the blank
  /// or last line after it, when the backslash is not escaped: a line break
  /// typed at the end of the paragraph, before what follows it is. Inside
  /// quotes, the line is blank past their markers, as the line a new one in
  /// them starts with. Markdown shows the backslash; a document built for
  /// editing shows the break, and text typed on its line goes after the
  /// markers.
  (int, int)? _pendingBreak(int block) {
    final subject = _subject;
    final last = subject.end - 1;
    var slashes = 0;
    while (last - slashes >= subject.start &&
        subject.text.codeUnitAt(last - slashes) == Chars.backslash) {
      slashes++;
    }
    if (slashes.isEven) return null;
    final backslash = subject.toSource(last);
    final lineEnd = backslash + 1;
    if (lineEnd >= _text.length) return null;
    if (!Chars.isLineEnd(_text.codeUnitAt(lineEnd))) return null;
    final line = _lineAfter(lineEnd);
    var quotes = _quotesAround(block);
    var cursor = line;
    while (cursor < _text.length) {
      final unit = _text.codeUnitAt(cursor);
      if (Chars.isLineEnd(unit)) break;
      final quoteMarker = unit == Chars.greaterThan && quotes > 0;
      if (!Chars.isSpaceOrTab(unit) && !quoteMarker) return null;
      if (quoteMarker) quotes--;
      cursor++;
    }
    return (backslash, cursor);
  }

  int _quotesAround(int block) {
    var quotes = 0;
    for (
      var cursor = blocks.parent[block];
      cursor != BlockTable.none;
      cursor = blocks.parent[cursor]
    ) {
      if (blocks.kind[cursor] == BlockKind.blockQuote) quotes++;
    }
    return quotes;
  }

  // The text run being gathered: pieces of the source read as written,
  // references the arena decodes as Markdown does, or text of its own.
  final List<int> _runStarts = [];
  final List<int> _runEnds = [];
  final List<int> _runKinds = [];
  final List<String?> _runLiterals = [];

  static const int _verbatim = 0;
  static const int _reference = 1;
  static const int _literal = 2;

  void _addPiece(int start, int end, int kind, String? literal) {
    _runStarts.add(start);
    _runEnds.add(end);
    _runKinds.add(kind);
    _runLiterals.add(literal);
  }

  void _writeInlines(int parent, {required bool insideLink}) {
    var node = _tree.firstChild[parent];
    while (node != InlineTree.none) {
      _writeInline(node, insideLink: insideLink);
      node = _tree.next[node];
    }
    _flushRun(insideLink: insideLink);
  }

  void _writeInline(int node, {required bool insideLink}) {
    final kind = _tree.kind[node];
    final start = _tree.start[node];
    final end = _tree.end[node];
    switch (kind) {
      case InlineKind.text:
        final literal = _tree.literalOf(node);
        if (literal != null) {
          _addLiteral(literal, start, end);
          return;
        }
        _addRaw(start, end);
        return;
      case InlineKind.softBreak:
        final lineEnd = switch (_subject.text.codeUnitAt(start) ==
                Chars.carriageReturn &&
            start + 1 < _subject.end &&
            _subject.text.codeUnitAt(start + 1) == Chars.lineFeed) {
          true => start + 2,
          false => start + 1,
        };
        _addRaw(start, lineEnd);
        return;
      case InlineKind.footnoteReference:
        final label = LinkSyntax.normalizeLabel(_subject.text, start, end);
        if (footnotes.definition(label) == null) {
          _addRawOrLiteral(start - 2, end + 1);
          return;
        }
    }
    _flushRun(insideLink: insideLink);
    final sourceStart = _subject.toSource(start);
    final sourceEnd = _subject.toSource(end);
    switch (kind) {
      case InlineKind.hardBreak:
        _html.openElement(Atoms.br, start: sourceStart, end: sourceEnd);
      case InlineKind.code:
        final (spanStart, spanEnd) = _withBackticks(start, end);
        final elementStart = _subject.toSource(spanStart);
        _html.openElement(Atoms.code, start: elementStart, end: elementStart);
        _writeCodeSpanText(node, start, end);
        _html.closeElement(Atoms.code, end: _subject.toSource(spanEnd));
      case InlineKind.html:
        _writeInlineHtml(start, end);
      case InlineKind.emphasis || InlineKind.strong || InlineKind.strikethrough:
        final tag = switch (kind) {
          InlineKind.emphasis => Atoms.em,
          InlineKind.strong => Atoms.strong,
          _ => atoms.del,
        };
        _html.openElement(tag, start: sourceStart, end: sourceStart);
        _writeInlines(node, insideLink: insideLink);
        _html.closeElement(tag, end: sourceEnd);
      case InlineKind.link:
        final link = _html.openElement(
          Atoms.a,
          start: sourceStart,
          end: sourceStart,
        );
        final target = _tree.targets[_tree.extra[node]];
        _targetAttribute(
          link,
          Atoms.hrefAttr,
          target.url,
          target.urlStart,
          target.urlEnd,
        );
        final title = target.title;
        if (title != null) {
          _targetAttribute(
            link,
            atoms.title,
            title,
            target.titleStart,
            target.titleEnd,
          );
        }
        _writeInlines(node, insideLink: true);
        _html.closeElement(Atoms.a, end: sourceEnd);
      case InlineKind.image:
        _writeImage(node, sourceStart, sourceEnd);
      case InlineKind.footnoteReference:
        _writeFootnoteReference(start, end);
      case InlineKind.marker:
        _writeMarker(start, end, sourceStart, sourceEnd);
    }
  }

  /// A host's mark over `[start, end)` of the subject as its empty element,
  /// the value between the mark's characters as its attribute.
  void _writeMarker(int start, int end, int sourceStart, int sourceEnd) {
    final element = _html.openElement(
      _markerTag,
      start: sourceStart,
      end: sourceStart,
    );
    final (valueStart, valueEnd) = switch (_subject.isSource) {
      true => (start + 1, end - 1),
      false => (_subject.toSource(start + 1), _subject.toSource(end - 1)),
    };
    _targetAttribute(
      element,
      _markerAttribute,
      _subject.text.substring(start + 1, end - 1),
      valueStart,
      valueEnd,
    );
    _html.closeElement(_markerTag, end: sourceEnd);
  }

  void _addRaw(int start, int end) {
    if (end <= start) return;
    final subject = _subject;
    if (subject.isSource) {
      _addPiece(start, end, _verbatim, null);
      return;
    }
    subject.sourcePieces(start, end, (from, to) {
      _addPiece(from, to, _verbatim, null);
    });
  }

  void _addLiteral(String literal, int start, int end) {
    final sourceStart = _subject.toSource(start);
    final sourceEnd = _subject.toSource(end);
    // A reference the arena reads the same way stays a span of the source.
    final readsSame =
        sourceEnd > sourceStart &&
        decodeHtmlEntities(_text.substring(sourceStart, sourceEnd)) == literal;
    final kind = switch (readsSame && _subject.isSource) {
      true => _reference,
      false => _literal,
    };
    _addPiece(sourceStart, sourceEnd, kind, literal);
  }

  void _flushRun({required bool insideLink}) {
    final count = _runStarts.length;
    if (count == 0) return;
    final hasLiteral = _runKinds.contains(_literal);
    if (gfm && !insideLink && _mayHoldEmail()) {
      final written = _writeEmails(hasLiteral);
      if (written) {
        _clearRun();
        return;
      }
    }
    if (hasLiteral) {
      final start = _runStarts.first;
      final node = _html.addText(start, _maxEnd() - start);
      arena.textOverrides[node] = _runText();
      _clearRun();
      return;
    }
    var first = 0;
    for (var index = 1; index < count; index++) {
      if (_blankBetween(_runEnds[index - 1], _runStarts[index])) continue;
      _spanPieces(first, index);
      first = index;
    }
    _spanPieces(first, count);
    _clearRun();
  }

  /// One text node over the pieces `[first, end)` of the run and the
  /// blanks between them, given its own text when the arena would read the
  /// span otherwise.
  void _spanPieces(int first, int end) {
    final start = _runStarts[first];
    final stop = _runEnds[end - 1];
    final node = _html.addText(start, stop - start);
    if (!_needsCheck(start, stop)) return;
    final own = StringBuffer();
    for (var index = first; index < end; index++) {
      if (index > first) {
        own.write(_text.substring(_runEnds[index - 1], _runStarts[index]));
      }
      own.write(
        _runLiterals[index] ??
            _text.substring(_runStarts[index], _runEnds[index]),
      );
    }
    final ownText = own.toString().replaceAll('\u0000', '\uFFFD');
    final read = decodeHtmlEntities(_text.substring(start, stop));
    if (read != ownText) arena.textOverrides[node] = ownText;
  }

  bool _needsCheck(int start, int end) {
    for (var index = start; index < end; index++) {
      final unit = _text.codeUnitAt(index);
      if (unit == Chars.ampersand || unit == 0) return true;
    }
    return false;
  }

  int _maxEnd() {
    var end = _runStarts.first;
    for (final pieceEnd in _runEnds) {
      if (pieceEnd > end) end = pieceEnd;
    }
    return end;
  }

  String _runText() {
    final buffer = StringBuffer();
    for (var index = 0; index < _runStarts.length; index++) {
      final literal = _runLiterals[index];
      if (literal != null) {
        buffer.write(literal);
        continue;
      }
      buffer.write(_text.substring(_runStarts[index], _runEnds[index]));
    }
    return buffer.toString().replaceAll('\u0000', '�');
  }

  void _clearRun() {
    _runStarts.clear();
    _runEnds.clear();
    _runKinds.clear();
    _runLiterals.clear();
  }

  bool _blankBetween(int from, int to) {
    if (to < from) return false;
    for (var index = from; index < to; index++) {
      if (!Chars.isAsciiSpace(_text.codeUnitAt(index))) return false;
    }
    return true;
  }

  /// A text node over `[start, end)` of the source, read as written, given
  /// its own text when the arena would read the span otherwise.
  void _span(int start, int end) {
    final node = _html.addText(start, end - start);
    if (!_needsCheck(start, end)) return;
    final raw = _text.substring(start, end);
    final own = raw.replaceAll('\u0000', '\uFFFD');
    if (decodeHtmlEntities(raw) != own) arena.textOverrides[node] = own;
  }

  /// Whether the source reads [value] in `[start, end)`, as an attribute.
  bool _sourceReads(int start, int end, String value) {
    if (start < 0 || end > _text.length || end < start) return false;
    var hasAmpersand = false;
    if (end - start == value.length) {
      var same = true;
      for (var index = 0; index < value.length; index++) {
        final unit = _text.codeUnitAt(start + index);
        if (unit == Chars.ampersand) hasAmpersand = true;
        if (unit != value.codeUnitAt(index)) {
          same = false;
          break;
        }
      }
      if (same && !hasAmpersand) return true;
    }
    for (var index = start; index < end; index++) {
      if (_text.codeUnitAt(index) == Chars.ampersand) {
        return decodeHtmlEntities(_text.substring(start, end)) == value;
      }
    }
    return false;
  }

  void _targetAttribute(int node, int name, String value, int start, int end) {
    if (start >= 0 && _sourceReads(start, end, value)) {
      arena.addAttribute(
        node,
        name: name,
        buffer: _buffer,
        start: start,
        length: end - start,
      );
      return;
    }
    arena.addAttributeValue(node, name: name, value: value);
  }

  /// The range of a code span in the subject with its backticks, around
  /// its content `[start, end)`, which leaves out a space stripped at each
  /// end.
  (int, int) _withBackticks(int start, int end) {
    final text = _subject.text;
    final first = _subject.start;
    final last = _subject.end;
    var from = start;
    if (from > first && text.codeUnitAt(from - 1) != Chars.backtick) from--;
    while (from > first && text.codeUnitAt(from - 1) == Chars.backtick) {
      from--;
    }
    var to = end;
    if (to < last && text.codeUnitAt(to) != Chars.backtick) to++;
    while (to < last && text.codeUnitAt(to) == Chars.backtick) {
      to++;
    }
    return (from, to);
  }

  void _writeCodeSpanText(int node, int start, int end) {
    if (end <= start) return;
    final literal = _tree.literalOf(node) ?? _codeLiteral(node);
    final sourceStart = _subject.toSource(start);
    final sourceEnd = _subject.toSource(end);
    if (literal == null && sourceEnd - sourceStart == end - start) {
      _span(sourceStart, sourceEnd);
      return;
    }
    final text = literal ?? _subject.text.substring(start, end);
    final textNode = _html.addText(sourceStart, sourceEnd - sourceStart);
    arena.textOverrides[textNode] = text.replaceAll('\u0000', '�');
  }

  String? _codeLiteral(int node) {
    final index = _tree.extra[node];
    if (index < 0) return null;
    return _tree.literals[index];
  }

  void _writeInlineHtml(int start, int end) {
    if (_subject.isSource) {
      _html.parseMarkup(start, end);
      return;
    }
    final sourceStart = _subject.toSource(start);
    final sourceEnd = _subject.toSource(end);
    final markup = _subject.text.substring(start, end);
    final same =
        sourceEnd - sourceStart == end - start &&
        _text.substring(sourceStart, sourceEnd) == markup;
    if (same) {
      _html.parseMarkup(sourceStart, sourceEnd);
      return;
    }
    _parseCopy(markup);
  }

  void _writeImage(int node, int sourceStart, int sourceEnd) {
    final image = _html.openElement(
      Atoms.img,
      start: sourceStart,
      end: sourceEnd,
    );
    final target = _tree.targets[_tree.extra[node]];
    _targetAttribute(
      image,
      Atoms.srcAttr,
      target.url,
      target.urlStart,
      target.urlEnd,
    );
    final alt = StringBuffer();
    _plainText(node, alt);
    final altText = alt.toString();
    final only = _tree.firstChild[node];
    final single =
        only != InlineTree.none &&
        _tree.next[only] == InlineTree.none &&
        _tree.kind[only] == InlineKind.text &&
        _tree.literalOf(only) == null;
    var written = false;
    if (single) {
      final from = _subject.toSource(_tree.start[only]);
      final to = _subject.toSource(_tree.end[only]);
      if (_sourceReads(from, to, altText)) {
        arena.addAttribute(
          image,
          name: atoms.alt,
          buffer: _buffer,
          start: from,
          length: to - from,
        );
        written = true;
      }
    }
    if (!written) {
      final emptyAlt = altText.isEmpty;
      switch (emptyAlt) {
        case true:
          _constantAttribute(image, atoms.alt, MarkdownConstants.empty, 0);
        case false:
          arena.addAttributeValue(image, name: atoms.alt, value: altText);
      }
    }
    final title = target.title;
    if (title != null) {
      _targetAttribute(
        image,
        atoms.title,
        title,
        target.titleStart,
        target.titleEnd,
      );
    }
  }

  /// The text of [node]'s inlines as an image's `alt` reads it.
  void _plainText(int node, StringBuffer out) {
    var child = _tree.firstChild[node];
    while (child != InlineTree.none) {
      final start = _tree.start[child];
      final end = _tree.end[child];
      switch (_tree.kind[child]) {
        case InlineKind.text || InlineKind.html:
          out.write(
            _tree.literalOf(child) ?? _subject.text.substring(start, end),
          );
        case InlineKind.code:
          out.write(_codeLiteral(child) ?? _subject.text.substring(start, end));
        case InlineKind.softBreak || InlineKind.hardBreak:
          out.writeCharCode(Chars.space);
        case InlineKind.footnoteReference:
          break;
        default:
          _plainText(child, out);
      }
      child = _tree.next[child];
    }
  }

  bool _mayHoldEmail() {
    for (var index = 0; index < _runStarts.length; index++) {
      final literal = _runLiterals[index];
      if (literal != null) {
        if (literal.contains('@')) return true;
        continue;
      }
      for (var at = _runStarts[index]; at < _runEnds[index]; at++) {
        if (_text.codeUnitAt(at) == Chars.at) return true;
      }
    }
    return false;
  }

  /// Writes the run with the e-mail addresses in it linked, as cmark-gfm's
  /// autolinker does; returns false when it holds none.
  bool _writeEmails(bool hasLiteral) {
    final text = _runText();
    final emails = Autolinks.findEmails(text);
    if (emails.isEmpty) return false;
    final start = _runStarts.first;
    final end = _maxEnd();
    final singleSpan =
        !hasLiteral &&
        _runStarts.length == 1 &&
        _runKinds.first == _verbatim &&
        end - start == text.length;
    var cursor = 0;
    void plain(int from, int to) {
      if (to <= from) return;
      switch (singleSpan) {
        case true:
          _span(start + from, start + to);
        case false:
          final node = _html.addText(start, end - start);
          arena.textOverrides[node] = text.substring(from, to);
      }
    }

    for (final (from, to, url) in emails) {
      plain(cursor, from);
      final link = _html.openElement(
        Atoms.a,
        start: start + from,
        end: start + from,
      );
      arena.addAttributeValue(
        link,
        name: Atoms.hrefAttr,
        value: LinkSyntax.normalizeUrl(url),
      );
      plain(from, to);
      _html.closeElement(Atoms.a, end: start + to);
      cursor = to;
    }
    plain(cursor, text.length);
    return true;
  }

  void _writeFootnoteReference(int start, int end) {
    final label = LinkSyntax.normalizeLabel(_subject.text, start, end);
    final definition = footnotes.definition(label);
    if (definition == null) return;
    final sourceStart = _subject.toSource(start - 2);
    final sourceEnd = _subject.toSource(end + 1);
    final (index, refIndex) = footnotes.reference(label);
    final labelText = footnotes.labelOf(_text, blocks, definition);
    final sup = _html.openElement(
      Atoms.sup,
      start: sourceStart,
      end: sourceStart,
    );
    arena.addAttributeValue(sup, name: Atoms.classAttr, value: 'footnote-ref');
    final link = _html.openElement(
      Atoms.a,
      start: sourceStart,
      end: sourceStart,
    );
    final escaped = LinkSyntax.normalizeUrl(labelText);
    arena
      ..addAttributeValue(link, name: Atoms.hrefAttr, value: '#fn-$escaped')
      ..addAttributeValue(
        link,
        name: Atoms.idAttr,
        value: switch (refIndex > 1) {
          true => 'fnref-$escaped-$refIndex',
          false => 'fnref-$escaped',
        },
      );
    _constantAttribute(link, atoms.dataFootnoteRef, MarkdownConstants.empty, 0);
    final number = _html.addText(sourceStart, sourceEnd - sourceStart);
    arena.textOverrides[number] = '$index';
    _html
      ..closeElement(Atoms.a, end: sourceEnd)
      ..closeElement(Atoms.sup, end: sourceEnd);
  }

  void _addRawOrLiteral(int start, int end) {
    final sourceStart = _subject.toSource(start);
    final sourceEnd = _subject.toSource(end);
    if (sourceEnd - sourceStart == end - start) {
      _addPiece(sourceStart, sourceEnd, _verbatim, null);
      return;
    }
    _addPiece(
      sourceStart,
      sourceEnd,
      _literal,
      _subject.text.substring(start, end),
    );
  }

  void _writeFootnotes() {
    final order = footnotes.ordered;
    if (order.isEmpty) return;
    final at = _text.length;
    final section = _html.openElement(Atoms.section, start: at, end: at);
    arena.addAttributeValue(section, name: Atoms.classAttr, value: 'footnotes');
    _constantAttribute(
      section,
      atoms.dataFootnotes,
      MarkdownConstants.empty,
      0,
    );
    _html.openElement(Atoms.ol, start: at, end: at);
    // Writing a definition may reference footnotes not numbered yet, which
    // join the end of the list.
    for (var ordinal = 0; ordinal < order.length; ordinal++) {
      final definition = footnotes.definition(order[ordinal]);
      if (definition == null) continue;
      final label = LinkSyntax.normalizeUrl(
        footnotes.labelOf(_text, blocks, definition),
      );
      final item = _open(Atoms.li, definition);
      arena.addAttributeValue(item, name: Atoms.idAttr, value: 'fn-$label');
      footnotes.startWriting(ordinal + 1);
      _writeChildren(definition);
      if (!footnotes.backrefsWritten) _writeBackrefs(definition);
      _close(Atoms.li, definition);
    }
    footnotes.writing = 0;
    _html
      ..closeElement(Atoms.ol, end: at)
      ..closeElement(Atoms.section, end: at);
  }

  /// The links back to the references of the footnote [definition].
  void _writeBackrefs(int definition) {
    footnotes.backrefsWritten = true;
    final ordinal = footnotes.writing;
    final label = LinkSyntax.normalizeUrl(
      footnotes.labelOf(_text, blocks, definition),
    );
    final count = footnotes.referenceCount(
      LinkSyntax.normalizeLabel(
        _text,
        blocks.data0[definition],
        blocks.data1[definition],
      ),
    );
    final at = blocks.end[definition];
    for (var reference = 1; reference <= count; reference++) {
      final suffix = switch (reference > 1) {
        true => '-$reference',
        false => '',
      };
      _html.addText(MarkdownConstants.spaces, 1, buffer: _constants);
      final link = _html.openElement(Atoms.a, start: at, end: at);
      arena
        ..addAttributeValue(
          link,
          name: Atoms.hrefAttr,
          value: '#fnref-$label$suffix',
        )
        ..addAttributeValue(
          link,
          name: Atoms.classAttr,
          value: 'footnote-backref',
        );
      _constantAttribute(
        link,
        atoms.dataFootnoteBackref,
        MarkdownConstants.empty,
        0,
      );
      arena
        ..addAttributeValue(
          link,
          name: atoms.dataFootnoteBackrefIdx,
          value: '$ordinal$suffix',
        )
        ..addAttributeValue(
          link,
          name: atoms.ariaLabel,
          value: 'Back to reference $ordinal$suffix',
        );
      _html.addText(MarkdownConstants.backref, 1, buffer: _constants);
      if (reference > 1) {
        final sup = _html.openElement(Atoms.sup, start: at, end: at);
        arena.addAttributeValue(
          sup,
          name: Atoms.classAttr,
          value: 'footnote-ref',
        );
        final number = _html.addText(at, 0);
        arena.textOverrides[number] = '$reference';
        _html.closeElement(Atoms.sup, end: at);
      }
      _html.closeElement(Atoms.a, end: at);
    }
  }
}
