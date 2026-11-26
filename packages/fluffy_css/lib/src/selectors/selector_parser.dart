import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/selectors/selector.dart';

/// Parses selector lists. Selectors using unsupported features, such as
/// pseudo-elements or `:has()`, are dropped; the rest of the list is kept.
/// A CSS identifier, which names a custom state.
final RegExp _identifier = RegExp(
  r'^(?:--|-?[a-zA-Z_\u0080-\uffff])[a-zA-Z0-9_\u0080-\uffff-]*$',
);

/// Parses selector text into [ComplexSelector]s, interning names in [atoms].
final class SelectorParser {
  SelectorParser(this.atoms);

  /// The atom table names are interned in.
  final AtomTable atoms;

  /// The valid selectors of the comma-separated list [text].
  List<ComplexSelector> parseList(String text) {
    final result = <ComplexSelector>[];
    for (final part in _splitTopLevel(text)) {
      final parsed = _Cursor(this, part.trim()).complex();
      if (parsed != null) result.add(parsed);
    }
    return result;
  }

  /// The comma-separated parts of a selector list, ignoring commas inside
  /// parentheses and brackets.
  static List<String> splitList(String text) => _splitTopLevel(text);

  static List<String> _splitTopLevel(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case r'\':
          index++;
        case '(' || '[':
          depth++;
        case ')' || ']':
          depth--;
        case ',':
          if (depth != 0) continue;
          parts.add(text.substring(start, index));
          start = index + 1;
      }
    }
    parts.add(text.substring(start));
    return parts;
  }
}

final class _Cursor {
  _Cursor(this._parser, this._text);

  final SelectorParser _parser;
  final String _text;
  var _index = 0;
  var _specificityIds = 0;
  var _specificityClasses = 0;
  var _specificityTags = 0;
  var _pseudoElement = 0;
  List<ComplexSelector> _slotted = const [];
  var _partNames = const <String>[];
  final List<PseudoSelector> _partPseudos = [];

  ComplexSelector? complex() {
    if (_text.isEmpty) return null;
    final compounds = <CompoundSelector>[];
    final combinators = <Combinator>[];
    while (true) {
      final compound = _compound();
      if (compound == null) return null;
      compounds.add(compound);
      final sawSpace = _skipSpace();
      if (_index >= _text.length) break;
      final combinator = _combinator(sawSpace);
      if (combinator == null) return null;
      combinators.add(combinator);
      _skipSpace();
      if (_index >= _text.length) return null;
    }
    return ComplexSelector(
      compounds: compounds,
      combinators: combinators,
      specificity: _pack(),
      ancestorSlots: ComplexSelector.ancestorSlotsOf(compounds, combinators),
      pseudoElement: _pseudoElement,
      slotted: _slotted,
      partNames: _partNames,
      partPseudos: _partPseudos,
    );
  }

  int _pack() =>
      (_specificityIds.clamp(0, 1023) << 20) |
      (_specificityClasses.clamp(0, 1023) << 10) |
      _specificityTags.clamp(0, 1023);

  bool _skipSpace() {
    var skipped = false;
    while (_index < _text.length && _isSpace(_text.codeUnitAt(_index))) {
      _index++;
      skipped = true;
    }
    return skipped;
  }

  Combinator? _combinator(bool sawSpace) {
    final char = _text[_index];
    switch (char) {
      case '>':
        _index++;
        return Combinator.child;
      case '+':
        _index++;
        return Combinator.adjacent;
      case '~':
        _index++;
        return Combinator.sibling;
    }
    if (sawSpace) return Combinator.descendant;
    return null;
  }

