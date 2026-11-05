import 'dart:typed_data';

import 'package:fluffy_markdown/src/inline/inline.dart';
import 'package:fluffy_markdown/src/refs/refs.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// Parses a leaf block's text into an [InlineTree], as cmark-gfm does:
/// code spans, escapes, references, autolinks and raw HTML as they are met,
/// links and images when their closing bracket is, and emphasis and
/// strikethrough from the delimiter runs once the brackets settle.
final class InlineParser {
  InlineParser(this.tree, this.definitions);

  final InlineTree tree;
  final LinkDefinitions definitions;
  // Scratch for one parse at a time, shared by every parser of the
  // isolate so a document kept for its updates holds none of it.
  static final DelimiterStack _stack = DelimiterStack();

  /// Whether GitHub's inline extensions are read: strikethrough, extended
  /// autolinks and footnote references.
  bool gfm = true;

  /// Whether the text is a table cell's, where `\|` stands for a pipe even
  /// inside a code span.
  bool inTableCell = false;

  /// Whether tags and comments are raw HTML; without, they are text.
  bool rawHtml = true;

  /// The code units that open and close a host's mark
  /// (`MarkdownMarker`), or `-1` when there is none.
  int markerOpen = -1;
  int markerClose = -1;

  late Subject _subject;
  var _text = '';
  var _start = 0;
  var _end = 0;
  var _pos = 0;
  var _root = InlineTree.none;

  static const int _maxBackticks = 1000;
  static final Int32List _backtickEnds = Int32List(_maxBackticks + 1);
  var _scannedForBackticks = false;

  /// Parses [subject] and returns the root of the tree.
  int parse(Subject subject) {
    _subject = subject;
    _text = subject.text;
    _start = subject.start;
    _end = subject.end;
    _pos = _start;
    _root = tree.reset();
    _stack.clear();
    _scannedForBackticks = false;
    while (_pos < _end) {
      _parseInline();
    }
    _processEmphasis(DelimiterStack.none);
    return _root;
  }

  int _peek(int position) {
    if (position < _end) return _text.codeUnitAt(position);
    return 0;
  }

  void _append(int node) => tree.append(_root, node);

  int _textNode(int from, int to) => tree.make(InlineKind.text, from, to);

  void _parseInline() {
    final unit = _text.codeUnitAt(_pos);
    switch (unit) {
      case Chars.lineFeed || Chars.carriageReturn:
        _append(_newline());
      case Chars.backtick:
        _append(_backticks());
      case Chars.backslash:
        _append(_backslash());
      case Chars.ampersand:
        _append(_entity());
      case Chars.lessThan:
        _append(_pointyBrace());
      case Chars.star || Chars.underscore:
        _append(_delimiterRun(unit));
      case Chars.tilde when gfm:
        _append(_tildeRun());
      case Chars.openBracket:
        final node = _textNode(_pos, _pos + 1);
        _pos++;
        _append(node);
        _stack.pushBracket(node, _pos, image: false);
      case Chars.closeBracket:
        final node = _closeBracket();
        if (node != InlineTree.none) _append(node);
      case Chars.bang:
        final opensImage =
            _peek(_pos + 1) == Chars.openBracket &&
            !(gfm && _peek(_pos + 2) == Chars.caret);
        if (opensImage) {
          final node = _textNode(_pos, _pos + 2);
          _pos += 2;
          _append(node);
          _stack.pushBracket(node, _pos, image: true);
        } else {
          _append(_textNode(_pos, _pos + 1));
          _pos++;
        }
      default:
        if (unit == markerOpen && _marker()) return;
        if (gfm && _autolink(unit)) return;
        _plainText();
    }
  }

  /// Whether a host's mark starts at the cursor, appended: [markerOpen],
  /// then a value of no line end and no other [markerOpen], then
  /// [markerClose].
  bool _marker() {
    var cursor = _pos + 1;
    while (cursor < _end) {
      final unit = _text.codeUnitAt(cursor);
      if (unit == markerClose) break;
      if (unit == markerOpen || Chars.isLineEnd(unit)) return false;
      cursor++;
    }
    if (cursor >= _end) return false;
    _append(tree.make(InlineKind.marker, _pos, cursor + 1));
    _pos = cursor + 1;
    return true;
  }

