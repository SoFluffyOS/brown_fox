import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/declaration_parser.dart';
import 'package:fluffy_css/src/parsing/media.dart';
import 'package:fluffy_css/src/parsing/stylesheet.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Parses CSS text. Invalid rules and declarations are skipped, as a
/// browser does, so one typo never loses the rest of a sheet.
final class StyleSheetParser {
  StyleSheetParser(this.atoms)
    : _declarations = DeclarationParser(atoms),
      _selectors = SelectorParser(atoms);

  final AtomTable atoms;
  final DeclarationParser _declarations;
  final SelectorParser _selectors;

  late String _text;
  var _index = 0;
  var _order = 0;
  var _rules = <StyleRule>[];
  var _imports = <String>[];
  var _importMedia = <String>[];
  var _fontFaces = <FontFaceRule>[];
  var _keyframes = <String, List<Keyframe>>{};
  var _hasSibling = false;
  var _hasRelational = false;
  var _stateMask = 0;

  /// Parses [css]; rule order starts at [firstOrder] so several sheets of
  /// one origin keep a global source order.
  StyleSheet parse(String css, {int firstOrder = 0}) {
    _text = css;
    _index = 0;
    _order = firstOrder;
    _rules = [];
    _imports = [];
    _importMedia = [];
    _fontFaces = [];
    _keyframes = {};
    _hasSibling = false;
    _hasRelational = false;
    _stateMask = 0;
    _rulesUntil(const [], endOfBlock: false);
    return StyleSheet(
      rules: _rules,
      imports: _imports,
      importMedia: _importMedia,
      hasSiblingCombinators: _hasSibling,
      hasRelational: _hasRelational,
      stateMask: _stateMask,
      fontFaces: _fontFaces,
      keyframes: _keyframes,
    );
  }

  /// Parses a `style` attribute value into declarations.
  DeclarationBlock parseInline(String text) =>
      DeclarationBlock(_declarationList(text));

  void _rulesUntil(List<MediaCondition> media, {required bool endOfBlock}) {
    while (true) {
      _skipTrivia();
      if (_index >= _text.length) return;
      final char = _text[_index];
      if (char == '}') {
        _index++;
        if (endOfBlock) return;
        continue;
      }
      if (char == '@') {
        _atRule(media);
        continue;
      }
      _qualifiedRule(media);
    }
  }

  void _atRule(List<MediaCondition> media) {
    final nameStart = _index + 1;
    var cursor = nameStart;
    while (cursor < _text.length && _isNameChar(_text.codeUnitAt(cursor))) {
      cursor++;
    }
    final name = _text.substring(nameStart, cursor).toLowerCase();
    _index = cursor;
    final preludeEnd = _findPreludeEnd();
    final prelude = _text.substring(_index, preludeEnd).trim();
    final terminator = switch (preludeEnd < _text.length) {
      true => _text[preludeEnd],
      false => ';',
    };
    _index = switch (preludeEnd < _text.length) {
      true => preludeEnd + 1,
      false => _text.length,
    };
    if (terminator == ';') {
      if (name == 'import') _recordImport(prelude);
      return;
    }
    switch (name) {
      case 'media':
        _rulesUntil([
          ...media,
          MediaCondition.parse(prelude),
        ], endOfBlock: true);
      case 'supports' || 'layer' || 'document' || 'scope':
        _rulesUntil(media, endOfBlock: true);
      case 'keyframes' || '-webkit-keyframes':
        final bodyStart = _index;
        _skipBlock();
        final bodyEnd = switch (_index > bodyStart &&
            _text[_index - 1] == '}') {
          true => _index - 1,
          false => _index,
        };
        _recordKeyframes(prelude, _text.substring(bodyStart, bodyEnd));
      case 'font-face':
        final bodyStart = _index;
        _skipBlock();
        final bodyEnd = switch (_index > bodyStart &&
            _text[_index - 1] == '}') {
          true => _index - 1,
          false => _index,
        };
        _recordFontFace(_text.substring(bodyStart, bodyEnd));
      default:
        _skipBlock();
    }
  }