  CompoundSelector? _compound() {
    var tag = -1;
    var id = 0;
    final classes = <int>[];
    final attributes = <AttributeSelector>[];
    final pseudos = <PseudoSelector>[];
    var consumed = false;
    while (_index < _text.length) {
      final char = _text[_index];
      if (char == '*') {
        _index++;
        consumed = true;
        continue;
      }
      if (char == '#') {
        _index++;
        final name = _ident();
        if (name.isEmpty) return null;
        id = _parser.atoms.intern(name);
        _specificityIds++;
        consumed = true;
        continue;
      }
      if (char == '.') {
        _index++;
        final name = _ident();
        if (name.isEmpty) return null;
        classes.add(_parser.atoms.intern(name));
        _specificityClasses++;
        consumed = true;
        continue;
      }
      if (char == '[') {
        final attribute = _attribute();
        if (attribute == null) return null;
        attributes.add(attribute);
        _specificityClasses++;
        consumed = true;
        continue;
      }
      if (char == ':') {
        final element = _pseudoElementAt();
        if (element < 0) return null;
        if (element > 0) {
          _pseudoElement = element;
          _specificityTags++;
          consumed = true;
          continue;
        }
        final pseudo = _pseudo();
        if (pseudo == null) return null;
        switch (_pseudoElement == PseudoElement.part) {
          case true:
            _partPseudos.add(pseudo);
          case false:
            pseudos.add(pseudo);
        }
        consumed = true;
        continue;
      }
      if (_isIdentStart(char.codeUnitAt(0))) {
        if (consumed) return null;
        final name = _ident();
        tag = _parser.atoms.internLower(name);
        _specificityTags++;
        consumed = true;
        continue;
      }
      break;
    }
    if (!consumed) return null;
    return CompoundSelector(
      tag: tag,
      id: id,
      classes: classes,
      attributes: attributes,
      pseudos: pseudos,
    );
  }

  String _ident() {
    final buffer = StringBuffer();
    while (_index < _text.length) {
      final unit = _text.codeUnitAt(_index);
      if (unit == 0x5C && _index + 1 < _text.length) {
        _index = _escape(buffer, _index + 1);
        continue;
      }
      if (!_isIdentChar(unit)) break;
      buffer.writeCharCode(unit);
      _index++;
    }
    return buffer.toString();
  }

  /// Writes the character an escape names, reading from just after its
  /// backslash at [start], and returns where the name goes on. Up to six hex
  /// digits, and one white space after them, name a code point (Tailwind
  /// writes a comma as `\2c `); any other character stands for itself.
  int _escape(StringBuffer buffer, int start) {
    var end = start;
    var codePoint = 0;
    while (end < _text.length && end - start < 6) {
      final digit = _hexValue(_text.codeUnitAt(end));
      if (digit < 0) break;
      codePoint = codePoint * 16 + digit;
      end++;
    }
    if (end == start) {
      buffer.write(_text[start]);
      return start + 1;
    }
    if (end < _text.length && _isSpace(_text.codeUnitAt(end))) {
      final crlf =
          _text.codeUnitAt(end) == 0x0D &&
          end + 1 < _text.length &&
          _text.codeUnitAt(end + 1) == 0x0A;
      end += switch (crlf) {
        true => 2,
        false => 1,
      };
    }
    final outOfRange =
        codePoint == 0 ||
        (codePoint >= 0xD800 && codePoint <= 0xDFFF) ||
        codePoint > 0x10FFFF;
    buffer.writeCharCode(switch (outOfRange) {
      true => 0xFFFD,
      false => codePoint,
    });
    return end;
  }

  static int _hexValue(int unit) {
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30;
    if (unit >= 0x41 && unit <= 0x46) return unit - 0x41 + 10;
    if (unit >= 0x61 && unit <= 0x66) return unit - 0x61 + 10;
    return -1;
  }

  AttributeSelector? _attribute() {
    final close = _text.indexOf(']', _index);
    if (close < 0) return null;
    final inner = _text.substring(_index + 1, close).trim();
    _index = close + 1;
    final match = RegExp(
      r'^([A-Za-z_\-][\w\-:.]*)\s*(?:([~|^$*]?=)\s*(?:"([^"]*)"|'
      "'([^']*)'"
      r'|([^\s\]]+))\s*([iIsS])?)?$',
    ).firstMatch(inner);
    if (match == null) return null;
    final name = _parser.atoms.internLower(match.group(1) ?? '');
    final operatorText = match.group(2);
    if (operatorText == null) {
      return AttributeSelector(name: name, operator: AttributeOperator.exists);
    }
    final value = match.group(3) ?? match.group(4) ?? match.group(5) ?? '';
    final flag = (match.group(6) ?? '').toLowerCase();
    return AttributeSelector(
      name: name,
      operator: switch (operatorText) {
        '=' => AttributeOperator.equals,
        '~=' => AttributeOperator.includes,
        '|=' => AttributeOperator.dashMatch,
        '^=' => AttributeOperator.prefix,
        r'$=' => AttributeOperator.suffix,
        _ => AttributeOperator.substring,
      },
      value: value,
      ignoreCase: flag == 'i',
    );
  }