  static final Uint8List _special = () {
    final table = Uint8List(128);
    for (final unit in '\n\r`\\&*_[]<!~'.codeUnits) {
      table[unit] = 1;
    }
    table[0x77] = 2;
    table[Chars.colon] = 2;
    return table;
  }();

  void _plainText() {
    final from = _pos;
    var cursor = _pos + 1;
    while (cursor < _end) {
      final unit = _text.codeUnitAt(cursor);
      if (unit == markerOpen) break;
      if (unit < 128) {
        final kind = _special[unit];
        if (kind == 1) break;
        if (kind == 2 && gfm && _mayAutolink(cursor)) break;
      }
      cursor++;
    }
    _pos = cursor;
    var to = cursor;
    if (cursor < _end && Chars.isLineEnd(_text.codeUnitAt(cursor))) {
      while (to > from && Chars.isAsciiSpace(_text.codeUnitAt(to - 1))) {
        to--;
      }
    }
    _append(_textNode(from, to));
  }

  /// Whether an extended autolink may start at [at], a `w` or `:`.
  bool _mayAutolink(int at) {
    final unit = _text.codeUnitAt(at);
    if (unit == Chars.colon) {
      return _peek(at + 1) == Chars.slash && _peek(at + 2) == Chars.slash;
    }
    return _peek(at + 1) == 0x77 &&
        _peek(at + 2) == 0x77 &&
        _peek(at + 3) == Chars.dot;
  }

  int _newline() {
    final at = _pos;
    if (_peek(_pos) == Chars.carriageReturn) _pos++;
    if (_peek(_pos) == Chars.lineFeed) _pos++;
    while (Chars.isSpaceOrTab(_peek(_pos))) {
      _pos++;
    }
    final hard =
        at - 2 >= _start &&
        _text.codeUnitAt(at - 1) == Chars.space &&
        _text.codeUnitAt(at - 2) == Chars.space;
    return switch (hard) {
      true => tree.make(InlineKind.hardBreak, at, _pos),
      false => tree.make(InlineKind.softBreak, at, _pos),
    };
  }

  int _backticks() {
    final from = _pos;
    while (_peek(_pos) == Chars.backtick) {
      _pos++;
    }
    final ticks = _pos - from;
    final contentStart = _pos;
    final close = _scanToClosingBackticks(ticks);
    if (close < 0) {
      _pos = contentStart;
      return _textNode(from, contentStart);
    }
    _pos = close;
    final contentEnd = close - ticks;
    return _codeSpan(from, contentStart, contentEnd, close);
  }

  int _scanToClosingBackticks(int openLength) {
    if (openLength > _maxBackticks) return -1;
    if (_scannedForBackticks && _backtickEnds[openLength] <= _pos) return -1;
    var cursor = _pos;
    while (true) {
      while (cursor < _end && _text.codeUnitAt(cursor) != Chars.backtick) {
        cursor++;
      }
      if (cursor >= _end) break;
      final runStart = cursor;
      while (cursor < _end && _text.codeUnitAt(cursor) == Chars.backtick) {
        cursor++;
      }
      final run = cursor - runStart;
      if (run <= _maxBackticks) _backtickEnds[run] = runStart;
      if (run == openLength) return cursor;
    }
    _scannedForBackticks = true;
    return -1;
  }

