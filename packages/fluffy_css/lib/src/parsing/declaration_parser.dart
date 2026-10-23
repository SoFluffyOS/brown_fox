import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/values/values.dart';

/// One longhand assignment produced by a declaration.
typedef LonghandValue = ({int prop, CssValue value});

/// Validates declaration values against each property's grammar and expands
/// shorthands (`margin`, `border`, `flex`, `font`, ...) into longhands.
final class DeclarationParser {
  DeclarationParser(this.atoms);

  final AtomTable atoms;

  static const Set<String> _globals = {'inherit', 'initial', 'unset'};

  /// The longhands for `name: raw`, or `null` when the property is unknown or
  /// the value is invalid, in which case the declaration is ignored.
  List<LonghandValue>? expand(String name, String raw) {
    final property = name.trim().toLowerCase();
    final value = raw.trim();
    if (value.isEmpty) return null;
    final global = value.toLowerCase();
    if (_globals.contains(global)) {
      return _global(property, global);
    }
    final direct = PropertyTable.idOf(property);
    if (direct >= 0) {
      final parsed = _longhand(direct, value);
      if (parsed == null) return null;
      return [(prop: direct, value: parsed)];
    }
    return _shorthand(property, value);
  }

  List<LonghandValue>? _global(String property, String keyword) {
    final value = switch (keyword) {
      'inherit' => CssValue.inherit,
      'initial' => CssValue.initial,
      _ => CssValue.unsetKeyword,
    };
    final direct = PropertyTable.idOf(property);
    final longhands = switch (direct >= 0) {
      true => [direct],
      false => _longhandsOf(property),
    };
    if (longhands.isEmpty) return null;
    return [for (final id in longhands) (prop: id, value: value)];
  }

  List<int> _longhandsOf(String shorthand) {
    List<int> ids(List<String> names) => [
      for (final name in names) PropertyTable.idOf(name),
    ];
    const sides = ['top', 'right', 'bottom', 'left'];
    return switch (shorthand) {
      'margin' => ids([for (final s in sides) 'margin-$s']),
      'padding' => ids([for (final s in sides) 'padding-$s']),
      'inset' => ids(sides),
      'margin-inline' => ids(['margin-left', 'margin-right']),
      'margin-block' => ids(['margin-top', 'margin-bottom']),
      'padding-inline' => ids(['padding-left', 'padding-right']),
      'padding-block' => ids(['padding-top', 'padding-bottom']),
      'border-width' => ids([for (final s in sides) 'border-$s-width']),
      'border-style' => ids([for (final s in sides) 'border-$s-style']),
      'border-color' => ids([for (final s in sides) 'border-$s-color']),
      'border' => ids([
        for (final s in sides) ...[
          'border-$s-width',
          'border-$s-style',
          'border-$s-color',
        ],
      ]),
      'border-top' || 'border-right' || 'border-bottom' || 'border-left' => ids(
        [
          'border-${shorthand.substring(7)}-width',
          'border-${shorthand.substring(7)}-style',
          'border-${shorthand.substring(7)}-color',
        ],
      ),
      'border-radius' => ids([
        'border-top-left-radius',
        'border-top-right-radius',
        'border-bottom-right-radius',
        'border-bottom-left-radius',
      ]),
      'background' => ids(['background-color']),
      'flex' => ids(['flex-grow', 'flex-shrink', 'flex-basis']),
      'flex-flow' => ids(['flex-direction', 'flex-wrap']),
      'gap' => ids(['row-gap', 'column-gap']),
      'overflow' => ids(['overflow-x', 'overflow-y']),
      'text-decoration' => ids(['text-decoration-line']),
      'list-style' => ids(['list-style-type']),
      'font' => ids([
        'font-style',
        'font-weight',
        'font-size',
        'line-height',
        'font-family',
      ]),
      _ => const [],
    };
  }

