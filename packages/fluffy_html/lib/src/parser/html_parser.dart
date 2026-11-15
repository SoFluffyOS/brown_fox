import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/formatting_list.dart';
import 'package:fluffy_html/src/parser/formatting_tags.dart';
import 'package:fluffy_html/src/parser/parse_result.dart';
import 'package:fluffy_html/src/parser/tag_rules.dart';

enum _Mode { initial, beforeHead, inHead, afterHead, inBody }

/// A single-pass HTML tokenizer and tree builder. It reads UTF-16 code units
/// from a [SourceText] and writes nodes straight into a [DocumentArena] as
/// `(sourceStart, sourceLength)` spans, copying no text. Entities decode
/// lazily when a node's text is read.
final class HtmlParser {
  HtmlParser(this.arena)
    : _kinds = _sharedKinds[arena.atoms] ??= FormattingTags(arena.atoms),
      _formats = FormattingList(arena);

  /// The tag kinds of each atom table, made once for the parsers of the
  /// documents that share it.
  static final Expando<FormattingTags> _sharedKinds = Expando();

  final DocumentArena arena;

  late SourceText _source;
  late int _buffer;
  late int _length;
  // Grown as a page nests deeper; small, since a Markdown document keeps
  // its parser for its updates.
  var _stack = Int32List(16);
  var _tags = Int32List(16);
  var _depth = 0;
  var _mode = _Mode.initial;
  var _root = DocumentArena.noNode;
  var _html = DocumentArena.noNode;
  var _head = DocumentArena.noNode;
  var _body = DocumentArena.noNode;
  var _styleNodes = <int>[];
  var _scriptNodes = <int>[];
  var _linkNodes = <int>[];
  final FormattingTags _kinds;
  final FormattingList _formats;

  /// Parses [source] into the arena, which should be empty or [DocumentArena.reset].
  HtmlParseResult parse(SourceText source) {
    begin(source);
    return finish();
  }

  /// Starts a parse of [source], a text that grows as the page downloads:
  /// [feed] parses what has arrived, [finish] the rest once all of it is
  /// in. The arena should be empty or [DocumentArena.reset].
  void begin(SourceText source) {
    _source = source;
    _buffer = arena.registerSource(source);
    _length = source.length;
    _final = false;
    _depth = 0;
    _mode = _Mode.initial;
    _html = _head = _body = DocumentArena.noNode;
    _styleNodes = [];
    _scriptNodes = [];
    _linkNodes = [];
    _scanStart = 0;
    _cursor = 0;
    _formats.clear();

    _root = arena.openNode(tag: Atoms.document, buffer: _buffer);
    _push(_root, Atoms.document);
  }

  /// Goes on with a parse of [source], held in the arena's buffer [buffer],
  /// from [offset], after the nodes made from the text past it were dropped
  /// ([DocumentArena.truncate]): the markup grew or changed from there on.
  /// [open] are the elements open at [offset], outermost first, the
  /// document, `<html>` and `<body>`, and the text before [offset] must be
  /// what the arena's nodes were parsed from. [finish] parses the rest;
  /// the nodes it adds follow the arena's in pre-order.
  void resume(
    SourceText source, {
    required int buffer,
    required int offset,
    required List<int> open,
  }) {
    _source = source;
    _buffer = buffer;
    _length = source.length;
    _final = false;
    _depth = 0;
    _html = _head = _body = DocumentArena.noNode;
    _styleNodes = [];
    _scriptNodes = [];
    _linkNodes = [];
    _fosterTable = DocumentArena.noNode;
    _scanStart = offset;
    _cursor = offset;
    _formats.clear();
    for (final node in open) {
      final tag = arena.tagAtom[node];
      _push(node, tag);
      switch (tag) {
        case Atoms.html:
          _html = node;
        case Atoms.body:
          _body = node;
      }
    }
    _root = open.first;
    if (_html != DocumentArena.noNode) {
      var child = arena.firstChildIdx[_html];
      while (child != DocumentArena.noNode && _head == DocumentArena.noNode) {
        if (arena.tagAtom[child] == Atoms.head) _head = child;
        child = arena.nextSiblingIdx[child];
      }
    }
    _mode = switch (_body == DocumentArena.noNode) {
      true => _Mode.afterHead,
      false => _Mode.inBody,
    };
  }

  /// Parses the text that arrived since [begin] or the last call, up to the
  /// last tag, comment or element text that is complete; the rest waits for
  /// more text or [finish].
  void feed() {
    _length = _source.length;
    _scan();
  }

  /// Parses on as [feed] does, the text before [end] only, and stops right
  /// after the first script element the parser waits for: a classic script
  /// without a `src`, or with one and neither `async` nor `defer`. Returns
  /// that script, or [DocumentArena.noNode] when the scan reached [end] or
  /// the end of the text so far without one; [finish] parses what is left
  /// once the whole text was fed.
  int feedTo(int end) {
    _length = switch (end < _source.length) {
      true => end,
      false => _source.length,
    };
    _stopsAtScripts = true;
    _scan();
    _stopsAtScripts = false;
    final script = _blockingScript;
    _blockingScript = DocumentArena.noNode;
    return script;
  }

  /// Set while [feedTo] scans: a script the parser waits for ends the scan,
  /// and is kept in [_blockingScript].
  var _stopsAtScripts = false;
  var _blockingScript = DocumentArena.noNode;
  late final int _asyncAtom = arena.atoms.intern('async');
  late final int _deferAtom = arena.atoms.intern('defer');

  /// Whether the parser waits for [script] to run before it goes on.
  bool _blocksParser(int script) {
    final type = arena.attribute(script, Atoms.typeAttr)?.trim().toLowerCase();
    final isClassic =
        type == null || type.isEmpty || type.contains('javascript');
    if (!isClassic) return false;
    if (!arena.hasAttribute(script, Atoms.srcAttr)) return true;
    return !arena.hasAttribute(script, _asyncAtom) &&
        !arena.hasAttribute(script, _deferAtom);
  }

  /// Parses whatever is left once the whole text is in and closes every
  /// open element.
  HtmlParseResult finish() {
    _length = _source.length;
    _final = true;
    _scan();
    _flushText(_scanStart, _length);
    _closeAll();
    return result;
  }

  /// What the parse found so far.
  HtmlParseResult get result => HtmlParseResult(
    root: _root,
    bufferId: _buffer,
    styleNodes: _styleNodes,
    scriptNodes: _scriptNodes,
    linkNodes: _linkNodes,
    quirksMode: _isQuirks(),
  );

  /// The open elements, outermost first.
  Int32List get openElements => Int32List.sublistView(_stack, 0, _depth);

  /// Whether the parse reached the body, so the head is complete.
  bool get inBody => _mode == _Mode.inBody;