  /// Reads `::before`, `::after` or their one-colon forms at the cursor and
  /// returns the kind; `0` when it is not a pseudo-element, `-1` when it is
  /// one the engine does not draw.
  int _pseudoElementAt() {
    var cursor = _index + 1;
    final doubled = cursor < _text.length && _text[cursor] == ':';
    if (doubled) cursor++;
    var end = cursor;
    while (end < _text.length && _isIdentChar(_text.codeUnitAt(end))) {
      end++;
    }
    final name = _text.substring(cursor, end).toLowerCase();
    switch (name) {
      case 'before' || 'after':
        _index = end;
        return switch (name) {
          'before' => PseudoElement.before,
          _ => PseudoElement.after,
        };
      case 'marker' when doubled:
        _index = end;
        return PseudoElement.marker;
      case 'backdrop' when doubled:
        _index = end;
        return PseudoElement.backdrop;
      case 'placeholder' || '-webkit-input-placeholder' when doubled:
        _index = end;
        return PseudoElement.placeholder;
      case 'selection' when doubled:
        _index = end;
        return PseudoElement.selection;
      case '-webkit-slider-runnable-track' when doubled:
        _index = end;
        return PseudoElement.sliderTrack;
      case '-webkit-slider-thumb' when doubled:
        _index = end;
        return PseudoElement.sliderThumb;
      case 'first-letter':
        _index = end;
        return PseudoElement.firstLetter;
      case 'first-line':
        _index = end;
        return PseudoElement.firstLine;
      case 'slotted':
        if (end >= _text.length || _text[end] != '(') return -1;
        final close = _matchingParen(end);
        if (close < 0) return -1;
        final nested = _parser.parseList(_text.substring(end + 1, close));
        if (nested.isEmpty) return -1;
        _slotted = nested;
        var strongest = 0;
        for (final selector in nested) {
          if (selector.specificity > strongest) {
            strongest = selector.specificity;
          }
        }
        _specificityIds += strongest >> 20;
        _specificityClasses += (strongest >> 10) & 1023;
        _specificityTags += strongest & 1023;
        _index = close + 1;
        return PseudoElement.slotted;
      case 'part':
        if (end >= _text.length || _text[end] != '(') return -1;
        final close = _matchingParen(end);
        if (close < 0) return -1;
        final names = _text
            .substring(end + 1, close)
            .split(RegExp(r'\s+'))
            .where((word) => word.isNotEmpty)
            .toList();
        if (names.isEmpty) return -1;
        _partNames = names;
        _index = close + 1;
        return PseudoElement.part;
    }
    if (doubled) return -1;
    return 0;
  }