  CssValue? _longhand(int prop, String raw) {
    final info = PropertyTable.infos[prop];
    final text = raw.trim();
    final lower = text.toLowerCase();
    switch (info.grammar) {
      case Grammar.keyword:
        final keyword = Kw.byName[lower];
        if (keyword == null) return null;
        if (info.keywords case final allowed? when !allowed.contains(keyword)) {
          return null;
        }
        return CssValue.keyword(keyword);
      case Grammar.length:
        return _firstOnly(text, (token) => ValueParser.length(token));
      case Grammar.lengthNonNegative:
        return _firstOnly(
          text,
          (token) => _nonNegative(ValueParser.length(token)),
        );
      case Grammar.lengthAuto:
        if (lower == 'auto') return CssValue.auto;
        return _firstOnly(text, (token) => ValueParser.length(token));
      case Grammar.lengthNone:
        if (lower == 'none') return CssValue.none;
        return _firstOnly(
          text,
          (token) => _nonNegative(ValueParser.length(token)),
        );
      case Grammar.borderWidth:
        return _borderWidth(lower);
      case Grammar.number:
        return _firstOnly(text, (token) => ValueParser.number(token));
      case Grammar.nonNegativeNumber:
        final number = ValueParser.number(text);
        if (number == null || number.number < 0) return null;
        return number;
      case Grammar.integerAuto:
        if (lower == 'auto') return CssValue.auto;
        final number = ValueParser.number(text);
        if (number == null) return null;
        return CssValue.number(number.number.truncateToDouble());
      case Grammar.opacity:
        return _opacity(text);
      case Grammar.color:
        return ValueParser.color(text);
      case Grammar.fontSize:
        return _fontSize(lower);
      case Grammar.fontWeight:
        return _fontWeight(lower);
      case Grammar.lineHeight:
        return _lineHeight(lower);
      case Grammar.letterSpacing:
        if (lower == 'normal') return const CssValue.px(0);
        return ValueParser.length(text);
      case Grammar.family:
        return _family(text);
      case Grammar.decorationLine:
        return _decorationLine(lower);
      case Grammar.flexBasis:
        if (lower == 'auto' || lower == 'content') return CssValue.auto;
        return _nonNegative(ValueParser.length(text));
    }
  }

  CssValue? _firstOnly(String text, CssValue? Function(String) parse) {
    final tokens = ValueParser.tokens(text);
    if (tokens.length != 1) return null;
    return parse(tokens.first);
  }

  static CssValue? _nonNegative(CssValue? value) {
    if (value == null) return null;
    final negative =
        value.px < 0 || value.percent < 0 || value.em < 0 || value.rem < 0;
    if (negative) return null;
    return value;
  }

  CssValue? _borderWidth(String lower) => switch (lower) {
    'thin' => const CssValue.px(1),
    'medium' => const CssValue.px(3),
    'thick' => const CssValue.px(5),
    _ => _nonNegative(ValueParser.length(lower)),
  };

  CssValue? _opacity(String text) {
    if (text.endsWith('%')) {
      final percent = double.tryParse(text.substring(0, text.length - 1));
      if (percent == null) return null;
      return CssValue.number((percent / 100).clamp(0.0, 1.0));
    }
    final number = ValueParser.number(text);
    if (number == null) return null;
    return CssValue.number(number.number.clamp(0.0, 1.0));
  }

  CssValue? _fontSize(String lower) {
    switch (lower) {
      case 'xx-small':
        return const CssValue.px(9);
      case 'x-small':
        return const CssValue.px(10);
      case 'small':
        return const CssValue.px(13);
      case 'medium':
        return const CssValue.px(16);
      case 'large':
        return const CssValue.px(18);
      case 'x-large':
        return const CssValue.px(24);
      case 'xx-large':
        return const CssValue.px(32);
      case 'xxx-large':
        return const CssValue.px(48);
      case 'larger':
        return const CssValue(ValueKind.length, em: 1.2);
      case 'smaller':
        return const CssValue(ValueKind.length, em: 1 / 1.2);
    }
    final value = ValueParser.length(lower);
    if (value == null) return null;
    if (value.px < 0 || value.percent < 0 || value.em < 0) return null;
    if (value.percent == 0) return value;
    return CssValue(
      ValueKind.length,
      px: value.px,
      em: value.em + value.percent / 100,
      rem: value.rem,
      vw: value.vw,
      vh: value.vh,
    );
  }

  CssValue? _fontWeight(String lower) {
    switch (lower) {
      case 'normal':
        return const CssValue.number(400);
      case 'bold':
        return const CssValue.number(700);
      case 'bolder':
        return const CssValue.keyword(Kw.bolder);
      case 'lighter':
        return const CssValue.keyword(Kw.lighter);
    }
    final number = ValueParser.number(lower);
    if (number == null) return null;
    if (number.number < 1 || number.number > 1000) return null;
    return number;
  }

  CssValue? _lineHeight(String lower) {
    if (lower == 'normal') return CssValue.normal;
    final number = ValueParser.number(lower);
    if (number != null) {
      if (number.number < 0) return null;
      return number;
    }
    if (lower.endsWith('%')) {
      final percent = double.tryParse(lower.substring(0, lower.length - 1));
      if (percent == null || percent < 0) return null;
      return CssValue.number(percent / 100);
    }
    return _nonNegative(ValueParser.length(lower));
  }

