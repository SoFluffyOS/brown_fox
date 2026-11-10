import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/declaration_parser.dart';
import 'package:fluffy_css/src/values/css_color.dart';
import 'package:fluffy_css/src/values/css_value.dart';
import 'package:fluffy_css/src/values/keywords.dart';
import 'package:fluffy_css/src/values/math_fold.dart';
import 'package:fluffy_css/src/values/named_colors.dart';
import 'package:fluffy_css/src/values/shorthand_order.dart';
import 'package:fluffy_css/src/values/text_indent_mode.dart';
import 'package:fluffy_css/src/values/value_parser.dart';

/// A declaration value as `element.style` reads it back: checked with the
/// cascade's own property parsers, then written the way a browser writes a
/// specified value, with keywords in lower case, colors as `rgb()`, numbers
/// at their shortest and `url()` quoted.
final class SpecifiedValue {
  SpecifiedValue(AtomTable atoms) : _parser = DeclarationParser(atoms);

  final DeclarationParser _parser;

  static const Set<String> _generic = {
    'serif',
    'sans-serif',
    'monospace',
    'cursive',
    'fantasy',
    'system-ui',
    'ui-serif',
    'ui-sans-serif',
    'ui-monospace',
    'ui-rounded',
    'emoji',
    'math',
    'fangsong',
  };

  /// Properties whose words name things the page made up, which keep
  /// their case.
  static const Set<String> _caseSensitive = {
    'font-family',
    'animation',
    'will-change',
    'animation-name',
    'animation-timeline',
    'scroll-timeline',
    'scroll-timeline-name',
    'view-timeline',
    'view-timeline-name',
    'timeline-scope',
    'counter-reset',
    'counter-increment',
    'counter-set',
    'grid-area',
    'grid-row',
    'grid-column',
    'grid-template-areas',
    'grid-template-rows',
    'grid-template-columns',
    'container-name',
    'view-transition-name',
    'anchor-name',
    'position-anchor',
    'list-style-type',
    'quotes',
    'content',
  };

  /// Box shorthands that write a side again only when it differs from the
  /// one across from it.
  static const Set<String> _boxes = {
    'margin',
    'padding',
    'inset',
    'border-width',
    'border-style',
    'border-color',
    'scroll-margin',
    'scroll-padding',
  };

  /// Properties that take two words and write one when they are the same.
  static const Set<String> _pairs = {
    'overflow',
    'overscroll-behavior',
    'border-top-left-radius',
    'border-top-right-radius',
    'border-bottom-right-radius',
    'border-bottom-left-radius',
  };

  static const Map<String, String> _functionNames = {
    'translatex': 'translateX',
    'translatey': 'translateY',
    'translatez': 'translateZ',
    'scalex': 'scaleX',
    'scaley': 'scaleY',
    'scalez': 'scaleZ',
    'rotatex': 'rotateX',
    'rotatey': 'rotateY',
    'rotatez': 'rotateZ',
    'skewx': 'skewX',
    'skewy': 'skewY',
  };

  static const Set<String> _legacyColors = {
    'rgb',
    'rgba',
    'hsl',
    'hsla',
    'hwb',
  };