  PseudoSelector? _pseudo() {
    _index++;
    if (_index < _text.length && _text[_index] == ':') return null;
    final name = _ident().toLowerCase();
    String? argument;
    if (_index < _text.length && _text[_index] == '(') {
      final close = _matchingParen(_index);
      if (close < 0) return null;
      argument = _text.substring(_index + 1, close);
      _index = close + 1;
    }
    _specificityClasses++;
    switch (name) {
      case 'hover':
        return const PseudoSelector(PseudoKind.hover);
      case 'active':
        return const PseudoSelector(PseudoKind.active);
      case 'focus':
        return const PseudoSelector(PseudoKind.focus);
      case 'focus-within':
        return const PseudoSelector(PseudoKind.focusWithin);
      case 'focus-visible':
        return const PseudoSelector(PseudoKind.focusVisible);
      case 'fullscreen' || '-webkit-full-screen':
        return const PseudoSelector(PseudoKind.fullscreen);
      case 'modal':
        return const PseudoSelector(PseudoKind.modal);
      case 'active-view-transition' when argument == null:
        return const PseudoSelector(PseudoKind.activeViewTransition);
      case 'popover-open':
        return const PseudoSelector(PseudoKind.popoverOpen);
      case 'open' when argument == null:
        return const PseudoSelector(PseudoKind.open);
      case 'valid':
        return const PseudoSelector(PseudoKind.valid);
      case 'invalid':
        return const PseudoSelector(PseudoKind.invalid);
      case 'in-range':
        return const PseudoSelector(PseudoKind.inRange);
      case 'out-of-range':
        return const PseudoSelector(PseudoKind.outOfRange);
      case 'default':
        return const PseudoSelector(PseudoKind.defaultState);
      case 'indeterminate':
        return const PseudoSelector(PseudoKind.indeterminate);
      case 'user-valid':
        return const PseudoSelector(PseudoKind.userValid);
      case 'user-invalid':
        return const PseudoSelector(PseudoKind.userInvalid);
      case 'first-child':
        return const PseudoSelector(PseudoKind.firstChild);
      case 'last-child':
        return const PseudoSelector(PseudoKind.lastChild);
      case 'only-child':
        return const PseudoSelector(PseudoKind.onlyChild);
      case 'first-of-type':
        return const PseudoSelector(PseudoKind.firstOfType);
      case 'last-of-type':
        return const PseudoSelector(PseudoKind.lastOfType);
      case 'only-of-type':
        return const PseudoSelector(PseudoKind.onlyOfType);
      case 'root':
        return const PseudoSelector(PseudoKind.root);
      case 'empty':
        return const PseudoSelector(PseudoKind.empty);
      case 'disabled':
        return const PseudoSelector(PseudoKind.disabled);
      case 'enabled':
        return const PseudoSelector(PseudoKind.enabled);
      case 'checked':
        return const PseudoSelector(PseudoKind.checked);
      case 'link' || 'any-link':
        return const PseudoSelector(PseudoKind.link);
      case 'scope':
        return const PseudoSelector(PseudoKind.scope);
      case 'read-only':
        return const PseudoSelector(PseudoKind.readOnly);
      case 'read-write':
        return const PseudoSelector(PseudoKind.readWrite);
      case 'required':
        return const PseudoSelector(PseudoKind.required);
      case 'optional':
        return const PseudoSelector(PseudoKind.optional);
      case 'placeholder-shown':
        return const PseudoSelector(PseudoKind.placeholderShown);
      case 'defined':
        return const PseudoSelector(PseudoKind.defined);
      case 'lang':
        if (argument == null) return null;
        final ranges = [
          for (final part in argument.split(','))
            part.trim().replaceAll(RegExp('^["\']|["\']\$'), '').toLowerCase(),
        ];
        if (ranges.any((range) => range.isEmpty)) return null;
        return PseudoSelector(PseudoKind.lang, languages: ranges);
      case 'dir':
        final value = argument?.trim().toLowerCase();
        if (value == null || (value != 'ltr' && value != 'rtl')) return null;
        return PseudoSelector(PseudoKind.dir, languages: [value]);
      case 'state':
        final value = argument?.trim();
        if (value == null || !_identifier.hasMatch(value)) return null;
        return PseudoSelector(PseudoKind.state, name: value);
      case 'host' || 'host-context':
        final kind = switch (name) {
          'host' => PseudoKind.host,
          _ => PseudoKind.hostContext,
        };
        if (argument == null) {
          if (kind == PseudoKind.hostContext) return null;
          return const PseudoSelector(PseudoKind.host);
        }
        final nested = _parser.parseList(argument);
        if (nested.isEmpty) return null;
        var strongest = 0;
        for (final selector in nested) {
          if (selector.specificity > strongest) {
            strongest = selector.specificity;
          }
        }
        _specificityIds += strongest >> 20;
        _specificityClasses += (strongest >> 10) & 1023;
        _specificityTags += strongest & 1023;
        return PseudoSelector(kind, arguments: nested);
      case 'visited' ||
          'target' ||
          'target-within' ||
          'picture-in-picture' ||
          'autofill' ||
          'paused' ||
          'playing' ||
          'current' ||
          'past' ||
          'future':
        return const PseudoSelector(PseudoKind.never);
      case 'has':
        if (argument == null) return null;
        return _relational(argument);
      case 'nth-child' ||
          'nth-last-child' ||
          'nth-of-type' ||
          'nth-last-of-type':
        if (argument == null) return null;
        final step = _nth(argument);
        if (step == null) return null;
        return PseudoSelector(
          switch (name) {
            'nth-child' => PseudoKind.nthChild,
            'nth-last-child' => PseudoKind.nthLastChild,
            'nth-of-type' => PseudoKind.nthOfType,
            _ => PseudoKind.nthLastOfType,
          },
          stepA: step.$1,
          offsetB: step.$2,
        );
      case 'not' || 'is' || 'where' || 'matches':
        if (argument == null) return null;
        return _functional(name, argument);
    }
    return null;
  }