  /// A code span over `[contentStart, contentEnd)`: line endings read as
  /// spaces, and one space stripped from each end when both have one.
  int _codeSpan(int from, int contentStart, int contentEnd, int to) {
    var hasLineEnd = false;
    var allSpace = true;
    var hasEscapedPipe = false;
    for (var index = contentStart; index < contentEnd; index++) {
      final unit = _text.codeUnitAt(index);
      if (Chars.isLineEnd(unit)) {
        hasLineEnd = true;
        continue;
      }
      if (unit != Chars.space) allSpace = false;
      if (inTableCell &&
          unit == Chars.backslash &&
          index + 1 < contentEnd &&
          _text.codeUnitAt(index + 1) == Chars.pipe) {
        hasEscapedPipe = true;
      }
    }
    var innerStart = contentStart;
    var innerEnd = contentEnd;
    final startsWithSpace =
        innerEnd > innerStart && _isCodeSpace(_text.codeUnitAt(innerStart));
    final endsWithSpace =
        innerEnd > innerStart && _isCodeSpace(_text.codeUnitAt(innerEnd - 1));
    if (!allSpace && startsWithSpace && endsWithSpace) {
      innerStart += _codeSpaceLength(innerStart);
      innerEnd -= _codeSpaceLengthBefore(innerEnd);
    }
    final node = tree.make(InlineKind.code, innerStart, innerEnd);
    if (hasLineEnd || hasEscapedPipe) {
      final buffer = StringBuffer();
      var index = innerStart;
      while (index < innerEnd) {
        final unit = _text.codeUnitAt(index);
        if (unit == Chars.carriageReturn) {
          buffer.writeCharCode(Chars.space);
          index++;
          if (index < innerEnd && _text.codeUnitAt(index) == Chars.lineFeed) {
            index++;
          }
          continue;
        }
        if (unit == Chars.lineFeed) {
          buffer.writeCharCode(Chars.space);
          index++;
          continue;
        }
        if (hasEscapedPipe &&
            unit == Chars.backslash &&
            index + 1 < innerEnd &&
            _text.codeUnitAt(index + 1) == Chars.pipe) {
          index++;
          continue;
        }
        buffer.writeCharCode(unit);
        index++;
      }
      tree.literals.add(buffer.toString());
      tree.extra[node] = tree.literals.length - 1;
    }
    return node;
  }

  static bool _isCodeSpace(int unit) =>
      unit == Chars.space || Chars.isLineEnd(unit);

  int _codeSpaceLength(int at) {
    if (_text.codeUnitAt(at) == Chars.carriageReturn &&
        at + 1 < _end &&
        _text.codeUnitAt(at + 1) == Chars.lineFeed) {
      return 2;
    }
    return 1;
  }

  int _codeSpaceLengthBefore(int end) {
    if (_text.codeUnitAt(end - 1) == Chars.lineFeed &&
        end - 2 >= _start &&
        _text.codeUnitAt(end - 2) == Chars.carriageReturn) {
      return 2;
    }
    return 1;
  }

  int _backslash() {
    final at = _pos;
    final next = _peek(at + 1);
    if (Chars.isAsciiPunctuation(next)) {
      _pos += 2;
      return _textNode(at + 1, at + 2);
    }
    if (at + 1 < _end && Chars.isLineEnd(next)) {
      _pos++;
      if (_peek(_pos) == Chars.carriageReturn) _pos++;
      if (_peek(_pos) == Chars.lineFeed) _pos++;
      while (Chars.isSpaceOrTab(_peek(_pos))) {
        _pos++;
      }
      return tree.make(InlineKind.hardBreak, at, _pos);
    }
    _pos++;
    return _textNode(at, at + 1);
  }

  int _entity() {
    final at = _pos;
    final reference = Entities.decodeAt(_text, at, _end);
    if (reference == null) {
      _pos++;
      return _textNode(at, at + 1);
    }
    final (decoded, length) = reference;
    _pos += length;
    return tree.makeLiteral(decoded, at, _pos);
  }

  int _pointyBrace() {
    final at = _pos;
    final uriEnd = Autolinks.scanUri(_text, at + 1, _end);
    if (uriEnd > 0) {
      _pos = uriEnd;
      return _autolinkNode(at, at + 1, uriEnd - 1, email: false);
    }
    final emailEnd = Autolinks.scanEmail(_text, at + 1, _end);
    if (emailEnd > 0) {
      _pos = emailEnd;
      return _autolinkNode(at, at + 1, emailEnd - 1, email: true);
    }
    final htmlEnd = switch (rawHtml) {
      true => HtmlTagScanner.scan(_text, at, _end),
      false => -1,
    };
    if (htmlEnd > 0) {
      _pos = htmlEnd;
      return tree.make(InlineKind.html, at, htmlEnd);
    }
    _pos++;
    return _textNode(at, at + 1);
  }