  /// Whether quirks mode is settled: anything after the doctype was seen.
  bool get quirksKnown =>
      _final || _firstPastComments() != DocumentArena.noNode;

  /// The first child of the document that is not a comment, which comments
  /// before the doctype do not change.
  int _firstPastComments() {
    var child = arena.firstChildIdx[_root];
    while (child != DocumentArena.noNode &&
        arena.tagAtom[child] == Atoms.comment) {
      child = arena.nextSiblingIdx[child];
    }
    return child;
  }

  /// How far the text was parsed; what follows waits for more.
  int get parsedLength => _scanStart;

  /// Quirks mode: no doctype, or one of the legacy ones that browsers treat
  /// as no doctype (HTML 2.0, 3.2, 4.0, and 4.01 without a system id).
  bool _isQuirks() {
    final first = _firstPastComments();
    if (first == DocumentArena.noNode ||
        arena.tagAtom[first] != Atoms.doctype) {
      return true;
    }
    final start = arena.sourceStart[first];
    final text = _source
        .slice(start, start + arena.sourceLength[first])
        .toLowerCase();
    if (!text.contains('public')) return false;
    final legacy = RegExp(
      r'-//(w3c|ietf)//dtd html (2\.0|3\.2|4\.0)(?![0-9])|-//w3o//dtd w3 html',
    );
    if (legacy.hasMatch(text)) return true;
    final loose = RegExp(r'dtd html 4\.01 (transitional|frameset)');
    return loose.hasMatch(text) && !text.contains('http://');
  }

  /// Parses [source] as the children of [context], an existing element, the
  /// way `innerHTML` does: no `html`, `head` or `body` is made. Returns the
  /// new top-level nodes. The arena stops being linear.
  List<int> parseFragment(SourceText source, int context) {
    _source = source;
    _buffer = arena.registerSource(source);
    _length = source.length;
    _depth = 0;
    _mode = _Mode.inBody;
    _html = _head = DocumentArena.noNode;
    _body = context;
    _styleNodes = [];
    _scriptNodes = [];
    _linkNodes = [];
    _root = context;
    _final = true;
    _scanStart = 0;
    _cursor = 0;
    _formats.clear();
    final firstNew = arena.length;
    final before = _lastChild(context);
    _push(context, arena.tagAtom[context]);
    _scan();
    _flushText(_scanStart, _length);
    while (_depth > 1) {
      _closeTop();
    }
    _depth = 0;
    _formats.clear();
    arena.isLinear = false;
    arena.structureVersion++;
    final created = <int>[];
    var child = switch (before == DocumentArena.noNode) {
      true => arena.firstChildIdx[context],
      false => arena.nextSiblingIdx[before],
    };
    while (child != DocumentArena.noNode) {
      created.add(child);
      child = arena.nextSiblingIdx[child];
    }
    if (firstNew > arena.length) return const [];
    return created;
  }

  /// Starts a document a host builds element by element, such as a
  /// Markdown parser over [source]: [openElement], [addText] and
  /// [closeElement] add the host's nodes and [parseMarkup] parses markup
  /// written between them in place. They share one stack of open elements,
  /// so the tree is the one the markup the host stands for would parse to:
  /// an element the host opens inside a `<div>` its markup left open goes
  /// in that div, and closing a host element closes what its markup left
  /// open inside it. [finishHosted] closes the rest.
  void beginHosted(SourceText source) {
    begin(source);
    _length = source.length;
  }

  /// Starts building into an arena that holds the nodes made from [source]
  /// before [offset], where [open] are the elements open there, outermost
  /// first, as [resume] does for markup.
  void resumeHosted(
    SourceText source, {
    required int buffer,
    required int offset,
    required List<int> open,
  }) {
    resume(source, buffer: buffer, offset: offset, open: open);
  }

  /// Start and end tags that [parseMarkup] reads as text, as GitHub's tag
  /// filter keeps a `<script>` or `<iframe>` written in Markdown from
  /// working: a tag named here followed by a space, `>` or `/>`.
  Set<int>? refusedTags;

  /// The element what is added next goes in.
  int get insertionParent => _stack[_depth - 1];

  /// Opens a [tag] element of the host's, whose source runs from [start]
  /// to [end] up to its content, where the markup's rules put it: it
  /// closes an open paragraph when a start tag of its kind would, and a
  /// block goes in the formatting that raw HTML left open, as it would
  /// after the line break markup writes between blocks. A void element is
  /// closed at once. Returns the node.
  int openElement(int tag, {required int start, required int end}) {
    _tagStart = start;
    if (!_kinds.reopensFormatting(tag)) breakBeforeBlock();
    final node = arena.openNode(
      tag: tag,
      parent: _placeForElement(tag),
      buffer: _buffer,
      start: start,
      length: end - start,
    );
    _foster(node);
    _enter(node, tag, selfClosing: false);
    return node;
  }

  /// Stands for the line break markup writes before a block: as white
  /// space does, it opens again the formatting raw HTML left open, which
  /// the block then goes in.
  void breakBeforeBlock() {
    final reopens =
        _mode == _Mode.inBody && !TagRules.fostersContent(_tags[_depth - 1]);
    if (reopens) _reopenFormatting();
  }

  /// Closes the nearest open [tag] element and what is open inside it, as
  /// its end tag would; the element ends at [end]. A paragraph markup
  /// closed before its end leaves an empty one, as `</p>` does.
  void closeElement(int tag, {required int end}) {
    if (tag == Atoms.p && !_isOpen(Atoms.p)) {
      _emptyParagraph(end, end);
      return;
    }
    if (_kinds.isFormatting(tag) && _adopt(tag, after: end, before: end)) {
      return;
    }
    _popTo(tag, after: end, before: end);
  }

  /// The source buffer the parse reads, which text spans name.
  int get buffer => _buffer;

  /// Adds a text node over `[start, start + length)` of the source, or of
  /// the source [buffer], where text goes. Returns the node.
  int addText(int start, int length, {int? buffer}) {
    final leaf = arena.addLeaf(
      tag: Atoms.text,
      parent: _placeForText(),
      buffer: buffer ?? _buffer,
      start: start,
      length: length,
    );
    _foster(leaf);
    return leaf;
  }

  /// Parses `[start, end)` of the source as markup in place: its elements
  /// open and close on the stack the host's share. [source] and [buffer]
  /// name another text to read, such as markup the host had to put
  /// together from pieces.
  void parseMarkup(int start, int end, {SourceText? source, int? buffer}) {
    final ownSource = _source;
    final ownBuffer = _buffer;
    if (source != null && buffer != null) {
      _source = source;
      _buffer = buffer;
    }
    _final = true;
    _length = end;
    _scanStart = start;
    _cursor = start;
    _scan();
    _flushText(_scanStart, end);
    _source = ownSource;
    _buffer = ownBuffer;
    _length = ownSource.length;
  }