  PseudoSelector? _relational(String argument) {
    _specificityClasses--;
    final nested = <ComplexSelector>[];
    for (final part in SelectorParser._splitTopLevel(argument)) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final relative = _parser.parseList(':scope $trimmed');
      if (relative.length != 1) return null;
      nested.add(relative.first);
    }
    if (nested.isEmpty) return null;
    var strongest = 0;
    for (final selector in nested) {
      // `:scope` itself counts as a class in the nested selector.
      final adjusted = selector.specificity - (1 << 10);
      if (adjusted > strongest) strongest = adjusted;
    }
    _specificityIds += strongest >> 20;
    _specificityClasses += (strongest >> 10) & 1023;
    _specificityTags += strongest & 1023;
    return PseudoSelector(PseudoKind.has, arguments: nested);
  }

  PseudoSelector? _functional(String name, String argument) {
    _specificityClasses--;
    final nested = _parser.parseList(argument);
    if (nested.isEmpty) return null;
    final strongest = nested.fold<int>(
      0,
      (best, selector) => switch (selector.specificity > best) {
        true => selector.specificity,
        false => best,
      },
    );
    if (name != 'where') {
      _specificityIds += strongest >> 20;
      _specificityClasses += (strongest >> 10) & 1023;
      _specificityTags += strongest & 1023;
    }
    return PseudoSelector(
      switch (name) {
        'not' => PseudoKind.not,
        _ => PseudoKind.isMatch,
      },
      arguments: nested,
    );
  }

  int _matchingParen(int open) {
    var depth = 0;
    for (var index = open; index < _text.length; index++) {
      switch (_text[index]) {
        case r'\':
          index++;
        case '(':
          depth++;
        case ')':
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  (int, int)? _nth(String argument) {
    final text = argument.trim().toLowerCase().replaceAll(' ', '');
    switch (text) {
      case 'odd':
        return (2, 1);
      case 'even':
        return (2, 0);
    }
    final match = RegExp(r'^([+-]?\d*)n([+-]\d+)?$').firstMatch(text);
    if (match != null) {
      final stepText = match.group(1) ?? '';
      final step = switch (stepText) {
        '' || '+' => 1,
        '-' => -1,
        _ => int.tryParse(stepText),
      };
      if (step == null) return null;
      final offset = int.tryParse(match.group(2) ?? '0') ?? 0;
      return (step, offset);
    }
    final fixed = int.tryParse(text);
    if (fixed == null) return null;
    return (0, fixed);
  }

  static bool _isSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0D ||
      unit == 0x0C;

  static bool _isIdentStart(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x5F ||
      unit == 0x2D ||
      unit == 0x5C ||
      unit > 0x7F;

  static bool _isIdentChar(int unit) =>
      _isIdentStart(unit) && unit != 0x5C || (unit >= 0x30 && unit <= 0x39);
}