  int _autolinkNode(
    int from,
    int textStart,
    int textEnd, {
    required bool email,
  }) {
    final written = _text.substring(textStart, textEnd);
    final unescaped = Entities.decodeAll(written);
    final url = switch (email) {
      true => 'mailto:${LinkSyntax.normalizeUrl(unescaped)}',
      false => LinkSyntax.normalizeUrl(unescaped),
    };
    final plain = !email && url == written;
    final (urlStart, urlEnd) = switch (plain) {
      true => _sourceRange(textStart, textEnd),
      false => (-1, -1),
    };
    tree.targets.add(
      InlineTarget(url: url, title: null, urlStart: urlStart, urlEnd: urlEnd),
    );
    final link = tree.make(
      InlineKind.link,
      from,
      textEnd + 1,
      tree.targets.length - 1,
    );
    final label = switch (unescaped == written) {
      true => _textNode(textStart, textEnd),
      false => tree.makeLiteral(unescaped, textStart, textEnd),
    };
    tree.append(link, label);
    return link;
  }

  /// The source range `[from, to)` of the subject comes from when the
  /// source reads the same there, or `-1`s.
  (int, int) _sourceRange(int from, int to) {
    if (_subject.isSource) return (from, to);
    final sourceFrom = _subject.toSource(from);
    final sourceTo = _subject.toSource(to);
    final same =
        sourceTo - sourceFrom == to - from &&
        _subject.source.substring(sourceFrom, sourceTo) ==
            _text.substring(from, to);
    return switch (same) {
      true => (sourceFrom, sourceTo),
      false => (-1, -1),
    };
  }

  /// Whether the text at the cursor is an extended autolink, appended.
  bool _autolink(int unit) {
    if (unit != Chars.colon && unit != 0x77) return false;
    if (_stack.lastBracket != DelimiterStack.none) return false;
    final match = switch (unit) {
      Chars.colon => Autolinks.matchUrl(
        _text,
        _start,
        _pos,
        _end,
        stop: markerOpen,
      ),
      _ => Autolinks.matchWww(_text, _start, _pos, _end, stop: markerOpen),
    };
    if (match == null) return false;
    final (from, to, written) = match;
    final url = LinkSyntax.normalizeUrl(written);
    if (from < _pos) _unput(_pos - from);
    _pos = to;
    final plain = url == _text.substring(from, to);
    final (urlStart, urlEnd) = switch (plain) {
      true => _sourceRange(from, to),
      false => (-1, -1),
    };
    tree.targets.add(
      InlineTarget(url: url, title: null, urlStart: urlStart, urlEnd: urlEnd),
    );
    final link = tree.make(InlineKind.link, from, to, tree.targets.length - 1);
    tree.append(link, _textNode(from, to));
    _append(link);
    return true;
  }

  /// Takes [count] characters back off the end of the last text node, as
  /// a URL's scheme read as text turns out to start an autolink.
  void _unput(int count) {
    final last = tree.lastChild[_root];
    if (last == InlineTree.none || tree.kind[last] != InlineKind.text) return;
    tree.end[last] -= count;
    if (tree.end[last] <= tree.start[last]) tree.unlink(last);
  }

  int _delimiterRun(int char) {
    final from = _pos;
    final (count, opens, closes) = _scanDelimiters(char);
    final node = _textNode(from, from + count);
    if (opens || closes) _stack.push(char, node, _pos, count, opens, closes);
    return node;
  }

  int _tildeRun() {
    final from = _pos;
    final before = _codePointBefore(from, skipTildes: false);
    var cursor = from;
    while (cursor < _end &&
        cursor - from < 100 &&
        _text.codeUnitAt(cursor) == Chars.tilde) {
      cursor++;
    }
    _pos = cursor;
    final count = cursor - from;
    final after = Chars.codePointAt(_text, cursor, _end);
    final (opens, closes) = _flanking(before, after);
    final node = _textNode(from, cursor);
    if ((opens || closes) && (count == 1 || count == 2)) {
      _stack.push(Chars.tilde, node, _pos, count, opens, closes);
    }
    return node;
  }

  (int, bool, bool) _scanDelimiters(int char) {
    final from = _pos;
    final before = _codePointBefore(from, skipTildes: gfm);
    var cursor = from;
    while (cursor < _end && _text.codeUnitAt(cursor) == char) {
      cursor++;
    }
    _pos = cursor;
    var afterAt = cursor;
    if (gfm) {
      while (afterAt < _end && _text.codeUnitAt(afterAt) == Chars.tilde) {
        afterAt++;
      }
    }
    final after = Chars.codePointAt(_text, afterAt, _end);
    final (left, right) = _flanking(before, after);
    if (char == Chars.underscore) {
      final opens = left && (!right || Chars.isUnicodePunctuation(before));
      final closes = right && (!left || Chars.isUnicodePunctuation(after));
      return (cursor - from, opens, closes);
    }
    return (cursor - from, left, right);
  }