  static final RegExp _number = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?',
  );

  /// The longhands a border shorthand is kept as when every part has its
  /// initial value, for which there is no text to write the shorthand as, or
  /// `null` for any other property.
  static List<(String, String)>? initialLonghands(String property) {
    const sides = ['top', 'right', 'bottom', 'left'];
    if (property == 'border') {
      return [
        ('border-width', 'medium'),
        ('border-style', 'none'),
        ('border-color', 'currentcolor'),
        ('border-image', 'none'),
      ];
    }
    for (final side in sides) {
      if (property == 'border-$side') {
        return [
          ('border-$side-width', 'medium'),
          ('border-$side-style', 'none'),
          ('border-$side-color', 'currentcolor'),
        ];
      }
    }
    return null;
  }

  /// The text [raw] becomes as the value of [property], or `null` when the
  /// property is unknown or the value is not valid for it.
  String? normalize(String property, String raw) {
    final name = property.trim().toLowerCase();
    final value = raw.trim();
    if (name.startsWith('--')) return value;
    if (value.isEmpty) return null;
    if (name == 'touch-action') return _touchAction(value);
    final deferred = _substitution.hasMatch(value);
    // A property the engine does not parse is written the same way, with its
    // words in lower case, but not checked.
    if (!_parser.knows(name)) {
      if (deferred) return value;
      final written = _write(name, value, false, lowerAll: true);
      return ShorthandOrder.apply(name, written);
    }
    if (deferred) {
      if (_parser.expand(name, 'inherit') == null) return null;
      return value;
    }
    if (_refused(name, value)) return null;
    final longhands = _parser.expand(name, value);
    if (longhands == null) return null;
    final lengthsOnly =
        longhands.isNotEmpty &&
        longhands.every(
          (entry) =>
              entry.value.kind == ValueKind.length ||
              entry.value.kind == ValueKind.auto,
        );
    _failed = false;
    final text = _write(name, value, lengthsOnly);
    if (_failed) return null;
    final adjusted = switch (name) {
      'font-family' => families(text),
      'font' => ShorthandOrder.font(text, families),
      'opacity' => _opacity(text),
      'flex' => _flex(text),
      'aspect-ratio' => _ratio(text),
      'transition' => _transition(text),
      'text-indent' => _textIndent(text),
      'column-count' when !_isCount(text) => null,
      'border-radius' when !text.contains('/') => _collapse(text, _boxSides),
      _ when _boxes.contains(name) => _collapse(text, _boxSides),
      _ when _pairs.contains(name) => _collapse(text, _pairSides),
      _ => text,
    };
    if (adjusted == null) return null;
    return ShorthandOrder.apply(name, adjusted);
  }

  /// `text-indent` with its length first and then its keywords, in the
  /// order Chrome writes them, whatever order they were given in.
  static String _textIndent(String text) =>
      switch (TextIndentMode.split(text)) {
        (final length, final bits) => TextIndentMode.write(length, bits),
        null => text,
      };

  static final RegExp _substitution = RegExp(
    r'(var|env|attr|if)\(',
    caseSensitive: false,
  );

  var _failed = false;

  /// Properties that take no negative length.
  static const Set<String> _nonNegative = {
    'width',
    'height',
    'min-width',
    'min-height',
    'max-width',
    'max-height',
    'padding',
    'padding-top',
    'padding-right',
    'padding-bottom',
    'padding-left',
    'border-width',
    'border-top-width',
    'border-right-width',
    'border-bottom-width',
    'border-left-width',
    'outline-width',
    'row-gap',
    'column-gap',
    'gap',
  };

  /// Properties whose value is a whole number.
  static const Set<String> _integers = {'z-index', 'order'};

  static final RegExp _wholeNumber = RegExp(r'^[+-]?\d+$');
  static final RegExp _signedNumber = RegExp(r'(?:^|[\s,(])(-[\d.]+)');
  static final RegExp _tightOperator = RegExp(r'[\w%)][+-][\w(.]');

  /// Whether [value] is ruled out by what the property takes that the
  /// engine's parsers let through.
  bool _refused(String property, String value) {
    final lower = value.toLowerCase();
    if (_nonNegative.contains(property) && !lower.contains('calc(')) {
      for (final match in _signedNumber.allMatches(lower)) {
        final number = double.tryParse(match.group(1) ?? '');
        if (number != null && number < 0) return true;
      }
    }
    if (_integers.contains(property) &&
        !lower.contains('(') &&
        lower != 'auto' &&
        !_isGlobal(lower) &&
        !_wholeNumber.hasMatch(lower)) {
      return true;
    }
    if (lower.contains('calc(') && _tightOperator.hasMatch(_mathOnly(lower))) {
      return true;
    }
    return false;
  }

  /// The text inside the `calc()` calls of [lower].
  static String _mathOnly(String lower) {
    final out = StringBuffer();
    var from = lower.indexOf('calc(');
    while (from >= 0) {
      final close = _closing(lower, from + 4);
      if (close < 0) break;
      out.write(lower.substring(from + 5, close));
      out.write(' ');
      from = lower.indexOf('calc(', close);
    }
    return out.toString();
  }

  /// `flex` with the parts it leaves out filled in: `1` is `1 1 0%`.
  static String _flex(String text) {
    final words = text.split(' ');
    bool isNumber(String word) =>
        RegExp(r'^[+-]?[\d.]+$').hasMatch(word) ||
        (word.startsWith('calc(') &&
            !RegExp(r'[\d.](?:[a-z]+|%)').hasMatch(word));
    if (words.length == 1) {
      return switch (words.single) {
        'none' => '0 0 auto',
        'auto' => '1 1 auto',
        final word when isNumber(word) => '$word 1 0%',
        final word
            when (RegExp(r'^[a-z%\d.+-]+$').hasMatch(word) ||
                    word.startsWith('calc(')) &&
                !_isGlobal(word) =>
          '1 1 $word',
        _ => text,
      };
    }
    if (words.length == 3 && words[2] == '0') {
      return '${words[0]} ${words[1]} 0px';
    }
    if (words.length == 2 && words.every(isNumber)) return '$text 0%';
    if (words.length == 2 && isNumber(words.last) && !isNumber(words.first)) {
      return '${words.last} 1 ${words.first}';
    }
    if (words.length == 2 && isNumber(words.first)) {
      return '${words.first} 1 ${words.last}';
    }
    return text;
  }

  static final RegExp _ratioForm = RegExp(
    r'^(?:auto\s+)?[\d.]+(?: / [\d.]+)?(?:\s+auto)?$|^auto$',
  );

  static String? _ratio(String text) {
    if (_isGlobal(text)) return text;
    if (!_ratioForm.hasMatch(text)) return null;
    if (text.contains('/') || text == 'auto') return text;
    final parts = text.split(' ');
    final hasAuto = parts.contains('auto');
    if (hasAuto) {
      final number = parts.firstWhere((part) => part != 'auto');
      return '${parts.first == 'auto' ? 'auto ' : ''}$number / 1${parts.first == 'auto' ? '' : ' auto'}';
    }
    return '$text / 1';
  }

  static bool _isCount(String text) =>
      text == 'auto' ||
      _isGlobal(text) ||
      text.startsWith('calc(') ||
      RegExp(r'^[1-9]\d*$').hasMatch(text);

  /// A transition layer leaves out `all` and `ease`, which it has anyway.
  static String? _transition(String text) {
    final layers = text.split(', ');
    if (layers.length > 1 && layers.contains('none')) return null;
    return [
      for (final layer in layers) _lighter(layer.split(' ')),
    ].join(', ');
  }

  static final RegExp _timeWord = RegExp(r'^[+-]?[\d.]+m?s$');

  static String _lighter(List<String> words) {
    final times = words.where(_timeWord.hasMatch).length;
    var seen = 0;
    final kept = <String>[];
    for (final word in words) {
      if (word == 'all' || word == 'ease') continue;
      if (_timeWord.hasMatch(word)) {
        seen++;
        final isDelay = seen == 2;
        final isLoneDuration = seen == 1 && times == 1;
        if (word == '0s' && (isDelay || isLoneDuration)) continue;
      }
      kept.add(word);
    }
    if (kept.isEmpty) return 'all';
    return kept.join(' ');
  }

  static const List<(int, int)> _boxSides = [(3, 1), (2, 0), (1, 0)];
  static const List<(int, int)> _pairSides = [(1, 0)];

  /// [text] with a word dropped when it repeats the one it is compared with,
  /// as `margin: 1px 2px 1px 2px` is written `1px 2px`. Each pair is the
  /// position of the word and the position it is compared with.
  static String _collapse(String text, List<(int, int)> rules) {
    if (text.contains('(') || text.contains(',')) return text;
    final words = text.split(' ');
    for (final (position, against) in rules) {
      if (words.length == position + 1 && words[position] == words[against]) {
        words.removeLast();
      }
    }
    return words.join(' ');
  }

  /// A family name of several words is written in quotes.
  static String families(String text) {
    final names = text.split(', ');
    return [
      for (final name in names)
        switch (name.contains(' ') && !name.startsWith('"')) {
          // A name of several words is one string, its runs of space one
          // space.
          true => '"${name.replaceAll(_whitespace, ' ')}"',
          false => _unquoted(name),
        },
    ].join(', ');
  }

  static final RegExp _identifier = RegExp(r'^-?[A-Za-z_][\w-]*$');

  static final RegExp _whitespace = RegExp(r'\s+');

  /// A family named in quotes with one plain word is written without them,
  /// unless the word is a generic family or a keyword, which the quotes tell
  /// from the name.
  static String _unquoted(String name) {
    if (name.length < 3 || !name.startsWith('"') || !name.endsWith('"')) {
      return name;
    }
    final inner = name.substring(1, name.length - 1);
    final lower = inner.toLowerCase();
    final plain =
        _identifier.hasMatch(inner) &&
        !_generic.contains(lower) &&
        !_isGlobal(lower) &&
        lower != 'default';
    return switch (plain) {
      true => inner,
      false => name,
    };
  }

  static String _opacity(String text) {
    if (!text.endsWith('%')) return text;
    final percent = double.tryParse(text.substring(0, text.length - 1));
    if (percent == null) return text;
    return _shortest(percent / 100);
  }

  /// The gestures a `touch-action` leaves to the browser, in the order
  /// browsers write them: the horizontal pan, the vertical one, then zoom.
  String? _touchAction(String value) {
    final words = value.toLowerCase().split(RegExp(r'\s+'));
    if (words.length == 1) {
      final word = words.single;
      if (_isGlobal(word) ||
          word == 'none' ||
          word == 'auto' ||
          word == 'manipulation') {
        return word;
      }
    }
    String? horizontal;
    String? vertical;
    var zoom = false;
    for (final word in words) {
      switch (word) {
        case 'pan-x' || 'pan-left' || 'pan-right' when horizontal == null:
          horizontal = word;
        case 'pan-y' || 'pan-up' || 'pan-down' when vertical == null:
          vertical = word;
        case 'pinch-zoom' when !zoom:
          zoom = true;
        default:
          return null;
      }
    }
    return [?horizontal, ?vertical, if (zoom) 'pinch-zoom'].join(' ');
  }

  static bool _isGlobal(String word) => const {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
  }.contains(word);

  String _write(
    String property,
    String value,
    bool lengthsOnly, {
    bool lowerAll = false,
  }) {
    final out = StringBuffer();
    var index = 0;
    var spaceBefore = false;
    final functions = <String>[];
    var afterSeparator = true;
    var pastSize = false;
    void put(String text) {
      // Two strings side by side are still two words.
      final joined =
          text.startsWith('"') && out.toString().endsWith('"') && !spaceBefore;
      if (spaceBefore && !afterSeparator || joined) out.write(' ');
      spaceBefore = false;
      afterSeparator = false;
      out.write(text);
    }

    while (index < value.length) {
      final unit = value.codeUnitAt(index);
      switch (unit) {
        case 0x20 || 0x09 || 0x0A || 0x0D || 0x0C:
          spaceBefore = true;
          index++;
        case 0x22 || 0x27:
          final end = _stringEnd(value, index);
          put(_quoted(value.substring(index + 1, end), unit));
          index = end + 1;
        case 0x23:
          final end = _identEnd(value, index + 1);
          put(_hex(value.substring(index, end)));
          index = end;
        case 0x2C:
          spaceBefore = false;
          out.write(', ');
          afterSeparator = true;
          index++;
        case 0x2F:
          spaceBefore = false;
          out.write(' / ');
          afterSeparator = true;
          index++;
        case 0x28:
          functions.add('');
          put('(');
          afterSeparator = true;
          index++;
        case 0x29:
          if (functions.isNotEmpty) functions.removeLast();
          spaceBefore = false;
          out.write(')');
          afterSeparator = false;
          index++;
        default:
          final numeric = _number.firstMatch(value.substring(index));
          final startsNumber = numeric != null && _startsNumber(value, index);
          if (startsNumber) {
            final text = numeric.group(0) ?? '';
            index += text.length;
            final unitEnd = _unitEnd(value, index);
            final unitText = value.substring(index, unitEnd);
            index = unitEnd;
            put(_dimension(text, unitText, lengthsOnly, functions));
            if (unitText.isNotEmpty) pastSize = true;
            break;
          }
          if (_isIdentStart(unit)) {
            final end = _identEnd(value, index);
            final word = value.substring(index, end);
            index = end;
            if (index < value.length && value.codeUnitAt(index) == 0x28) {
              final call = _call(word, value, index);
              if (call != null) {
                put(call.text);
                index = call.end;
                break;
              }
              final lower = word.toLowerCase();
              functions.add(lower);
              put('${_functionNames[lower] ?? lower}(');
              afterSeparator = true;
              index++;
              break;
            }
            put(
              _keyword(property, word, lowerAll: lowerAll, pastSize: pastSize),
            );
            break;
          }
          put(String.fromCharCode(unit));
          index++;
      }
    }
    return out.toString();
  }

  /// A function that is written whole: a legacy color, or `url()`.
  ({String text, int end})? _call(String word, String value, int open) {
    final lower = word.toLowerCase();
    final close = _closing(value, open);
    if (close < 0) return null;
    final inner = value.substring(open + 1, close);
    if (lower == 'url') {
      final trimmed = inner.trim();
      if (trimmed.isEmpty) return (text: 'url("")', end: close + 1);
      final first = trimmed.codeUnitAt(0);
      final quoted = first == 0x22 || first == 0x27;
      if (!quoted && RegExp(r'\s').hasMatch(trimmed)) {
        _failed = true;
        return (text: '', end: close + 1);
      }
      final text = switch (quoted) {
        true => _quoted(trimmed.substring(1, trimmed.length - 1), first),
        false => _quoted(trimmed, 0x22),
      };
      return (text: 'url($text)', end: close + 1);
    }
    if (_legacyColors.contains(lower) && !inner.contains('from ')) {
      final argb = CssColor.parse('$lower($inner)');
      if (argb == null) return null;
      return (text: _color(argb), end: close + 1);
    }
    if (lower == 'drop-shadow') {
      final shadow = ShorthandOrder.dropShadow(_write('filter', inner, false));
      if (shadow == null) {
        _failed = true;
        return (text: '', end: close + 1);
      }
      return (text: 'drop-shadow($shadow)', end: close + 1);
    }
    if (lower == 'lab' || lower == 'lch') {
      // The lightness is a number of the same size as its percentage.
      final trimmed = inner.trimLeft();
      final lightness = RegExp(r'^([+-]?[\d.]+)%').firstMatch(trimmed);
      if (lightness != null) {
        final rest = trimmed.substring(lightness.end);
        final written = _write('', '${lightness.group(1)}$rest', false);
        return (text: '$lower($written)', end: close + 1);
      }
    }
    if (lower == 'steps') {
      final arguments = inner.split(',').map((part) => part.trim()).toList();
      final steps = _write('', arguments.first, false);
      if (arguments.length == 2) {
        final jump = arguments.last.toLowerCase();
        if (jump == 'end' || jump == 'jump-end') {
          return (text: 'steps($steps)', end: close + 1);
        }
      }
    }
    if (MathFold.folds(lower)) {
      if (MathFold.fold(lower, inner) case final folded?) {
        return (text: folded, end: close + 1);
      }
    }
    if (lower == 'calc') return _calc(value, open, close);
    return null;
  }

  /// A `calc()` that comes to one length in pixels is written as that
  /// length, as browsers do: `calc(1px + 2px)` is `calc(3px)`.
  ({String text, int end})? _calc(String value, int open, int close) {
    final whole = 'calc${value.substring(open, close + 1)}';
    final parsed = ValueParser.length(whole);
    if (parsed == null || parsed.math != null) return null;
    final others =
        parsed.em != 0 ||
        parsed.rem != 0 ||
        parsed.vw != 0 ||
        parsed.vh != 0 ||
        parsed.cqw != 0 ||
        parsed.cqh != 0 ||
        parsed.ch != 0 ||
        parsed.ex != 0;
    if (others) return null;
    final px = _shortest(parsed.px);
    final percent = _shortest(parsed.percent);
    if (parsed.percent == 0) return (text: 'calc(${px}px)', end: close + 1);
    if (parsed.px == 0) return (text: 'calc($percent%)', end: close + 1);
    final sign = switch (parsed.px < 0) {
      true => '-',
      false => '+',
    };
    final magnitude = _shortest(parsed.px.abs());
    return (
      text: 'calc($percent% $sign ${magnitude}px)',
      end: close + 1,
    );
  }

  static int _closing(String value, int open) {
    var depth = 0;
    int? quote;
    for (var index = open; index < value.length; index++) {
      final unit = value.codeUnitAt(index);
      if (quote != null) {
        if (unit == quote) quote = null;
        continue;
      }
      switch (unit) {
        case 0x22 || 0x27:
          quote = unit;
        case 0x28:
          depth++;
        case 0x29:
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  String _keyword(
    String property,
    String word, {
    required bool lowerAll,
    required bool pastSize,
  }) {
    final lower = word.toLowerCase();
    if (lowerAll) return lower;
    final isFamily =
        property == 'font-family' || (property == 'font' && pastSize);
    if (isFamily) {
      return switch (_generic.contains(lower)) {
        true => lower,
        false => word,
      };
    }
    if (_caseSensitive.contains(property)) {
      return switch (Kw.byName.containsKey(lower) ||
          namedColors.containsKey(lower) ||
          _isGlobal(lower)) {
        true => lower,
        false => word,
      };
    }
    return lower;
  }

  static const Set<String> _lengthFunctions = {
    'translate',
    'translatex',
    'translatey',
    'translatez',
    'translate3d',
    'perspective',
    'blur',
  };

  static const Set<String> _angleFunctions = {
    'rotate',
    'rotatex',
    'rotatey',
    'rotatez',
    'skew',
    'skewx',
    'skewy',
    'hue-rotate',
  };

  String _dimension(
    String text,
    String unit,
    bool lengthsOnly,
    List<String> functions,
  ) {
    final number = double.tryParse(text);
    if (number == null) return '$text$unit';
    final written = _shortest(number);
    final inside = switch (functions.isEmpty) {
      true => '',
      false => functions.last,
    };
    // A zero with no unit stands for a length or an angle where the function
    // takes one, and is written with it.
    if (unit.isEmpty && number == 0 && _lengthFunctions.contains(inside)) {
      return '0px';
    }
    if (unit.isEmpty && number == 0 && _angleFunctions.contains(inside)) {
      return '0deg';
    }
    final bareZero = unit.isEmpty && number == 0 && lengthsOnly;
    final insideMath = functions.any(
      (name) => name == 'calc' || name == 'min' || name == 'max',
    );
    if (bareZero && !insideMath) return '${written}px';
    if (unit.isEmpty) return written;
    final lower = unit.toLowerCase();
    return '$written$lower';
  }

  /// [number] with up to six significant digits and no trailing zeros, as
  /// browsers write it.
  static String _shortest(double number) {
    if (number == number.truncateToDouble() && number.abs() < 1e15) {
      return number.toInt().toString();
    }
    final text = number.toStringAsPrecision(6);
    if (text.contains('e')) return number.toString();
    var end = text.length;
    while (end > 0 && text.codeUnitAt(end - 1) == 0x30) {
      end--;
    }
    if (end > 0 && text.codeUnitAt(end - 1) == 0x2E) end--;
    return text.substring(0, end);
  }

  String _hex(String text) {
    final argb = CssColor.parse(text);
    if (argb == null) return text;
    return _color(argb);
  }

  static String _color(int argb) {
    final alpha = (argb >> 24) & 0xFF;
    final red = (argb >> 16) & 0xFF;
    final green = (argb >> 8) & 0xFF;
    final blue = argb & 0xFF;
    if (alpha == 255) return 'rgb($red, $green, $blue)';
    return 'rgba($red, $green, $blue, ${_alpha(alpha)})';
  }

  /// The alpha as the fewest decimals that still give back the same eight
  /// bits: `0.5` for 128 of 255.
  static String _alpha(int alpha) {
    for (final places in const [2, 3]) {
      final written = double.parse((alpha / 255).toStringAsFixed(places));
      if ((written * 255).round() == alpha) return _shortest(written);
    }
    return _shortest(alpha / 255);
  }

  static String _quoted(String inner, int quote) {
    final raw = switch (quote) {
      0x27 => inner.replaceAll(r"\'", "'").replaceAll('"', r'\"'),
      _ => inner,
    };
    return '"$raw"';
  }

  static int _stringEnd(String value, int start) {
    final quote = value.codeUnitAt(start);
    var index = start + 1;
    while (index < value.length) {
      final unit = value.codeUnitAt(index);
      if (unit == 0x5C) {
        index += 2;
        continue;
      }
      if (unit == quote) return index;
      index++;
    }
    return value.length - 1;
  }

  static bool _isIdentStart(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x5F ||
      unit == 0x2D ||
      unit > 0x7F ||
      unit == 0x5C;

  static bool _isIdentPart(int unit) =>
      _isIdentStart(unit) || (unit >= 0x30 && unit <= 0x39);

  static int _identEnd(String value, int start) {
    var index = start;
    while (index < value.length && _isIdentPart(value.codeUnitAt(index))) {
      index++;
    }
    return index;
  }

  static int _unitEnd(String value, int start) {
    var index = start;
    final isPercent = index < value.length && value.codeUnitAt(index) == 0x25;
    if (isPercent) return index + 1;
    while (index < value.length) {
      final unit = value.codeUnitAt(index);
      final letter =
          (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);
      if (!letter) break;
      index++;
    }
    return index;
  }

  /// Whether a number may start at [index]: not in the middle of a word, so
  /// that `h1` and `x2` stay as written.
  static bool _startsNumber(String value, int index) {
    if (index == 0) return true;
    final before = value.codeUnitAt(index - 1);
    return !_isIdentPart(before) || before == 0x2D && index == 1;
  }
}