  CssValue? _family(String text) {
    final cleaned = text.replaceAll('"', '').replaceAll("'", '').trim();
    if (cleaned.isEmpty) return null;
    return CssValue(ValueKind.atom, number: atoms.intern(cleaned) * 1.0);
  }

  CssValue? _decorationLine(String lower) {
    var bits = 0;
    for (final token in ValueParser.tokens(lower)) {
      switch (token) {
        case 'none':
          return const CssValue.flags(0);
        case 'underline':
          bits |= DecorationLine.underline;
        case 'line-through':
          bits |= DecorationLine.lineThrough;
        case 'overline':
          bits |= DecorationLine.overline;
        default:
          continue;
      }
    }
    return CssValue.flags(bits);
  }

  List<LonghandValue>? _shorthand(String property, String value) {
    final tokens = ValueParser.tokens(value);
    switch (property) {
      case 'margin' || 'padding' || 'inset':
        return _box(property, tokens);
      case 'margin-inline' || 'padding-inline':
        return _pair(property, ['left', 'right'], tokens);
      case 'margin-block' || 'padding-block':
        return _pair(property, ['top', 'bottom'], tokens);
      case 'border-width' || 'border-style' || 'border-color':
        return _borderBox(property, tokens);
      case 'border':
        return _border(['top', 'right', 'bottom', 'left'], tokens);
      case 'border-top' || 'border-right' || 'border-bottom' || 'border-left':
        return _border([property.substring(7)], tokens);
      case 'border-radius':
        return _radius(tokens);
      case 'background':
        return _background(tokens);
      case 'flex':
        return _flex(tokens);
      case 'flex-flow':
        return _flexFlow(tokens);
      case 'gap':
        return _gap(tokens);
      case 'overflow':
        return _overflow(tokens);
      case 'text-decoration':
        final line = _decorationLine(value.toLowerCase());
        if (line == null) return null;
        return [(prop: Prop.textDecorationLine, value: line)];
      case 'list-style':
        return _listStyle(tokens);
      case 'font':
        return _font(tokens);
    }
    return null;
  }