  int _codePointBefore(int at, {required bool skipTildes}) {
    var cursor = at;
    if (skipTildes) {
      while (cursor > _start && _text.codeUnitAt(cursor - 1) == Chars.tilde) {
        cursor--;
      }
    }
    return Chars.codePointBefore(_text, cursor, _start);
  }

  static (bool, bool) _flanking(int before, int after) {
    final spaceAfter = Chars.isUnicodeWhitespace(after);
    final spaceBefore = Chars.isUnicodeWhitespace(before);
    final punctuationAfter = Chars.isUnicodePunctuation(after);
    final punctuationBefore = Chars.isUnicodePunctuation(before);
    final left =
        !spaceAfter && (!punctuationAfter || spaceBefore || punctuationBefore);
    final right =
        !spaceBefore && (!punctuationBefore || spaceAfter || punctuationAfter);
    return (left, right);
  }

  /// A `]`: a link or image when the bracket before it and what follows
  /// make one, a footnote reference, or text.
  int _closeBracket() {
    final at = _pos;
    _pos++;
    final afterBracket = _pos;
    final opener = _stack.lastBracket;
    if (opener == DelimiterStack.none) return _textNode(at, at + 1);
    final isImage = _stack.bracketImage[opener] == 1;
    if (_stack.bracketActive[opener] == 0) {
      _stack.popBracket();
      return _textNode(at, at + 1);
    }
    final textStart = _stack.bracketPosition[opener];
    final target =
        _inlineTarget(afterBracket) ?? _referenceTarget(opener, textStart, at);
    if (target != null) {
      return _makeLink(opener, isImage: isImage, target: target, to: _pos);
    }
    final footnote = _footnoteReference(opener, at);
    if (footnote) return InlineTree.none;
    _stack.popBracket();
    _pos = afterBracket;
    return _textNode(at, at + 1);
  }

  /// `(destination "title")` after the bracket, read, or `null`.
  InlineTarget? _inlineTarget(int afterBracket) {
    if (_peek(afterBracket) != Chars.openParen) return null;
    final destinationAt = LinkSyntax.skipSpacesAndLine(
      _text,
      afterBracket + 1,
      _end,
    );
    var urlStart = destinationAt;
    var urlEnd = destinationAt;
    var cursor = destinationAt;
    final destination = LinkSyntax.scanDestination(_text, destinationAt, _end);
    if (destination != null) {
      (cursor, urlStart, urlEnd) = destination;
    }
    final titleAt = LinkSyntax.skipSpacesAndLine(_text, cursor, _end);
    var titleEnd = titleAt;
    if (titleAt != cursor) {
      final scanned = LinkSyntax.scanTitle(_text, titleAt, _end);
      if (scanned >= 0) titleEnd = scanned;
    }
    final hasTitle = titleEnd > titleAt;
    final closeAt = LinkSyntax.skipSpacesAndLine(_text, titleEnd, _end);
    if (_peek(closeAt) != Chars.closeParen) return null;
    final destinationEmptyOk = destination != null || cursor == destinationAt;
    if (!destinationEmptyOk) return null;
    _pos = closeAt + 1;
    final url = LinkSyntax.normalizeUrl(
      Entities.unescape(_text, urlStart, urlEnd),
    );
    final title = switch (hasTitle) {
      true => Entities.unescape(_text, titleAt + 1, titleEnd - 1),
      false => null,
    };
    final (sourceUrlStart, sourceUrlEnd) = _sourceRange(urlStart, urlEnd);
    final (sourceTitleStart, sourceTitleEnd) = switch (hasTitle) {
      true => _sourceRange(titleAt + 1, titleEnd - 1),
      false => (-1, -1),
    };
    return InlineTarget(
      url: url,
      title: title,
      urlStart: sourceUrlStart,
      urlEnd: sourceUrlEnd,
      titleStart: sourceTitleStart,
      titleEnd: sourceTitleEnd,
    );
  }