  void _recordKeyframes(String name, String body) {
    final cleaned = name.trim().replaceAll('"', '').replaceAll("'", '');
    if (cleaned.isEmpty) return;
    final frames = <Keyframe>[];
    var cursor = 0;
    while (cursor < body.length) {
      final open = body.indexOf('{', cursor);
      if (open < 0) break;
      var depth = 1;
      var close = open + 1;
      while (close < body.length && depth > 0) {
        if (body[close] == '{') depth++;
        if (body[close] == '}') depth--;
        close++;
      }
      final selectors = body.substring(cursor, open).trim().toLowerCase();
      final declarations = _declarationList(
        body.substring(open + 1, close - 1),
      );
      for (final part in selectors.split(',')) {
        final stop = part.trim();
        final offset = switch (stop) {
          'from' => 0.0,
          'to' => 1.0,
          _ when stop.endsWith('%') =>
            (double.tryParse(stop.substring(0, stop.length - 1)) ?? -1) / 100,
          _ => -1.0,
        };
        if (offset < 0 || offset > 1) continue;
        frames.add(Keyframe(offset, declarations));
      }
      cursor = close;
    }
    if (frames.isEmpty) return;
    frames.sort((a, b) => a.offset.compareTo(b.offset));
    _keyframes[cleaned] = frames;
  }

  void _recordFontFace(String body) {
    String? family;
    var weight = 400.0;
    var italic = false;
    final sources = <FontSource>[];
    for (final part in _splitDeclarations(body)) {
      final colon = part.indexOf(':');
      if (colon < 0) continue;
      final name = part.substring(0, colon).trim().toLowerCase();
      final value = part.substring(colon + 1).trim();
      switch (name) {
        case 'font-family':
          family = value.replaceAll('"', '').replaceAll("'", '').trim();
        case 'font-weight':
          final lower = value.toLowerCase();
          weight = switch (lower) {
            'bold' => 700,
            'normal' => 400,
            _ => double.tryParse(lower.split(RegExp(r'\s+')).first) ?? 400,
          };
        case 'font-style':
          italic =
              value.toLowerCase().startsWith('italic') ||
              value.toLowerCase().startsWith('oblique');
        case 'src':
          for (final match in RegExp(
            r'''url\(\s*["']?([^"')]+)["']?\s*\)(?:\s*format\(\s*["']?([^"')]+)["']?\s*\))?''',
            caseSensitive: false,
          ).allMatches(value)) {
            sources.add(
              FontSource(
                (match.group(1) ?? '').trim(),
                (match.group(2) ?? '').trim().toLowerCase(),
              ),
            );
          }
      }
    }
    final name = family;
    if (name == null || name.isEmpty || sources.isEmpty) return;
    _fontFaces.add(
      FontFaceRule(
        family: name,
        sources: sources,
        weight: weight,
        italic: italic,
      ),
    );
  }

  void _recordImport(String prelude) {
    final match = RegExp(
      r'''^(?:url\(\s*["']?([^"')]+)["']?\s*\)|["']([^"']+)["'])''',
    ).firstMatch(prelude);
    if (match == null) return;
    final url = match.group(1) ?? match.group(2);
    if (url == null) return;
    _imports.add(url);
    _importMedia.add(prelude.substring(match.end).trim());
  }

  void _qualifiedRule(List<MediaCondition> media) {
    final preludeEnd = _findPreludeEnd();
    if (preludeEnd >= _text.length || _text[preludeEnd] == ';') {
      _index = switch (preludeEnd < _text.length) {
        true => preludeEnd + 1,
        false => _text.length,
      };
      return;
    }
    final prelude = _text.substring(_index, preludeEnd);
    _index = preludeEnd + 1;
    final bodyStart = _index;
    _skipBlock();
    final bodyEnd = switch (_index > bodyStart && _text[_index - 1] == '}') {
      true => _index - 1,
      false => _index,
    };
    final selectors = _selectors.parseList(prelude);
    if (selectors.isEmpty) return;
    final block = DeclarationBlock(
      _declarationList(_text.substring(bodyStart, bodyEnd)),
    );
    for (final selector in selectors) {
      if (selector.usesSiblingCombinator) _hasSibling = true;
      if (selector.usesHas) _hasRelational = true;
      _stateMask |= selector.stateMask;
      _rules.add(
        StyleRule(
          selector: selector,
          block: block,
          order: _order++,
          media: media,
        ),
      );
    }
  }