  List<CssValue>? _fourValues(List<CssValue?> parsed, List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 4) return null;
    if (parsed.any((value) => value == null)) return null;
    final values = [for (final value in parsed) ?value];
    return switch (values.length) {
      1 => [values[0], values[0], values[0], values[0]],
      2 => [values[0], values[1], values[0], values[1]],
      3 => [values[0], values[1], values[2], values[1]],
      _ => values,
    };
  }

  List<LonghandValue>? _box(String property, List<String> tokens) {
    final isInset = property == 'inset';
    final names = switch (isInset) {
      true => ['top', 'right', 'bottom', 'left'],
      false => [
        '$property-top',
        '$property-right',
        '$property-bottom',
        '$property-left',
      ],
    };
    final ids = [for (final name in names) PropertyTable.idOf(name)];
    final parsed = [
      for (final token in tokens)
        switch (property) {
          'padding' => _nonNegative(ValueParser.length(token)),
          _ => switch (token.toLowerCase()) {
            'auto' => CssValue.auto,
            _ => ValueParser.length(token),
          },
        },
    ];
    final values = _fourValues(parsed, tokens);
    if (values == null) return null;
    return [
      for (var index = 0; index < 4; index++)
        (prop: ids[index], value: values[index]),
    ];
  }

  List<LonghandValue>? _pair(
    String property,
    List<String> sides,
    List<String> tokens,
  ) {
    final base = property.substring(0, property.indexOf('-'));
    if (tokens.isEmpty || tokens.length > 2) return null;
    final parsed = [
      for (final token in tokens)
        switch (token.toLowerCase()) {
          'auto' => CssValue.auto,
          _ => ValueParser.length(token),
        },
    ];
    if (parsed.any((value) => value == null)) return null;
    final first = parsed.first;
    final second = parsed.last;
    if (first == null || second == null) return null;
    return [
      (prop: PropertyTable.idOf('$base-${sides[0]}'), value: first),
      (prop: PropertyTable.idOf('$base-${sides[1]}'), value: second),
    ];
  }

  List<LonghandValue>? _borderBox(String property, List<String> tokens) {
    final suffix = property.substring(7);
    final parsed = [
      for (final token in tokens)
        switch (suffix) {
          'width' => _borderWidth(token.toLowerCase()),
          'style' => _borderStyle(token),
          _ => ValueParser.color(token),
        },
    ];
    final values = _fourValues(parsed, tokens);
    if (values == null) return null;
    const sides = ['top', 'right', 'bottom', 'left'];
    return [
      for (var index = 0; index < 4; index++)
        (
          prop: PropertyTable.idOf('border-${sides[index]}-$suffix'),
          value: values[index],
        ),
    ];
  }

  CssValue? _borderStyle(String token) {
    final keyword = Kw.byName[token.toLowerCase()];
    if (keyword == null) return null;
    const allowed = {
      Kw.none,
      Kw.hidden,
      Kw.solid,
      Kw.dashed,
      Kw.dotted,
      Kw.doubleLine,
      Kw.groove,
      Kw.ridge,
      Kw.inset,
      Kw.outset,
    };
    if (!allowed.contains(keyword)) return null;
    return CssValue.keyword(keyword);
  }

  List<LonghandValue>? _border(List<String> sides, List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 3) return null;
    CssValue? width;
    CssValue? style;
    CssValue? color;
    for (final token in tokens) {
      final asWidth = _borderWidth(token.toLowerCase());
      if (asWidth != null && width == null) {
        width = asWidth;
        continue;
      }
      final asStyle = _borderStyle(token);
      if (asStyle != null && style == null) {
        style = asStyle;
        continue;
      }
      final asColor = ValueParser.color(token);
      if (asColor != null && color == null) {
        color = asColor;
        continue;
      }
      return null;
    }
    return [
      for (final side in sides) ...[
        (
          prop: PropertyTable.idOf('border-$side-width'),
          value: width ?? const CssValue.px(3),
        ),
        (
          prop: PropertyTable.idOf('border-$side-style'),
          value: style ?? const CssValue.keyword(Kw.none),
        ),
        (
          prop: PropertyTable.idOf('border-$side-color'),
          value: color ?? CssValue.currentColor,
        ),
      ],
    ];
  }

  List<LonghandValue>? _radius(List<String> tokens) {
    final slash = tokens.indexOf('/');
    final horizontal = switch (slash < 0) {
      true => tokens,
      false => tokens.sublist(0, slash),
    };
    final parsed = [
      for (final token in horizontal) _nonNegative(ValueParser.length(token)),
    ];
    final values = _fourValues(parsed, horizontal);
    if (values == null) return null;
    const corners = [
      'border-top-left-radius',
      'border-top-right-radius',
      'border-bottom-right-radius',
      'border-bottom-left-radius',
    ];
    return [
      for (var index = 0; index < 4; index++)
        (prop: PropertyTable.idOf(corners[index]), value: values[index]),
    ];
  }

  List<LonghandValue>? _background(List<String> tokens) {
    CssValue color = const CssValue.color(0x00000000);
    for (final token in tokens) {
      final parsed = ValueParser.color(token);
      if (parsed != null) color = parsed;
    }
    return [(prop: Prop.backgroundColor, value: color)];
  }

  List<LonghandValue>? _flex(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 3) return null;
    CssValue grow = const CssValue.number(0);
    CssValue shrink = const CssValue.number(1);
    CssValue basis = CssValue.auto;
    if (tokens.length == 1) {
      switch (tokens.first.toLowerCase()) {
        case 'none':
          return _flexValues(grow, const CssValue.number(0), basis);
        case 'auto':
          return _flexValues(const CssValue.number(1), shrink, basis);
        case 'initial':
          return _flexValues(grow, shrink, basis);
      }
    }
    var numbers = 0;
    for (final token in tokens) {
      final number = ValueParser.number(token);
      if (number != null && number.number >= 0 && numbers < 2) {
        switch (numbers) {
          case 0:
            grow = number;
            if (tokens.length < 3) basis = const CssValue.percent(0);
          case _:
            shrink = number;
        }
        numbers++;
        continue;
      }
      final length = switch (token.toLowerCase()) {
        'auto' || 'content' => CssValue.auto,
        _ => _nonNegative(ValueParser.length(token)),
      };
      if (length == null) return null;
      basis = length;
    }
    return _flexValues(grow, shrink, basis);
  }

  List<LonghandValue> _flexValues(
    CssValue grow,
    CssValue shrink,
    CssValue basis,
  ) => [
    (prop: Prop.flexGrow, value: grow),
    (prop: Prop.flexShrink, value: shrink),
    (prop: Prop.flexBasis, value: basis),
  ];

  List<LonghandValue>? _flexFlow(List<String> tokens) {
    CssValue? direction;
    CssValue? wrap;
    for (final token in tokens) {
      final keyword = Kw.byName[token.toLowerCase()];
      if (keyword == null) return null;
      final isDirection =
          PropertyTable.infos[Prop.flexDirection].keywords?.contains(keyword) ??
          false;
      final isWrap =
          PropertyTable.infos[Prop.flexWrap].keywords?.contains(keyword) ??
          false;
      if (isDirection) {
        direction = CssValue.keyword(keyword);
        continue;
      }
      if (isWrap) {
        wrap = CssValue.keyword(keyword);
        continue;
      }
      return null;
    }
    return [
      (
        prop: Prop.flexDirection,
        value: direction ?? const CssValue.keyword(Kw.row),
      ),
      (prop: Prop.flexWrap, value: wrap ?? const CssValue.keyword(Kw.nowrap)),
    ];
  }

  List<LonghandValue>? _gap(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    final row = _nonNegative(ValueParser.length(tokens.first));
    final column = _nonNegative(ValueParser.length(tokens.last));
    if (row == null || column == null) return null;
    return [
      (prop: Prop.rowGap, value: row),
      (prop: Prop.columnGap, value: column),
    ];
  }

  List<LonghandValue>? _overflow(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    final allowed = PropertyTable.infos[Prop.overflowX].keywords;
    final parsed = <CssValue>[];
    for (final token in tokens) {
      final keyword = Kw.byName[token.toLowerCase()];
      if (keyword == null || allowed == null || !allowed.contains(keyword)) {
        return null;
      }
      parsed.add(CssValue.keyword(keyword));
    }
    return [
      (prop: Prop.overflowX, value: parsed.first),
      (prop: Prop.overflowY, value: parsed.last),
    ];
  }

  List<LonghandValue>? _listStyle(List<String> tokens) {
    final allowed = PropertyTable.infos[Prop.listStyleType].keywords;
    for (final token in tokens) {
      final keyword = Kw.byName[token.toLowerCase()];
      if (keyword == null || allowed == null || !allowed.contains(keyword)) {
        continue;
      }
      return [(prop: Prop.listStyleType, value: CssValue.keyword(keyword))];
    }
    return [(prop: Prop.listStyleType, value: const CssValue.keyword(Kw.disc))];
  }

  List<LonghandValue>? _font(List<String> tokens) {
    var sizeIndex = -1;
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index];
      final isStyleWord = switch (token.toLowerCase()) {
        'normal' ||
        'italic' ||
        'oblique' ||
        'bold' ||
        'bolder' ||
        'lighter' ||
        'small-caps' => true,
        _ => false,
      };
      if (isStyleWord) continue;
      if (ValueParser.number(token) case final number?
          when number.number >= 1 && number.number <= 1000) {
        continue;
      }
      sizeIndex = index;
      break;
    }
    if (sizeIndex < 0) return null;
    final size = _fontSize(tokens[sizeIndex].toLowerCase());
    if (size == null) return null;
    var next = sizeIndex + 1;
    CssValue lineHeight = CssValue.normal;
    if (next + 1 < tokens.length && tokens[next] == '/') {
      final parsed = _lineHeight(tokens[next + 1].toLowerCase());
      if (parsed == null) return null;
      lineHeight = parsed;
      next += 2;
    }
    if (next >= tokens.length) return null;
    final family = _family(tokens.sublist(next).join(' '));
    if (family == null) return null;
    CssValue style = const CssValue.keyword(Kw.normal);
    CssValue weight = const CssValue.number(400);
    for (final token in tokens.take(sizeIndex)) {
      switch (token.toLowerCase()) {
        case 'italic':
          style = const CssValue.keyword(Kw.italic);
        case 'oblique':
          style = const CssValue.keyword(Kw.oblique);
        case 'bold':
          weight = const CssValue.number(700);
        case 'bolder':
          weight = const CssValue.keyword(Kw.bolder);
        case 'lighter':
          weight = const CssValue.keyword(Kw.lighter);
        default:
          if (ValueParser.number(token) case final number?) weight = number;
      }
    }
    return [
      (prop: Prop.fontStyle, value: style),
      (prop: Prop.fontWeight, value: weight),
      (prop: Prop.fontSize, value: size),
      (prop: Prop.lineHeight, value: lineHeight),
      (prop: Prop.fontFamily, value: family),
    ];
  }
}

/// Bit flags of `text-decoration-line`.
abstract final class DecorationLine {
  static const int underline = 1;
  static const int lineThrough = 2;
  static const int overline = 4;
}