  /// A reference link's target: `[label]` after the bracket, or the link
  /// text itself as the label, or `null`.
  InlineTarget? _referenceTarget(int opener, int textStart, int bracketAt) {
    final afterBracket = bracketAt + 1;
    final labelEnd = LinkSyntax.scanLabel(_text, afterBracket, _end);
    var labelStart = -1;
    var labelStop = -1;
    if (labelEnd > 0 &&
        LinkSyntax.hasContent(_text, afterBracket + 1, labelEnd - 1)) {
      labelStart = afterBracket + 1;
      labelStop = labelEnd - 1;
      _pos = labelEnd;
    } else {
      _pos = afterBracket;
      final collapsedOrShortcut = _stack.bracketAfter[opener] == 0;
      if (!collapsedOrShortcut) return null;
      labelStart = textStart;
      labelStop = bracketAt;
      if (labelEnd > 0) _pos = labelEnd;
      if (bracketAt - textStart > LinkSyntax.maxLabelLength) return null;
    }
    final label = LinkSyntax.normalizeLabel(_text, labelStart, labelStop);
    final definition = definitions[label];
    if (definition == null) {
      _pos = afterBracket;
      return null;
    }
    return InlineTarget(
      url: definition.url,
      title: definition.title,
      urlStart: definition.urlStart,
      urlEnd: definition.urlEnd,
      titleStart: definition.titleStart,
      titleEnd: definition.titleEnd,
    );
  }

  int _makeLink(
    int opener, {
    required bool isImage,
    required InlineTarget target,
    required int to,
  }) {
    final openerNode = _stack.bracketNode[opener];
    tree.targets.add(target);
    final link = tree.make(
      switch (isImage) {
        true => InlineKind.image,
        false => InlineKind.link,
      },
      tree.start[openerNode],
      to,
      tree.targets.length - 1,
    );
    tree.insertBefore(openerNode, link);
    tree.adopt(link, openerNode, InlineTree.none);
    tree.unlink(openerNode);
    _processEmphasis(_stack.bracketDelimiter[opener]);
    _stack.popBracket();
    if (!isImage) _stack.deactivateLinkBrackets();
    // The link was put in place of its bracket; nothing more to append.
    return InlineTree.none;
  }

  /// A footnote reference `[^label]` whose label no definition took as a
  /// link, as cmark-gfm reads one.
  bool _footnoteReference(int opener, int bracketAt) {
    if (!gfm) return false;
    final openerNode = _stack.bracketNode[opener];
    if (_stack.bracketImage[opener] == 1) return false;
    final first = tree.next[openerNode];
    if (first == InlineTree.none || tree.kind[first] != InlineKind.text) {
      return false;
    }
    final firstStart = tree.start[first];
    final startsWithCaret =
        tree.literalOf(first) == null &&
        tree.end[first] > firstStart &&
        _text.codeUnitAt(firstStart) == Chars.caret &&
        firstStart == tree.end[openerNode];
    if (!startsWithCaret) return false;
    final hasMore =
        tree.end[first] - firstStart > 1 || tree.next[first] != InlineTree.none;
    if (!hasMore) return false;
    _pos = bracketAt + 1;
    final reference = tree.make(
      InlineKind.footnoteReference,
      firstStart + 1,
      bracketAt,
    );
    tree.insertBefore(openerNode, reference);
    _processEmphasis(_stack.bracketDelimiter[opener]);
    var cursor = tree.next[openerNode];
    while (cursor != InlineTree.none) {
      final following = tree.next[cursor];
      tree.unlink(cursor);
      cursor = following;
    }
    tree.unlink(openerNode);
    _stack.popBracket();
    return true;
  }