  /// Closes every open element, the last at [end] or the source's end, and
  /// returns what was built. The document has a body, empty or not.
  HtmlParseResult finishHosted({int? end}) {
    _ensureBody();
    _length = end ?? _source.length;
    _closeAll();
    return HtmlParseResult(
      root: _root,
      bufferId: _buffer,
      styleNodes: _styleNodes,
      scriptNodes: _scriptNodes,
      linkNodes: _linkNodes,
    );
  }

  /// Whether the tag at [lessThan] is one of [refusedTags].
  bool _isRefused(int lessThan, {required bool isEnd}) {
    final refused = refusedTags;
    if (refused == null) return false;
    final nameStart = switch (isEnd) {
      true => lessThan + 2,
      false => lessThan + 1,
    };
    var cursor = nameStart;
    while (cursor < _length && !_isNameEnd(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor >= _length) return false;
    final unit = _source.codeUnitAt(cursor);
    final ends =
        unit != _slash ||
        (cursor + 1 < _length && _source.codeUnitAt(cursor + 1) == _gt);
    if (!ends) return false;
    final tag = arena.atoms.internSliceLower(_source, nameStart, cursor);
    return refused.contains(tag);
  }

  int _lastChild(int node) => arena.lastChildIdx[node];

  /// The scripts and styles found by the last fragment parse.
  HtmlParseResult get fragmentResult => HtmlParseResult(
    root: _root,
    bufferId: _buffer,
    styleNodes: _styleNodes,
    scriptNodes: _scriptNodes,
    linkNodes: _linkNodes,
  );

  static const int _byteOrderMark = 0xFEFF;

  var _scanStart = 0;

  /// Where [_scan] goes on from: the first code unit not looked at yet.
  var _cursor = 0;

  /// Whether the whole text is in. Until then a construct that runs past
  /// the text so far is left for the next [feed].
  var _final = true;

  /// Tokenizes the source, building nodes, and leaves the unflushed text
  /// start in [_scanStart].
  void _scan() {
    // A byte order mark that starts the page is no part of it.
    final startsWithMark =
        _mode == _Mode.initial &&
        _scanStart == 0 &&
        _cursor == 0 &&
        _length > 0 &&
        _source.codeUnitAt(0) == _byteOrderMark;
    if (startsWithMark) {
      _scanStart = 1;
      _cursor = 1;
    }
    var index = _cursor;
    while (index < _length) {
      if (_source.codeUnitAt(index) != _lt) {
        index++;
        continue;
      }
      final next = index + 1;
      // `<` or `</` at the end may start a tag once more text is in.
      final undecided =
          !_final &&
          (next >= _length ||
              (_source.codeUnitAt(next) == _slash && next + 1 >= _length));
      if (undecided) break;
      if (next >= _length) {
        index++;
        continue;
      }
      final unit = _source.codeUnitAt(next);
      final startsTag = _isAsciiLetter(unit);
      final startsEnd =
          unit == _slash &&
          next + 1 < _length &&
          _isAsciiLetter(_source.codeUnitAt(next + 1));
      final startsMarkup = unit == _bang || unit == _question;
      if (!startsTag && !startsEnd && !startsMarkup) {
        index++;
        continue;
      }
      final refused =
          (startsTag || startsEnd) && _isRefused(index, isEnd: startsEnd);
      if (refused) {
        index++;
        continue;
      }
      final waits = !_final && !_isComplete(index, startsTag, startsEnd);
      if (waits) break;
      _flushText(_scanStart, index);
      index = switch ((startsTag, startsEnd)) {
        (true, _) => _startTag(index),
        (_, true) => _endTag(index),
        _ => _markup(index),
      };
      _scanStart = index;
      if (_blockingScript != DocumentArena.noNode) break;
    }
    _cursor = index;
  }

  /// Whether the construct at [lessThan] ends within the text so far, so
  /// parsing it now gives what parsing the whole text would.
  bool _isComplete(int lessThan, bool startsTag, bool startsEnd) {
    if (startsTag) return _startTagComplete(lessThan);
    if (startsEnd) return _indexOf(_gt, lessThan) >= 0;
    final next = lessThan + 1;
    // `<!--` must be in to tell a comment from a bogus one, `<!doctype` to
    // tell a doctype.
    if (next + 8 >= _length) return false;
    final isComment =
        _source.codeUnitAt(next) == _bang &&
        _source.codeUnitAt(next + 1) == _dash &&
        _source.codeUnitAt(next + 2) == _dash;
    if (!isComment) return _indexOf(_gt, lessThan) >= 0;
    final contentStart = lessThan + 4;
    if (_source.codeUnitAt(contentStart) == _gt) return true;
    if (_matchesAt(contentStart, '->')) return true;
    var cursor = contentStart;
    while (cursor < _length) {
      final dashes = _indexOfSequence('--', cursor);
      if (dashes < 0 || dashes + 2 >= _length) return false;
      if (_source.codeUnitAt(dashes + 2) == _gt) return true;
      if (dashes + 3 >= _length) return false;
      if (_matchesAt(dashes + 2, '!>')) return true;
      cursor = dashes + 1;
    }
    return false;
  }

  /// Whether the start tag at [lessThan] ends within the text so far, the
  /// way [_startTag] and [_attribute] read it, and for an element whose
  /// content is raw text, whether its end tag is in too.
  bool _startTagComplete(int lessThan) {
    var cursor = lessThan + 1;
    final nameStart = cursor;
    while (cursor < _length && !_isNameEnd(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    final nameEnd = cursor;
    var selfClosing = false;
    while (true) {
      cursor = _skipSpace(cursor);
      if (cursor >= _length) return false;
      final unit = _source.codeUnitAt(cursor);
      if (unit == _gt) {
        cursor++;
        break;
      }
      if (unit == _slash) {
        if (cursor + 1 >= _length) return false;
        selfClosing = _source.codeUnitAt(cursor + 1) == _gt;
        cursor++;
        continue;
      }
      cursor = _attributeEnd(cursor);
      if (cursor < 0) return false;
    }
    final tag = arena.atoms.internSliceLower(_source, nameStart, nameEnd);
    if (!_isContentOpaque(tag, selfClosing)) return true;
    final close = arena.atoms.resolve(tag);
    while (cursor < _length) {
      final found = _indexOf(_lt, cursor);
      if (found < 0 || found + 2 + close.length >= _length) return false;
      if (_source.codeUnitAt(found + 1) == _slash &&
          _matchesIgnoreCase(found + 2, close)) {
        return _indexOf(_gt, found + 2 + close.length) >= 0;
      }
      cursor = found + 1;
    }
    return false;
  }

  /// Where the attribute at [from] ends, as [_attribute] reads it, or `-1`
  /// when the text so far does not tell.
  int _attributeEnd(int from) {
    var cursor = from;
    final nameStart = cursor;
    while (cursor < _length) {
      final unit = _source.codeUnitAt(cursor);
      if (_isSpace(unit) || unit == _equals || unit == _gt || unit == _slash) {
        break;
      }
      cursor++;
    }
    if (cursor == nameStart) return cursor + 1;
    cursor = _skipSpace(cursor);
    if (cursor >= _length) return -1;
    if (_source.codeUnitAt(cursor) != _equals) return cursor;
    cursor = _skipSpace(cursor + 1);
    if (cursor >= _length) return -1;
    final quote = _source.codeUnitAt(cursor);
    if (quote == _doubleQuote || quote == _singleQuote) {
      final close = _indexOf(quote, cursor + 1);
      return switch (close < 0) {
        true => -1,
        false => close + 1,
      };
    }
    while (cursor < _length) {
      final unit = _source.codeUnitAt(cursor);
      if (_isSpace(unit) || unit == _gt) return cursor;
      cursor++;
    }
    return -1;
  }

  int _startTag(int lessThan) {
    final nameStart = lessThan + 1;
    var cursor = nameStart;
    while (cursor < _length && !_isNameEnd(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    final tag = arena.atoms.internSliceLower(_source, nameStart, cursor);

    _tagStart = lessThan;
    final existing = switch (tag) {
      Atoms.html => _html,
      Atoms.head => _head,
      Atoms.body => _body,
      _ => DocumentArena.noNode,
    };
    final isDuplicate = existing != DocumentArena.noNode;
    if (tag == Atoms.a) _closeOpenLink();
    if (tag == _kinds.nobr && _isOpen(tag)) _adoptAt(tag, lessThan);
    final node = switch (isDuplicate) {
      true => existing,
      false => arena.openNode(
        tag: tag,
        parent: _placeForElement(tag),
        buffer: _buffer,
        start: lessThan,
      ),
    };
    if (!isDuplicate) _foster(node);
    var selfClosing = false;
    while (cursor < _length) {
      cursor = _skipSpace(cursor);
      if (cursor >= _length) break;
      final unit = _source.codeUnitAt(cursor);
      if (unit == _gt) {
        cursor++;
        break;
      }
      if (unit == _slash) {
        selfClosing =
            cursor + 1 < _length && _source.codeUnitAt(cursor + 1) == _gt;
        cursor++;
        continue;
      }
      cursor = _attribute(node, cursor);
    }
    if (isDuplicate) return cursor;
    arena.sourceLength[node] = cursor - lessThan;
    arena.sourceEnd[node] = cursor;
    _enter(node, tag, selfClosing: selfClosing);
    final after = switch (_isContentOpaque(tag, selfClosing)) {
      true => _opaqueContent(node, tag, cursor),
      false => cursor,
    };
    if (_stopsAtScripts && tag == Atoms.script && _blocksParser(node)) {
      _blockingScript = node;
    }
    return after;
  }

  bool _isContentOpaque(int tag, bool selfClosing) =>
      !selfClosing &&
      (TagRules.isRawText(tag) || TagRules.isEscapableRawText(tag));

  int _opaqueContent(int node, int tag, int contentStart) {
    var cursor = contentStart;
    final close = arena.atoms.resolve(tag);
    var contentEnd = _length;
    var after = _length;
    while (cursor < _length) {
      final found = _indexOf(_lt, cursor);
      if (found < 0 || found + 1 >= _length) break;
      if (_source.codeUnitAt(found + 1) == _slash &&
          _matchesIgnoreCase(found + 2, close)) {
        contentEnd = found;
        var gt = found + 2 + close.length;
        while (gt < _length && _source.codeUnitAt(gt) != _gt) {
          gt++;
        }
        after = switch (gt < _length) {
          true => gt + 1,
          false => _length,
        };
        break;
      }
      cursor = found + 1;
    }
    if (contentEnd > contentStart) {
      arena.addLeaf(
        tag: Atoms.text,
        parent: node,
        buffer: _buffer,
        start: contentStart,
        length: contentEnd - contentStart,
      );
    }
    _popTo(tag, after: after, before: contentEnd);
    return after;
  }

  int _endTag(int lessThan) {
    var cursor = lessThan + 2;
    final nameStart = cursor;
    while (cursor < _length && !_isNameEnd(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    final tag = arena.atoms.internSliceLower(_source, nameStart, cursor);
    while (cursor < _length && _source.codeUnitAt(cursor) != _gt) {
      cursor++;
    }
    final after = switch (cursor < _length) {
      true => cursor + 1,
      false => _length,
    };
    if (tag == Atoms.body || tag == Atoms.html) return after;
    if (tag == Atoms.head) {
      if (_mode == _Mode.inHead) _mode = _Mode.afterHead;
      _popTo(Atoms.head, after: after, before: lessThan);
      return after;
    }
    if (tag == Atoms.p && !_isOpen(Atoms.p)) {
      _emptyParagraph(lessThan, after);
      return after;
    }
    if (_kinds.isFormatting(tag)) {
      if (!_adopt(tag, after: after, before: lessThan)) {
        _closeOther(tag, after: after, before: lessThan);
      }
      return after;
    }
    if (tag == Atoms.form) {
      _closeForm(after: after, before: lessThan);
      return after;
    }
    if (!_kinds.isSpecial(tag)) {
      _closeOther(tag, after: after, before: lessThan);
      return after;
    }
    _popTo(tag, after: after, before: lessThan);
    return after;
  }

  /// An end tag of no special element closes the innermost element of its
  /// name, unless a special element is open inside that one, as the tree
  /// builder has it: `</span>` does not close a `<div>` opened in the span.
  void _closeOther(int tag, {required int after, required int before}) {
    for (var depth = _depth - 1; depth > 0; depth--) {
      final open = _tags[depth];
      if (open == tag) {
        _popTo(tag, after: after, before: before);
        return;
      }
      if (_kinds.isSpecial(open)) return;
    }
  }

  /// `</form>` takes the form out of the open elements, and only the form:
  /// the elements opened in it stay open, as the tree builder has it.
  void _closeForm({required int after, required int before}) {
    if (!_isOpen(Atoms.form)) return;
    arena.pendingEnd = before;
    while (_depth > 1 && _endsImplicitly(_tags[_depth - 1])) {
      _closeTop();
    }
    arena.pendingEnd = -1;
    for (var depth = _depth - 1; depth > 0; depth--) {
      if (_tags[depth] != Atoms.form) continue;
      _dropOpen(depth, after);
      return;
    }
  }

  static bool _endsImplicitly(int tag) => switch (tag) {
    Atoms.p ||
    Atoms.li ||
    Atoms.dd ||
    Atoms.dt ||
    Atoms.option ||
    Atoms.optgroup => true,
    _ => false,
  };

  /// The empty `<p>` an end p with no p open makes, as the tree builder
  /// makes one: `<p>a<div>b</div></p>` ends in one, which takes the
  /// margins of a paragraph.
  void _emptyParagraph(int lessThan, int after) {
    _tagStart = lessThan;
    final node = arena.openNode(
      tag: Atoms.p,
      parent: _placeFor(Atoms.p),
      buffer: _buffer,
      start: lessThan,
    );
    _foster(node);
    arena.sourceLength[node] = after - lessThan;
    arena.sourceEnd[node] = after;
    _push(node, Atoms.p);
    _popTo(Atoms.p, after: after, before: lessThan);
  }

  int _markup(int lessThan) {
    final next = lessThan + 1;
    final isComment =
        next + 1 < _length &&
        _source.codeUnitAt(next) == _bang &&
        _source.codeUnitAt(next + 1) == _dash &&
        next + 2 < _length &&
        _source.codeUnitAt(next + 2) == _dash;
    if (isComment) return _comment(lessThan);
    final isDoctype =
        _source.codeUnitAt(next) == _bang &&
        _matchesIgnoreCase(next + 1, 'doctype');
    final close = _indexOf(_gt, lessThan);
    final after = switch (close < 0) {
      true => _length,
      false => close + 1,
    };
    if (isDoctype) {
      if (_mode == _Mode.initial) {
        arena.addLeaf(
          tag: Atoms.doctype,
          parent: _root,
          buffer: _buffer,
          start: lessThan,
          length: after - lessThan,
        );
      }
      return after;
    }
    // `<?...>`, `<!...>` and `<![CDATA[...]]>` outside foreign content are
    // bogus comments. The data of `<?x>` keeps its `?`.
    final start = switch (_source.codeUnitAt(next) == _question) {
      true => next,
      false => next + 1,
    };
    final end = switch (close < 0) {
      true => _length,
      false => close,
    };
    arena.addLeaf(
      tag: Atoms.comment,
      parent: _stack[_depth - 1],
      buffer: _buffer,
      start: start,
      length: switch (end > start) {
        true => end - start,
        false => 0,
      },
    );
    return after;
  }

  /// `<!-- ... -->`, where `<!-->` and `<!--->` are empty comments and
  /// `--!>` also ends one.
  int _comment(int lessThan) {
    final contentStart = lessThan + 4;
    var contentEnd = contentStart;
    var after = _length;
    if (_source.codeUnitAt(contentStart) == _gt) {
      after = contentStart + 1;
    } else if (_matchesAt(contentStart, '->')) {
      after = contentStart + 2;
    } else {
      var cursor = contentStart;
      contentEnd = _length;
      while (cursor < _length) {
        final dashes = _indexOfSequence('--', cursor);
        if (dashes < 0) break;
        if (dashes + 2 < _length && _source.codeUnitAt(dashes + 2) == _gt) {
          contentEnd = dashes;
          after = dashes + 3;
          break;
        }
        if (_matchesAt(dashes + 2, '!>')) {
          contentEnd = dashes;
          after = dashes + 4;
          break;
        }
        cursor = dashes + 1;
      }
    }
    arena.addLeaf(
      tag: Atoms.comment,
      parent: _stack[_depth - 1],
      buffer: _buffer,
      start: contentStart,
      length: contentEnd - contentStart,
    );
    return after;
  }

  void _flushText(int start, int end) {
    if (end <= start) return;
    final isBlank = _isBlank(start, end);
    if (isBlank && _mode != _Mode.inBody) return;
    final parent = switch (isBlank) {
      true => _placeForBlank(),
      false => _placeForText(),
    };
    final leaf = arena.addLeaf(
      tag: Atoms.text,
      parent: parent,
      buffer: _buffer,
      start: start,
      length: end - start,
    );
    _foster(leaf);
  }

  int _attribute(int node, int from) {
    var cursor = from;
    final nameStart = cursor;
    while (cursor < _length) {
      final unit = _source.codeUnitAt(cursor);
      if (_isSpace(unit) || unit == _equals || unit == _gt || unit == _slash) {
        break;
      }
      cursor++;
    }
    if (cursor == nameStart) return cursor + 1;
    final name = arena.atoms.internSliceLower(_source, nameStart, cursor);
    cursor = _skipSpace(cursor);
    if (cursor >= _length || _source.codeUnitAt(cursor) != _equals) {
      arena.addAttribute(
        node,
        name: name,
        buffer: _buffer,
        start: nameStart,
        length: 0,
      );
      return cursor;
    }
    cursor = _skipSpace(cursor + 1);
    if (cursor >= _length) return cursor;
    final quote = _source.codeUnitAt(cursor);
    if (quote == _doubleQuote || quote == _singleQuote) {
      final valueStart = cursor + 1;
      var close = valueStart;
      while (close < _length && _source.codeUnitAt(close) != quote) {
        close++;
      }
      arena.addAttribute(
        node,
        name: name,
        buffer: _buffer,
        start: valueStart,
        length: close - valueStart,
      );
      return switch (close < _length) {
        true => close + 1,
        false => _length,
      };
    }
    final valueStart = cursor;
    while (cursor < _length) {
      final unit = _source.codeUnitAt(cursor);
      if (_isSpace(unit) || unit == _gt) break;
      cursor++;
    }
    arena.addAttribute(
      node,
      name: name,
      buffer: _buffer,
      start: valueStart,
      length: cursor - valueStart,
    );
    return cursor;
  }

  /// Applies implied end tags and the html/head/body skeleton, returning the
  /// parent a new [tag] element goes under.
  int _placeFor(int tag) {
    switch (tag) {
      case Atoms.html:
        if (_html == DocumentArena.noNode) return _root;
        return _stack[_depth - 1];
      case Atoms.head:
        _ensureHtml();
        return _html;
      case Atoms.body:
        _ensureHtml();
        _closeHead();
        return _html;
    }
    if (TagRules.isHeadContent(tag) &&
        (_mode == _Mode.initial ||
            _mode == _Mode.beforeHead ||
            _mode == _Mode.inHead)) {
      _ensureHead();
      return _head;
    }
    _ensureBody();
    if (TagRules.closesParagraph(tag) && _isOpen(Atoms.p)) {
      _popTo(Atoms.p, after: _tagStart, before: _tagStart);
    }
    final tableInTable =
        tag == Atoms.table && TagRules.fostersContent(_tags[_depth - 1]);
    if (tableInTable) _closeOpenTable();
    if (_isTablePart(tag)) _closeFostered(tag);
    _closeImplied(tag);
    _openImpliedTableParts(tag);
    if (!TagRules.staysInTable(tag)) return _fosterParent();
    return _stack[_depth - 1];
  }

  /// The table that content not allowed in it goes before, as the HTML
  /// tree builder fosters it out, or [DocumentArena.noNode].
  var _fosterTable = DocumentArena.noNode;

  /// The parent of what is added next: the open element, or, when that is
  /// a table, row group or row, the table's parent, the new node to go
  /// before the table.
  int _fosterParent() {
    _fosterTable = DocumentArena.noNode;
    final current = _stack[_depth - 1];
    if (!TagRules.fostersContent(_tags[_depth - 1])) return current;
    for (var depth = _depth - 1; depth > 0; depth--) {
      if (_tags[depth] != Atoms.table) continue;
      final table = _stack[depth];
      _fosterTable = table;
      final parent = arena.parentIdx[table];
      if (parent != DocumentArena.noNode) return parent;
      return _stack[depth - 1];
    }
    return current;
  }

  /// Moves [node], just added, before the table it was fostered out of.
  void _foster(int node) {
    final table = _fosterTable;
    if (table == DocumentArena.noNode) return;
    _fosterTable = DocumentArena.noNode;
    arena.placeBefore(node, table);
  }

  var _tagStart = 0;

  /// Opens the `<colgroup>` a column straight in a table implies, the
  /// `<tbody>` that a row straight in a table implies, and the
  /// row that a cell straight in a table or row group implies, as the HTML
  /// tree builder does; selectors and the UA sheet see them as Chrome does.
  void _openImpliedTableParts(int tag) {
    if (tag == Atoms.col && _tags[_depth - 1] == Atoms.table) {
      _openImplied(Atoms.colgroup);
      return;
    }
    final isCell = tag == Atoms.td || tag == Atoms.th;
    if (tag != Atoms.tr && !isCell) return;
    if (_tags[_depth - 1] == Atoms.table) _openImplied(Atoms.tbody);
    if (!isCell) return;
    final inRowGroup = switch (_tags[_depth - 1]) {
      Atoms.tbody || Atoms.thead || Atoms.tfoot => true,
      _ => false,
    };
    if (inRowGroup) _openImplied(Atoms.tr);
  }

  void _openImplied(int tag) {
    final node = arena.openNode(
      tag: tag,
      parent: _stack[_depth - 1],
      buffer: _buffer,
      start: _tagStart,
    );
    _push(node, tag);
  }

  /// Closes the open table a `<table>` start tag meets outside a cell, as
  /// the HTML tree builder does, so the new table follows it instead of
  /// going inside it.
  void _closeOpenTable() {
    for (var depth = _depth - 1; depth > 0; depth--) {
      if (_tags[depth] != Atoms.table) continue;
      arena.pendingEnd = _tagStart;
      while (_depth > depth) {
        _closeTop();
      }
      arena.pendingEnd = -1;
      return;
    }
  }

  static bool _isTablePart(int tag) => switch (tag) {
    Atoms.caption ||
    Atoms.colgroup ||
    Atoms.col ||
    Atoms.tbody ||
    Atoms.thead ||
    Atoms.tfoot ||
    Atoms.tr ||
    Atoms.td ||
    Atoms.th => true,
    _ => false,
  };

  /// Closes what was fostered out of the innermost open table, row group or
  /// row, so a table part that follows goes in it, as the tree builder
  /// clears the stack back to a table context.
  void _closeFostered(int tag) {
    for (var depth = _depth - 1; depth > 0; depth--) {
      final open = _tags[depth];
      // A column goes in the column group open for it.
      if (open == Atoms.colgroup && tag == Atoms.col) return;
      if (TagRules.fostersContent(open)) {
        _closeFrom(depth + 1);
        return;
      }
      final stops = switch (open) {
        Atoms.td || Atoms.th || Atoms.caption || Atoms.template => true,
        _ => false,
      };
      if (stops) return;
    }
  }

  /// Closes the open elements from [depth] up.
  void _closeFrom(int depth) {
    arena.pendingEnd = _tagStart;
    while (_depth > depth) {
      _closeTop();
    }
    arena.pendingEnd = -1;
  }

  void _closeImplied(int incoming) {
    for (var depth = _depth - 1; depth > 0; depth--) {
      final open = _tags[depth];
      if (TagRules.impliedEndCloses(incoming, open)) {
        arena.pendingEnd = _tagStart;
        while (_depth > depth) {
          _closeTop();
        }
        arena.pendingEnd = -1;
        if (!TagRules.impliedEndContinues(incoming)) return;
        continue;
      }
      if (TagRules.impliedEndStops(incoming, open)) return;
    }
  }

  int _placeForText() {
    _ensureBody();
    if (!_formats.isEmpty) _reopenFormatting();
    return _fosterParent();
  }

  /// Where white space goes: in a table, row group or row it stays there;
  /// elsewhere it is set in the formatting elements closed early, as text
  /// is.
  int _placeForBlank() {
    if (_formats.isEmpty) return _stack[_depth - 1];
    if (!TagRules.fostersContent(_tags[_depth - 1])) _reopenFormatting();
    return _stack[_depth - 1];
  }

  /// Where a new element [tag] goes, after the formatting elements it
  /// reopens.
  int _placeForElement(int tag) {
    final parent = _placeFor(tag);
    final reopens =
        !_formats.isEmpty &&
        _mode == _Mode.inBody &&
        _kinds.reopensFormatting(tag) &&
        _reopenFormatting();
    if (!reopens) return parent;
    return _fosterParent();
  }

  void _enter(int node, int tag, {required bool selfClosing}) {
    switch (tag) {
      case Atoms.html:
        _html = node;
        _mode = _Mode.beforeHead;
        _push(node, tag);
        return;
      case Atoms.head:
        _head = node;
        _mode = _Mode.inHead;
        _push(node, tag);
        return;
      case Atoms.body:
        _body = node;
        _mode = _Mode.inBody;
        _push(node, tag);
        return;
    }
    switch (tag) {
      case Atoms.style:
        _styleNodes.add(node);
      case Atoms.script:
        _scriptNodes.add(node);
      case Atoms.link:
        _linkNodes.add(node);
    }
    if (selfClosing || TagRules.isVoid(tag)) {
      arena.closeNode(node);
      return;
    }
    _push(node, tag);
    if (_mode != _Mode.inBody || !_kinds.isListed(tag)) return;
    if (_kinds.isFormatting(tag)) _formats.push(node);
    if (_kinds.isMarker(tag)) _formats.pushMarker();
  }

  void _ensureHtml() {
    if (_html != DocumentArena.noNode) return;
    final node = arena.openNode(
      tag: Atoms.html,
      parent: _root,
      buffer: _buffer,
    );
    _html = node;
    _mode = _Mode.beforeHead;
    _push(node, Atoms.html);
  }

  void _ensureHead() {
    _ensureHtml();
    if (_head != DocumentArena.noNode) return;
    final node = arena.openNode(
      tag: Atoms.head,
      parent: _html,
      buffer: _buffer,
    );
    _head = node;
    _mode = _Mode.inHead;
    _push(node, Atoms.head);
  }

  void _closeHead() {
    if (_head != DocumentArena.noNode && _isOpen(Atoms.head)) {
      _popTo(Atoms.head);
    }
    if (_mode != _Mode.inBody) _mode = _Mode.afterHead;
  }

  void _ensureBody() {
    if (_body != DocumentArena.noNode) {
      if (_mode != _Mode.inBody) _mode = _Mode.inBody;
      return;
    }
    _ensureHtml();
    if (_head == DocumentArena.noNode) {
      final head = arena.openNode(
        tag: Atoms.head,
        parent: _html,
        buffer: _buffer,
      );
      arena.closeNode(head);
      _head = head;
    }
    _closeHead();
    final node = arena.openNode(
      tag: Atoms.body,
      parent: _html,
      buffer: _buffer,
    );
    _body = node;
    _mode = _Mode.inBody;
    _push(node, Atoms.body);
  }

  /// Closes the link a new `<a>` meets still open since the last marker,
  /// as the tree builder does: the adoption agency closes it, and it
  /// leaves the open elements and the formatting list if it is still in
  /// either.
  void _closeOpenLink() {
    final entry = _formats.lastWithTag(Atoms.a);
    if (entry < 0) return;
    final link = _formats[entry];
    _adoptAt(Atoms.a, _tagStart);
    _formats.remove(link);
    final depth = _depthOf(link);
    if (depth >= 0) _dropOpen(depth, _tagStart);
  }

  void _adoptAt(int subject, int offset) {
    _adopt(subject, after: offset, before: offset);
  }

  /// The tree builder's adoption agency for an end tag (or the `a` or
  /// `nobr` start tag that closes an open one) named [subject]: the
  /// formatting element it closes ends there, and a block opened inside it
  /// moves out after it, holding a copy of it around what the block held,
  /// so formatting closed in the wrong order still nests. False when no
  /// formatting element of that name is open, for the end tag to close what
  /// any other end tag closes.
  bool _adopt(int subject, {required int after, required int before}) {
    final current = _stack[_depth - 1];
    // Closing the formatting element opened last, nested as it should be.
    final closesLast =
        _tags[_depth - 1] == subject &&
        !_formats.isEmpty &&
        _formats[_formats.length - 1] == current;
    if (closesLast) {
      arena.pendingEnd = after;
      _closeTop();
      arena.pendingEnd = -1;
      _formats.removeAt(_formats.length - 1);
      return true;
    }
    final closesCurrent =
        _tags[_depth - 1] == subject && _formats.indexOf(current) < 0;
    if (closesCurrent) {
      arena.pendingEnd = after;
      _closeTop();
      arena.pendingEnd = -1;
      return true;
    }
    for (var round = 0; round < _adoptionRounds; round++) {
      final entry = _formats.lastWithTag(subject);
      if (entry < 0) return round > 0;
      final formatting = _formats[entry];
      final depth = _depthOf(formatting);
      if (depth < 0) {
        _formats.removeAt(entry);
        return true;
      }
      if (!_inScopeAt(depth) || _holdsSelect(depth)) return true;
      var furthest = -1;
      for (var above = depth + 1; above < _depth; above++) {
        if (!_kinds.isSpecial(_tags[above])) continue;
        furthest = above;
        break;
      }
      if (furthest < 0) {
        while (_depth > depth) {
          arena.pendingEnd = switch (_depth - 1 == depth) {
            true => after,
            false => before,
          };
          _closeTop();
        }
        arena.pendingEnd = -1;
        _formats.remove(formatting);
        return true;
      }
      _moveOutOf(entry, depth, furthest, after: after, before: before);
    }
    return true;
  }

  /// One round of the adoption agency for the formatting element at
  /// [entry] in the list and [depth] in the open elements, with the block
  /// [furthest] open inside it.
  void _moveOutOf(
    int entry,
    int depth,
    int furthest, {
    required int after,
    required int before,
  }) {
    final formatting = _stack[depth];
    final common = _stack[depth - 1];
    final block = _stack[furthest];
    var bookmark = entry;
    var last = block;
    var at = furthest;
    for (var round = 1; ; round++) {
      at--;
      final node = _stack[at];
      if (node == formatting) break;
      var listed = _formats.indexOf(node);
      if (round > 3 && listed >= 0) {
        _formats.removeAt(listed);
        if (listed < bookmark) bookmark--;
        listed = -1;
      }
      if (listed < 0) {
        _dropOpen(at, before);
        continue;
      }
      final copy = _copyOf(node);
      _formats[listed] = copy;
      _stack[at] = copy;
      if (last == block) bookmark = listed + 1;
      arena.placeLast(last, copy);
      last = copy;
    }
    _placeIn(last, common);
    final copy = _copyOf(formatting);
    while (arena.firstChildIdx[block] != DocumentArena.noNode) {
      arena.placeLast(arena.firstChildIdx[block], copy);
    }
    arena.placeLast(copy, block);
    _formats.insertAt(bookmark, copy);
    _formats.remove(formatting);
    _dropOpen(_depthOf(formatting), after);
    final tag = arena.tagAtom[copy];
    final blockDepth = _depthOf(block);
    _insertOpen(blockDepth + 1, copy, tag);
  }

  /// Puts [node] last in [target], or, when [target] is a table part that
  /// holds no such content, before the table, as content fostered out of
  /// it goes.
  void _placeIn(int node, int target) {
    if (!TagRules.fostersContent(arena.tagAtom[target])) {
      arena.placeLast(node, target);
      return;
    }
    for (var depth = _depth - 1; depth > 0; depth--) {
      if (_tags[depth] != Atoms.table) continue;
      final table = _stack[depth];
      final parent = arena.parentIdx[table];
      if (parent == DocumentArena.noNode) {
        arena.placeLast(node, _stack[depth - 1]);
        return;
      }
      arena.placeLast(node, parent);
      arena.placeBefore(node, table);
      return;
    }
    arena.placeLast(node, target);
  }

  /// A new element as [node]'s start tag made it, last in [parent] or in
  /// no tree yet.
  int _copyOf(int node, {int parent = DocumentArena.noNode}) {
    final copy = arena.openNode(
      tag: arena.tagAtom[node],
      parent: parent,
      buffer: arena.bufferId[node],
      start: arena.sourceStart[node],
      length: arena.sourceLength[node],
    );
    arena.copyAttributes(node, copy);
    return copy;
  }

  /// Opens again the formatting elements closed before their end tags
  /// since the last marker, as the tree builder reconstructs them before
  /// text and most start tags in a body: copies of them nest at the
  /// insertion point. Whether any opened.
  bool _reopenFormatting() {
    final length = _formats.length;
    if (length == 0) return false;
    if (_isOpenEntry(length - 1)) return false;
    var index = length - 1;
    while (index > 0 && !_isOpenEntry(index - 1)) {
      index--;
    }
    for (; index < length; index++) {
      final copy = _copyOf(_formats[index], parent: _fosterParent());
      _foster(copy);
      _push(copy, arena.tagAtom[copy]);
      _formats[index] = copy;
    }
    return true;
  }

  /// Whether the list's entry at [index] is a marker or an open element.
  bool _isOpenEntry(int index) {
    final node = _formats[index];
    return node == FormattingList.marker || _depthOf(node) >= 0;
  }

  /// Where [node] stands in the open elements, or -1.
  int _depthOf(int node) {
    for (var depth = _depth - 1; depth > 0; depth--) {
      if (_stack[depth] == node) return depth;
    }
    return -1;
  }

  /// Whether a select is open inside the element at [depth], where the
  /// tree builder ignores the end tags of formatting elements.
  bool _holdsSelect(int depth) {
    for (var above = depth + 1; above < _depth; above++) {
      if (_tags[above] == Atoms.select) return true;
    }
    return false;
  }

  /// Whether the open element at [depth] is in scope: no table, cell,
  /// caption, template or object is open inside it.
  bool _inScopeAt(int depth) {
    for (var above = depth + 1; above < _depth; above++) {
      if (_kinds.isScopeBoundary(_tags[above])) return false;
    }
    return true;
  }

  /// Takes the element at [depth] out of the open elements, ending at
  /// [end]; with elements still open in it, its subtree no longer ends
  /// where the arena does.
  void _dropOpen(int depth, int end) {
    arena.pendingEnd = end;
    arena.closeNode(_stack[depth]);
    arena.pendingEnd = -1;
    if (depth < _depth - 1) arena.isLinear = false;
    _removeOpen(depth);
  }

  void _removeOpen(int depth) {
    _stack.setRange(depth, _depth - 1, _stack, depth + 1);
    _tags.setRange(depth, _depth - 1, _tags, depth + 1);
    _depth--;
  }

  void _insertOpen(int depth, int node, int tag) {
    _push(node, tag);
    _stack.setRange(depth + 1, _depth, _stack, depth);
    _tags.setRange(depth + 1, _depth, _tags, depth);
    _stack[depth] = node;
    _tags[depth] = tag;
  }

  static const int _adoptionRounds = 8;

  /// Closes the open element on top; a cell, caption or object takes the
  /// formatting opened in it along.
  void _closeTop() {
    _depth--;
    if (!_formats.isEmpty && _kinds.isMarker(_tags[_depth])) {
      _formats.clearToMarker();
    }
    arena.closeNode(_stack[_depth]);
  }

  void _push(int node, int tag) {
    if (_depth == _stack.length) {
      _stack = Int32List(_depth * 2)..setRange(0, _depth, _stack);
      _tags = Int32List(_depth * 2)..setRange(0, _depth, _tags);
    }
    _stack[_depth] = node;
    _tags[_depth] = tag;
    _depth++;
  }

  bool _isOpen(int tag) {
    for (var depth = _depth - 1; depth > 0; depth--) {
      if (_tags[depth] == tag) return true;
      if (TagRules.isScopeBoundary(_tags[depth])) return false;
    }
    return false;
  }

  /// Closes elements down to the nearest open [tag]. The target ends at
  /// [after], the elements it implicitly closed at [before].
  void _popTo(int tag, {int after = -1, int before = -1}) {
    final crossesCells = TagRules.isTableStructure(tag);
    var depth = _depth - 1;
    while (depth > 0 && _tags[depth] != tag) {
      final open = _tags[depth];
      final blocked = switch (crossesCells) {
        true => open == Atoms.html || open == Atoms.body,
        false => TagRules.isScopeBoundary(open),
      };
      if (blocked) return;
      depth--;
    }
    if (depth <= 0) return;
    while (_depth > depth) {
      arena.pendingEnd = switch (_depth - 1 == depth) {
        true => after,
        false => before,
      };
      _closeTop();
    }
    arena.pendingEnd = -1;
  }

  void _closeAll() {
    arena.pendingEnd = _length;
    while (_depth > 0) {
      _depth--;
      arena.closeNode(_stack[_depth]);
    }
    arena.pendingEnd = -1;
  }

  int _indexOf(int unit, int from) {
    for (var index = from; index < _length; index++) {
      if (_source.codeUnitAt(index) == unit) return index;
    }
    return -1;
  }

  int _indexOfSequence(String sequence, int from) {
    final first = sequence.codeUnitAt(0);
    var index = from;
    while (index <= _length - sequence.length) {
      final found = _indexOf(first, index);
      if (found < 0 || found > _length - sequence.length) return -1;
      if (_matchesAt(found, sequence)) return found;
      index = found + 1;
    }
    return -1;
  }

  bool _matchesAt(int index, String text) {
    if (index + text.length > _length) return false;
    for (var offset = 0; offset < text.length; offset++) {
      if (_source.codeUnitAt(index + offset) != text.codeUnitAt(offset)) {
        return false;
      }
    }
    return true;
  }

  bool _matchesIgnoreCase(int index, String lowerText) {
    if (index + lowerText.length > _length) return false;
    for (var offset = 0; offset < lowerText.length; offset++) {
      var unit = _source.codeUnitAt(index + offset);
      if (unit >= 0x41 && unit <= 0x5A) unit += 0x20;
      if (unit != lowerText.codeUnitAt(offset)) return false;
    }
    return true;
  }

  bool _isBlank(int start, int end) {
    for (var index = start; index < end; index++) {
      if (!_isSpace(_source.codeUnitAt(index))) return false;
    }
    return true;
  }

  int _skipSpace(int from) {
    var cursor = from;
    while (cursor < _length && _isSpace(_source.codeUnitAt(cursor))) {
      cursor++;
    }
    return cursor;
  }

  static bool _isSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0C ||
      unit == 0x0D;

  static bool _isNameEnd(int unit) =>
      _isSpace(unit) || unit == _slash || unit == _gt;

  static bool _isAsciiLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);

  static const int _lt = 0x3C;
  static const int _gt = 0x3E;
  static const int _slash = 0x2F;
  static const int _bang = 0x21;
  static const int _question = 0x3F;
  static const int _dash = 0x2D;
  static const int _equals = 0x3D;
  static const int _doubleQuote = 0x22;
  static const int _singleQuote = 0x27;
}
