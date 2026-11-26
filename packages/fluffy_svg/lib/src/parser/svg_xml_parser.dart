import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_svg/src/parser/xml_entities.dart';

/// Parses a standalone SVG document, XML as Chrome reads a `.svg` file, into
/// a [DocumentArena]: the prolog and processing instructions are skipped,
/// the entities a DOCTYPE declares are expanded, CDATA is text, a tag
/// closes itself with `/>`, and the prefix bound to the SVG namespace is
/// dropped. Element and attribute names are lower-cased, as the HTML parser
/// writes the `<svg>` of a page, so one renderer reads both.
///
/// It is forgiving where XML is strict: an unclosed element is closed at
/// the end and a stray end tag is ignored. It stops at an element nested
/// deeper than [maxDepth], where Chrome's parser stops with an error.
final class SvgXmlParser {
  SvgXmlParser(this.arena);

  final DocumentArena arena;

  static const String svgNamespace = 'http://www.w3.org/2000/svg';

  /// The deepest an element may be nested, as in Chrome's XML parser.
  static const int maxDepth = 5000;

  late SourceText _source;

  /// The text [_source] holds, read directly: through the interface each
  /// character read was a call the compiler could not inline.
  late String _chars;
  late int _buffer;
  late int _length;
  var _stack = Int32List(32);
  var _depth = 0;

  /// Prefixes bound to the SVG namespace, by the depth that bound them.
  final List<(String, int)> _svgPrefixes = [];

  /// Default namespaces declared, whether each is SVG's, by the depth that
  /// declared them.
  final List<(bool, int)> _defaults = [];

  /// Parses [text] and returns the document node.
  int parse(String text) {
    final expanded = _wellFormed(XmlEntities.expand(text));
    _source = StringSourceText(expanded);
    _chars = expanded;
    _buffer = arena.registerSource(_source);
    _length = expanded.length;
    _depth = 0;
    _svgPrefixes.clear();
    _defaults.clear();
    final root = arena.openNode(tag: Atoms.document, buffer: _buffer);
    _push(root);
    var cursor = 0;
    var textStart = 0;
    while (cursor < _length) {
      final lessThan = _indexOf(_lt, cursor);
      if (lessThan < 0) break;
      _text(textStart, lessThan);
      cursor = _markup(lessThan);
      textStart = cursor;
    }
    _text(textStart, _length);
    while (_depth > 0) {
      _pop();
    }
    return root;
  }