  List<Declaration> _declarationList(String body) {
    final result = <Declaration>[];
    for (final part in _splitDeclarations(body)) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      final name = part.substring(0, colon).trim();
      var value = part.substring(colon + 1).trim();
      var important = false;
      final bang = value.lastIndexOf('!');
      if (bang >= 0 &&
          value.substring(bang + 1).trim().toLowerCase() == 'important') {
        important = true;
        value = value.substring(0, bang).trim();
      }
      if (name.isEmpty) continue;
      if (name.startsWith('--')) {
        // An empty value is valid for a custom property: it substitutes as
        // nothing, which the `--toggle: ;` trick relies on.
        result.add(Declaration.custom(name, value, important: important));
        continue;
      }
      if (value.isEmpty) continue;
      if (value.contains('var(')) {
        result.add(
          Declaration.deferred(name.toLowerCase(), value, important: important),
        );
        continue;
      }
      final expanded = _declarations.expand(name, value);
      if (expanded == null) continue;
      for (final longhand in expanded) {
        result.add(
          Declaration.longhand(
            longhand.prop,
            longhand.value,
            important: important,
          ),
        );
      }
    }
    return result;
  }

  /// Expands a deferred declaration once its `var()` references are
  /// substituted.
  List<LonghandValue>? expandResolved(String name, String value) =>
      _declarations.expand(name, value);

  static List<String> _splitDeclarations(String body) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    String? quote;
    for (var index = 0; index < body.length; index++) {
      final char = body[index];
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '(' || '{' || '[':
          depth++;
        case ')' || '}' || ']':
          depth--;
        case ';':
          if (depth != 0) continue;
          parts.add(body.substring(start, index));
          start = index + 1;
      }
    }
    parts.add(body.substring(start));
    return [for (final part in parts) _stripComments(part)];
  }

  static String _stripComments(String text) {
    if (!text.contains('/*')) return text;
    return text.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  }

  int _findPreludeEnd() {
    var depth = 0;
    String? quote;
    for (var index = _index; index < _text.length; index++) {
      final char = _text[index];
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '(' || '[':
          depth++;
        case ')' || ']':
          depth--;
        case '/':
          if (index + 1 < _text.length && _text[index + 1] == '*') {
            final close = _text.indexOf('*/', index + 2);
            if (close < 0) return _text.length;
            index = close + 1;
          }
        case '{' || ';':
          if (depth <= 0) return index;
      }
    }
    return _text.length;
  }

  void _skipBlock() {
    var depth = 1;
    String? quote;
    while (_index < _text.length) {
      final char = _text[_index];
      _index++;
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '/':
          if (_index < _text.length && _text[_index] == '*') {
            final close = _text.indexOf('*/', _index + 1);
            _index = switch (close < 0) {
              true => _text.length,
              false => close + 2,
            };
          }
        case '{':
          depth++;
        case '}':
          depth--;
          if (depth == 0) return;
      }
    }
  }

  void _skipTrivia() {
    while (_index < _text.length) {
      final unit = _text.codeUnitAt(_index);
      if (unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C) {
        _index++;
        continue;
      }
      if (unit == 0x2F &&
          _index + 1 < _text.length &&
          _text[_index + 1] == '*') {
        final close = _text.indexOf('*/', _index + 2);
        _index = switch (close < 0) {
          true => _text.length,
          false => close + 2,
        };
        continue;
      }
      if (unit == 0x3C && _text.startsWith('<!--', _index)) {
        _index += 4;
        continue;
      }
      if (unit == 0x2D && _text.startsWith('-->', _index)) {
        _index += 3;
        continue;
      }
      return;
    }
  }

  static bool _isNameChar(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x2D ||
      unit == 0x5F;
}