  /// Resolves emphasis and strikethrough among the delimiter runs above
  /// [bottom] (exclusive), the newest run when a bracket was pushed.
  void _processEmphasis(int bottom) {
    final stack = _stack;
    final bottomAt = switch (bottom == DelimiterStack.none) {
      true => -1,
      false => stack.position[bottom],
    };
    var closer = DelimiterStack.none;
    var candidate = stack.last;
    while (candidate != DelimiterStack.none &&
        stack.position[candidate] > bottomAt) {
      closer = candidate;
      candidate = stack.previous[candidate];
    }
    if (closer == DelimiterStack.none) return;
    // Per kind of closer, the position openers must be at or past: a closer
    // that found no opener leaves none below it for the next of its kind.
    final openersFloor = List<int>.filled(3 * 6, -1);
    int floorIndex(int char, int length, bool opens) {
      final charIndex = switch (char) {
        Chars.star => 0,
        Chars.underscore => 1,
        _ => 2,
      };
      final opensIndex = switch (opens) {
        true => 3,
        false => 0,
      };
      return charIndex * 6 + opensIndex + length % 3;
    }

    while (closer != DelimiterStack.none) {
      if (stack.canClose[closer] == 0) {
        closer = stack.next[closer];
        continue;
      }
      final char = stack.character[closer];
      final closerLength = stack.length[closer];
      final closerOpens = stack.canOpen[closer] == 1;
      final floor = openersFloor[floorIndex(char, closerLength, closerOpens)];
      var opener = stack.previous[closer];
      var found = false;
      while (opener != DelimiterStack.none &&
          stack.position[opener] > bottomAt &&
          stack.position[opener] >= floor) {
        final matches =
            stack.canOpen[opener] == 1 && stack.character[opener] == char;
        if (matches) {
          final oddMatch =
              (closerOpens || stack.canClose[opener] == 1) &&
              closerLength % 3 != 0 &&
              (stack.length[opener] + closerLength) % 3 == 0;
          if (!oddMatch) {
            found = true;
            break;
          }
        }
        opener = stack.previous[opener];
      }
      if (found) {
        closer = switch (char) {
          Chars.tilde => _insertStrikethrough(opener, closer),
          _ => _insertEmphasis(opener, closer),
        };
        continue;
      }
      final oldCloser = closer;
      openersFloor[floorIndex(char, closerLength, closerOpens)] =
          stack.position[oldCloser];
      closer = stack.next[oldCloser];
      if (!closerOpens) stack.remove(oldCloser);
    }
    while (stack.last != DelimiterStack.none &&
        stack.position[stack.last] > bottomAt) {
      stack.remove(stack.last);
    }
  }

  int _insertEmphasis(int opener, int closer) {
    final stack = _stack;
    final openerNode = stack.node[opener];
    final closerNode = stack.node[closer];
    final openerChars = tree.end[openerNode] - tree.start[openerNode];
    final closerChars = tree.end[closerNode] - tree.start[closerNode];
    final used = switch (openerChars >= 2 && closerChars >= 2) {
      true => 2,
      false => 1,
    };
    tree.end[openerNode] -= used;
    tree.start[closerNode] += used;
    var between = stack.previous[closer];
    while (between != DelimiterStack.none && between != opener) {
      final before = stack.previous[between];
      stack.remove(between);
      between = before;
    }
    final emphasis = tree.make(
      switch (used) {
        1 => InlineKind.emphasis,
        _ => InlineKind.strong,
      },
      tree.end[openerNode],
      tree.start[closerNode],
    );
    tree.adopt(emphasis, openerNode, closerNode);
    tree.insertAfter(openerNode, emphasis);
    if (openerChars - used == 0) {
      tree.unlink(openerNode);
      stack.remove(opener);
    }
    if (closerChars - used == 0) {
      tree.unlink(closerNode);
      final after = stack.next[closer];
      stack.remove(closer);
      return after;
    }
    return closer;
  }

  int _insertStrikethrough(int opener, int closer) {
    final stack = _stack;
    final openerNode = stack.node[opener];
    final closerNode = stack.node[closer];
    final after = stack.next[closer];
    final sameLength =
        tree.end[openerNode] - tree.start[openerNode] ==
        tree.end[closerNode] - tree.start[closerNode];
    if (sameLength) {
      final strike = tree.make(
        InlineKind.strikethrough,
        tree.start[openerNode],
        tree.end[closerNode],
      );
      tree.adopt(strike, openerNode, closerNode);
      tree.insertAfter(openerNode, strike);
      tree
        ..unlink(openerNode)
        ..unlink(closerNode);
    }
    var delimiter = closer;
    while (delimiter != DelimiterStack.none && delimiter != opener) {
      final before = stack.previous[delimiter];
      stack.remove(delimiter);
      delimiter = before;
    }
    stack.remove(opener);
    return after;
  }
}