  /// [text] with each half of a surrogate pair standing alone replaced by
  /// U+FFFD, as decoding bytes leaves it: the text engine takes no other.
  static String _wellFormed(String text) {
    // A text of Latin-1 characters alone holds no surrogate, which the
    // regular expression tells at once of a text stored a byte a
    // character, as most are: walking a flag's 280,000 characters took a
    // twentieth of parsing it.
    if (!_pastLatin1.hasMatch(text)) return text;
    final length = text.length;
    for (var index = 0; index < length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit < 0xD800 || unit > 0xDFFF) continue;
      final paired =
          unit < 0xDC00 &&
          index + 1 < length &&
          (text.codeUnitAt(index + 1) & 0xFC00) == 0xDC00;
      if (paired) {
        index++;
        continue;
      }
      return _replaceLoneHalves(text);
    }
    return text;
  }

  static final RegExp _pastLatin1 = RegExp(r'[^\x00-\xFF]');

  static String _replaceLoneHalves(String text) {
    final out = StringBuffer();
    final length = text.length;
    for (var index = 0; index < length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit < 0xD800 || unit > 0xDFFF) {
        out.writeCharCode(unit);
        continue;
      }
      final paired =
          unit < 0xDC00 &&
          index + 1 < length &&
          (text.codeUnitAt(index + 1) & 0xFC00) == 0xDC00;
      if (!paired) {
        out.writeCharCode(0xFFFD);
        continue;
      }
      out
        ..writeCharCode(unit)
        ..writeCharCode(text.codeUnitAt(index + 1));
      index++;
    }
    return out.toString();
  }

  static const int _lt = 0x3C;
  static const int _gt = 0x3E;
  static const int _slash = 0x2F;
  static const int _bang = 0x21;
  static const int _question = 0x3F;
  static const int _equals = 0x3D;
  static const int _colon = 0x3A;
  static const int _doubleQuote = 0x22;
  static const int _singleQuote = 0x27;

  void _push(int node) {
    if (_depth == _stack.length) {
      _stack = Int32List(_depth * 2)..setRange(0, _depth, _stack);
    }
    _stack[_depth++] = node;
  }

  void _pop() {
    final node = _stack[--_depth];
    arena.closeNode(node);
    while (_svgPrefixes.isNotEmpty && _svgPrefixes.last.$2 > _depth) {
      _svgPrefixes.removeLast();
    }
    while (_defaults.isNotEmpty && _defaults.last.$2 > _depth) {
      _defaults.removeLast();
    }
  }

  int get _parent => _stack[_depth - 1];

  int _indexOf(int unit, int from) {
    for (var index = from; index < _length; index++) {
      if (_chars.codeUnitAt(index) == unit) return index;
    }
    return -1;
  }

  int _indexOfText(String text, int from) {
    final first = text.codeUnitAt(0);
    for (var index = from; index + text.length <= _length; index++) {
      if (_chars.codeUnitAt(index) != first) continue;
      if (_startsWith(text, index)) return index;
    }
    return -1;
  }

  bool _startsWith(String text, int at) {
    if (at + text.length > _length) return false;
    for (var offset = 0; offset < text.length; offset++) {
      if (_chars.codeUnitAt(at + offset) != text.codeUnitAt(offset)) {
        return false;
      }
    }
    return true;
  }

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit == 0x0A || unit == 0x09 || unit == 0x0D;

  int _skipSpace(int from) {
    var cursor = from;
    while (cursor < _length && _isSpace(_chars.codeUnitAt(cursor))) {
      cursor++;
    }
    return cursor;
  }

  void _text(int start, int end) {
    if (end <= start || _depth <= 1) return;
    arena.addLeaf(
      tag: Atoms.text,
      parent: _parent,
      buffer: _buffer,
      start: start,
      length: end - start,
    );
  }

  /// Reads the markup at [lessThan] and returns where the text after it
  /// starts.
  int _markup(int lessThan) {
    final next = lessThan + 1;
    if (next >= _length) return _length;
    final unit = _chars.codeUnitAt(next);
    if (unit == _question) return _skipPast('?>', next);
    if (unit == _bang) return _declaration(lessThan);
    if (unit == _slash) return _endTag(next + 1);
    return _startTag(next);
  }

  int _skipPast(String end, int from) {
    final at = _indexOfText(end, from);
    if (at < 0) return _length;
    return at + end.length;
  }

  int _declaration(int lessThan) {
    if (_startsWith('<!--', lessThan)) {
      final start = lessThan + 4;
      final end = _indexOfText('-->', start);
      final stop = switch (end < 0) {
        true => _length,
        false => end,
      };
      arena.addLeaf(
        tag: Atoms.comment,
        parent: _parent,
        buffer: _buffer,
        start: start,
        length: stop - start,
      );
      return switch (end < 0) {
        true => _length,
        false => end + 3,
      };
    }
    if (_startsWith('<![CDATA[', lessThan)) {
      final start = lessThan + 9;
      final end = _indexOfText(']]>', start);
      final stop = switch (end < 0) {
        true => _length,
        false => end,
      };
      if (stop > start && _depth > 1) {
        final leaf = arena.addLeaf(
          tag: Atoms.text,
          parent: _parent,
          buffer: _buffer,
          start: start,
          length: stop - start,
        );
        // Entities are not read inside CDATA; the span would decode them.
        final raw = _source.slice(start, stop);
        if (raw.contains('&')) arena.textOverrides[leaf] = raw;
      }
      return switch (end < 0) {
        true => _length,
        false => end + 3,
      };
    }
    // A DOCTYPE, its internal subset already read for entities.
    var cursor = lessThan + 2;
    var bracket = 0;
    while (cursor < _length) {
      final unit = _chars.codeUnitAt(cursor);
      if (unit == 0x5B) bracket++;
      if (unit == 0x5D) bracket--;
      if (unit == _gt && bracket <= 0) return cursor + 1;
      if (unit == _doubleQuote || unit == _singleQuote) {
        final close = _indexOf(unit, cursor + 1);
        if (close < 0) return _length;
        cursor = close;
      }
      cursor++;
    }
    return _length;
  }

  (int, int) _nameAt(int from) {
    var cursor = from;
    while (cursor < _length) {
      final unit = _chars.codeUnitAt(cursor);
      if (_isSpace(unit) || unit == _gt || unit == _slash || unit == _equals) {
        break;
      }
      cursor++;
    }
    return (from, cursor);
  }

  /// The atom of the element name in `[start, end)`, without a prefix bound
  /// to the SVG namespace.
  int _elementName(int start, int end) {
    for (var index = start; index < end; index++) {
      if (_chars.codeUnitAt(index) != _colon) continue;
      final prefix = _source.slice(start, index).toLowerCase();
      final isSvg = _svgPrefixes.any((bound) => bound.$1 == prefix);
      if (isSvg) {
        return arena.atoms.internSliceLower(_source, index + 1, end);
      }
      break;
    }
    // An element of another namespace declared as the default is no SVG
    // element, whatever its name: it is named so nothing draws it.
    final foreign = _defaults.isNotEmpty && !_defaults.last.$1;
    if (foreign) {
      final name = _source.slice(start, end).toLowerCase();
      return arena.atoms.intern('foreign:$name');
    }
    return arena.atoms.internSliceLower(_source, start, end);
  }

  int _startTag(int from) {
    final (nameStart, nameEnd) = _nameAt(from);
    if (nameEnd == nameStart) return from;
    if (_depth > maxDepth) return _length;
    final node = arena.openNode(
      tag: Atoms.none,
      parent: _parent,
      buffer: _buffer,
      start: from - 1,
    );
    _push(node);
    var cursor = nameEnd;
    var selfClosing = false;
    while (cursor < _length) {
      cursor = _skipSpace(cursor);
      if (cursor >= _length) break;
      final unit = _chars.codeUnitAt(cursor);
      if (unit == _gt) {
        cursor++;
        break;
      }
      if (unit == _slash) {
        selfClosing = true;
        cursor++;
        continue;
      }
      cursor = _attribute(node, cursor);
    }
    arena.tagAtom[node] = _elementName(nameStart, nameEnd);
    arena.sourceLength[node] = cursor - (from - 1);
    if (selfClosing) _pop();
    return cursor;
  }

  int _attribute(int node, int from) {
    final (nameStart, nameEnd) = _nameAt(from);
    if (nameEnd == nameStart) return from + 1;
    final name = arena.atoms.internSliceLower(_source, nameStart, nameEnd);
    var cursor = _skipSpace(nameEnd);
    if (cursor >= _length || _chars.codeUnitAt(cursor) != _equals) {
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
    final quote = _chars.codeUnitAt(cursor);
    final quoted = quote == _doubleQuote || quote == _singleQuote;
    final valueStart = switch (quoted) {
      true => cursor + 1,
      false => cursor,
    };
    var valueEnd = valueStart;
    while (valueEnd < _length) {
      final unit = _chars.codeUnitAt(valueEnd);
      if (quoted && unit == quote) break;
      if (!quoted && (_isSpace(unit) || unit == _gt)) break;
      valueEnd++;
    }
    arena.addAttribute(
      node,
      name: name,
      buffer: _buffer,
      start: valueStart,
      length: valueEnd - valueStart,
    );
    _noteNamespace(name, valueStart, valueEnd);
    return switch (quoted && valueEnd < _length) {
      true => valueEnd + 1,
      false => valueEnd,
    };
  }

  void _noteNamespace(int name, int valueStart, int valueEnd) {
    final attribute = arena.atoms.resolve(name);
    if (attribute == 'xmlns') {
      final value = _source.slice(valueStart, valueEnd).trim();
      _defaults.add((value == svgNamespace, _depth));
      return;
    }
    if (!attribute.startsWith('xmlns:')) return;
    if (_source.slice(valueStart, valueEnd).trim() != svgNamespace) return;
    // Prefixes keep their case in names; the attribute name was lowered.
    _svgPrefixes.add((attribute.substring(6), _depth));
  }

  int _endTag(int from) {
    final (nameStart, nameEnd) = _nameAt(from);
    final after = _indexOf(_gt, nameEnd);
    final tag = _elementName(nameStart, nameEnd);
    for (var level = _depth - 1; level > 0; level--) {
      if (arena.tagAtom[_stack[level]] != tag) continue;
      while (_depth > level) {
        _pop();
      }
      break;
    }
    return switch (after < 0) {
      true => _length,
      false => after + 1,
    };
  }
}
