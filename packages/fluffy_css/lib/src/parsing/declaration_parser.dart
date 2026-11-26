import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/grammar/grammar.dart';
import 'package:fluffy_css/src/values/values.dart';

/// One longhand assignment produced by a declaration.
typedef LonghandValue = ({int prop, CssValue value});

/// Validates declaration values against each property's grammar and expands
/// shorthands (`margin`, `border`, `flex`, `font`, ...) into longhands.
final class DeclarationParser {
  /// A parser for HTML pages, which reads every property the engine knows.
  DeclarationParser(this.atoms)
    : _layout = const _LayoutGrammar(),
      _checks = PropertyChecks.all;

  /// A parser for SVG documents shown on their own. It reads what SVG
  /// drawing and text read and leaves out the shorthands and value forms
  /// only box layout, scrolling and animation read (`margin`, `border`,
  /// `grid`, `flex`, `animation`, `list-style`, ...): their declarations are
  /// dropped, and an app that styles only such documents leaves their code
  /// out. The values of the longhands only those read go unchecked.
  DeclarationParser.svg(this.atoms)
    : _layout = null,
      _checks = PropertyChecks.drawing;

  final AtomTable atoms;

  /// The definitions values are checked against.
  final PropertyChecks _checks;

  /// The layout grammar; `null` for [DeclarationParser.svg].
  final _LayoutGrammar? _layout;

  /// Whether the last [expand] reached a form [DeclarationParser.svg]
  /// leaves out.
  var _leftOut = false;

  /// The layout grammar, noting when there is none.
  _LayoutGrammar? get _layoutGrammar {
    if (_layout == null) _leftOut = true;
    return _layout;
  }

  /// Whether `@supports` holds for `name: raw`: the declaration parses, or
  /// it is one of the forms [DeclarationParser.svg] leaves out, which an
  /// SVG document's `@supports` takes as supported, as the HTML parser
  /// supports what it reads.
  bool supports(String name, String raw) {
    _leftOut = false;
    return expand(name, raw) != null || _leftOut;
  }

  static const Set<String> _globals = {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
  };

  /// Flow-relative properties as they stand in horizontal lines from the
  /// left; the cascade turns them to the element's writing mode and
  /// direction (see [isLogical]).
  static const Map<String, String> _logical = {
    'grid-gap': 'gap',
    'grid-row-gap': 'row-gap',
    'grid-column-gap': 'column-gap',
    'margin-inline-start': 'margin-left',
    'margin-inline-end': 'margin-right',
    'margin-block-start': 'margin-top',
    'margin-block-end': 'margin-bottom',
    'padding-inline-start': 'padding-left',
    'padding-inline-end': 'padding-right',
    'padding-block-start': 'padding-top',
    'padding-block-end': 'padding-bottom',
    'inset-inline-start': 'left',
    'inset-inline-end': 'right',
    'inset-block-start': 'top',
    'inset-block-end': 'bottom',
    'border-inline-start': 'border-left',
    'border-inline-end': 'border-right',
    'border-block-start': 'border-top',
    'border-block-end': 'border-bottom',
    'border-inline-start-width': 'border-left-width',
    'border-inline-end-width': 'border-right-width',
    'border-block-start-width': 'border-top-width',
    'border-block-end-width': 'border-bottom-width',
    'border-inline-start-style': 'border-left-style',
    'border-inline-end-style': 'border-right-style',
    'border-block-start-style': 'border-top-style',
    'border-block-end-style': 'border-bottom-style',
    'border-inline-start-color': 'border-left-color',
    'border-inline-end-color': 'border-right-color',
    'border-block-start-color': 'border-top-color',
    'border-block-end-color': 'border-bottom-color',
    'inline-size': 'width',
    'block-size': 'height',
    'min-inline-size': 'min-width',
    'max-inline-size': 'max-width',
    'min-block-size': 'min-height',
    'max-block-size': 'max-height',
    'border-start-start-radius': 'border-top-left-radius',
    'border-start-end-radius': 'border-top-right-radius',
    'border-end-end-radius': 'border-bottom-right-radius',
    'border-end-start-radius': 'border-bottom-left-radius',
  };

  /// Whether the property [name] is flow-relative, set on the sides and
  /// axes of the element's lines rather than of the page: the inline and
  /// block margins, paddings, borders, insets, sizes and corners.
  static bool isLogical(String name) {
    final property = name.trim().toLowerCase();
    if (_logicalSizes.contains(property)) return true;
    if (_logicalCorners.contains(property)) return true;
    return (property.contains('-inline') || property.contains('-block')) &&
        _logicalGroups.any(property.startsWith);
  }

  static const Set<String> _logicalSizes = {
    'inline-size',
    'block-size',
    'min-inline-size',
    'max-inline-size',
    'min-block-size',
    'max-block-size',
  };

  static const Set<String> _logicalCorners = {
    'border-start-start-radius',
    'border-start-end-radius',
    'border-end-end-radius',
    'border-end-start-radius',
  };

  static const List<String> _logicalGroups = [
    'margin-',
    'padding-',
    'border-',
    'inset-',
  ];

  /// Longhands the engine keeps for itself, which no page may write.
  static const String _internal = '-internal-';

  /// Whether [name] is a property this parser reads, a shorthand or a
  /// vendor spelling of one included.
  bool knows(String name) {
    final property = name.trim().toLowerCase();
    if (property.startsWith(_internal)) return false;
    if (PropertyTable.idOf(property) >= 0) return true;
    if (PropertyGrammar.checkedOnly.contains(property)) return true;
    if (_logical.containsKey(property)) return true;
    if (property == 'white-space' || property == 'text-wrap') return true;
    if (property == _whiteSpaceCollapse) return true;
    if (property == 'word-wrap') return true;
    if (property == '-webkit-column-break-inside') return true;
    if (_positionAxes.containsKey(property)) return true;
    if (property.startsWith('-webkit-') && property.length > 8) {
      return knows(property.substring(8));
    }
    return _longhandsOf(property).isNotEmpty;
  }

  /// The properties that set one axis of a position, which the engine keeps
  /// whole, and the axis each sets.
  static const Map<String, (int, String)> _positionAxes = {
    'background-position-x': (Prop.backgroundPosition, 'x'),
    'background-position-y': (Prop.backgroundPosition, 'y'),
    'mask-position-x': (Prop.maskPosition, 'x'),
    'mask-position-y': (Prop.maskPosition, 'y'),
  };

  /// The longhands for `name: raw`, or `null` when the property is unknown or
  /// the value is invalid, in which case the declaration is ignored.
  List<LonghandValue>? expand(String name, String raw) {
    var property = name.trim().toLowerCase();
    if (property.startsWith(_internal)) return null;
    final written = property;
    // Vendor-prefixed spellings of properties the engine knows.
    if (property.startsWith('-webkit-') &&
        (property.startsWith('-webkit-mask') ||
            property == '-webkit-box-shadow' ||
            property == '-webkit-transform' ||
            property == '-webkit-border-radius' ||
            property == '-webkit-flex' ||
            property == '-webkit-background-clip' ||
            property == '-webkit-border-image' ||
            property == '-webkit-backdrop-filter' ||
            property == '-webkit-filter' ||
            property == '-webkit-user-select' ||
            property == '-webkit-hyphens' ||
            property == '-webkit-appearance' ||
            property == '-webkit-box-sizing' ||
            property == '-webkit-box-decoration-break' ||
            property.startsWith('-webkit-column-rule'))) {
      property = property.substring(8);
    }
    // The legacy spellings' `avoid` is `break-inside: avoid`.
    if (property == 'page-break-inside' ||
        property == '-webkit-column-break-inside') {
      property = 'break-inside';
    }
    // `word-wrap` is the legacy name of `overflow-wrap`.
    if (property == 'word-wrap') property = 'overflow-wrap';
    property = _logical[property] ?? property;
    var value = raw.trim();
    if (value.isEmpty) return null;
    // Cursor images are not drawn; the keyword after them stands in.
    if (property == 'cursor' && value.contains(',')) {
      value = value.substring(value.lastIndexOf(',') + 1).trim();
    }
    if (property == 'scrollbar-gutter') value = _scrollbarGutter(value);
    // The `-webkit-` spelling names its operators as Porter-Duff ones.
    if (written == '-webkit-mask-composite') value = _webkitComposite(value);
    // `auto` lets a box keep the size it last had; a box here has had none
    // yet, so the length after it stands.
    if (_intrinsicSizes.contains(property)) value = _withoutAuto(value);
    final global = value.toLowerCase();
    if (_globals.contains(global)) {
      if (PropertyGrammar.checkedOnly.contains(property)) return const [];
      return _global(property, global);
    }
    if (_positionAxes[property] case final axis?) {
      return _layoutGrammar?.positionAxis(this, axis, value);
    }
    if (property == _whiteSpaceCollapse) return _collapse(value);
    final checked = switch (_checks.covers(written)) {
      true => written,
      false => property,
    };
    if (!_checks.accepts(checked, value)) return null;
    // A property that is checked but drawn as nothing has no longhands.
    if (PropertyGrammar.checkedOnly.contains(property)) return const [];
    if (property == 'white-space') return _whiteSpace(value);
    final direct = PropertyTable.idOf(property);
    if (_layout case final box?) {
      if (property == 'text-indent') return box.textIndent(this, value);
      if (_verticalRadii[direct] case final vertical?) {
        return box.cornerRadiusPair(this, direct, vertical, value);
      }
      if (direct == Prop.borderSpacing) return box.borderSpacing(this, value);
      if (direct == Prop.borderImage) return box.borderImage(this, value);
    }
    if (direct >= 0) {
      final parsed = _longhand(direct, value);
      if (parsed == null) return null;
      return [(prop: direct, value: parsed)];
    }
    return _shorthand(property, value);
  }

  /// `border-image`: the whole value, which is drawn from, and its outset,
  /// the third of its parts between slashes, which `border-image-outset`
  /// sets alone and the shorthand sets back to none when it has none.
  List<LonghandValue>? _borderImage(String value) {
    final parsed = _longhand(Prop.borderImage, value);
    if (parsed == null) return null;
    final parts = _slashParts(value);
    final outset = switch (parts.length > 2) {
      true => parts[2].trim(),
      false => '',
    };
    return [
      (prop: Prop.borderImage, value: parsed),
      (
        prop: Prop.borderImageOutset,
        value: switch (outset.isEmpty) {
          true => CssValue.none,
          false => _rawValue(outset),
        },
      ),
    ];
  }

  /// [value] cut at the slashes outside parentheses and quotes.
  static List<String> _slashParts(String value) {
    final parts = <String>[];
    var depth = 0;
    String? quote;
    var from = 0;
    for (var index = 0; index < value.length; index++) {
      final char = value[index];
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '(':
          depth++;
        case ')':
          depth--;
        case '/' when depth == 0:
          parts.add(value.substring(from, index));
          from = index + 1;
      }
    }
    parts.add(value.substring(from));
    return parts;
  }

  /// `contain-intrinsic-size`: the width and the height, one value for
  /// both or one each, `none` or a length.
  List<LonghandValue>? _containIntrinsicSize(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    final parsed = [
      for (final token in tokens)
        switch (token.toLowerCase()) {
          'none' => CssValue.none,
          _ => ValueParser.length(token),
        },
    ];
    final width = parsed.first;
    final height = parsed.last;
    if (width == null || height == null) return null;
    return [
      (prop: Prop.containIntrinsicWidth, value: width),
      (prop: Prop.containIntrinsicHeight, value: height),
    ];
  }

  /// The properties that give a box that contains its size a size.
  static const Set<String> _intrinsicSizes = {
    'contain-intrinsic-size',
    'contain-intrinsic-width',
    'contain-intrinsic-height',
  };

  /// [value] with each `auto` before a length left out.
  static String _withoutAuto(String value) => value
      .split(RegExp(r'\s+'))
      .where((word) => word.toLowerCase() != 'auto')
      .join(' ');

  /// `scrollbar-gutter: stable both-edges`, in either order, as the one
  /// keyword the property's longhand keeps.
  static String _scrollbarGutter(String value) {
    final words = value.toLowerCase().split(RegExp(r'\s+'));
    final bothEdges =
        words.length == 2 &&
        words.contains('stable') &&
        words.contains('both-edges');
    return switch (bothEdges) {
      true => 'stable-both-edges',
      false => value,
    };
  }

  /// `text-indent`: its length, and its `hanging` and `each-line` keywords
  /// in a longhand of their own.
  List<LonghandValue>? _textIndent(String value) {
    final (length, bits) = TextIndentMode.split(value) ?? (value, -1);
    if (bits < 0) return null;
    final parsed = _longhand(Prop.textIndent, length);
    if (parsed == null) return null;
    return [
      (prop: Prop.textIndent, value: parsed),
      (prop: Prop.textIndentMode, value: CssValue.flags(bits)),
    ];
  }

  /// `white-space`, which also sets whether lines wrap, so a `text-wrap`
  /// before or after it in the cascade is weighed against it.
  List<LonghandValue>? _whiteSpace(String value) {
    final parsed = _longhand(Prop.whiteSpace, value);
    if (parsed == null) return _whiteSpaceParts(value);
    final keepsOneLine = switch (parsed.kind) {
      ValueKind.keyword => switch (parsed.number.toInt()) {
        Kw.nowrap || Kw.pre => true,
        _ => false,
      },
      _ => false,
    };
    return [
      (prop: Prop.whiteSpace, value: parsed),
      (
        prop: Prop.textWrapMode,
        value: switch (keepsOneLine) {
          true => const CssValue.keyword(Kw.nowrap),
          false => const CssValue.keyword(Kw.wrap),
        },
      ),
    ];
  }

  /// `white-space` written as what it is a shorthand of: how spaces and
  /// breaks are collapsed and whether lines wrap, either of them left out.
  List<LonghandValue>? _whiteSpaceParts(String value) {
    String? collapse;
    String? wrap;
    for (final token in ValueParser.tokens(value.toLowerCase())) {
      switch (token) {
        case 'collapse' || 'preserve' || 'preserve-breaks' || 'break-spaces'
            when collapse == null:
          collapse = token;
        case 'wrap' || 'nowrap' when wrap == null:
          wrap = token;
        case _:
          return null;
      }
    }
    if (collapse == null && wrap == null) return null;
    final oneLine = wrap == 'nowrap';
    final keyword = switch (collapse) {
      'preserve' when oneLine => Kw.pre,
      'preserve' => Kw.preWrap,
      'preserve-breaks' => Kw.preLine,
      'break-spaces' => Kw.breakSpaces,
      _ when oneLine => Kw.nowrap,
      _ => Kw.normal,
    };
    return [
      (prop: Prop.whiteSpace, value: CssValue.keyword(keyword)),
      (
        prop: Prop.textWrapMode,
        value: CssValue.keyword(switch (oneLine) {
          true => Kw.nowrap,
          false => Kw.wrap,
        }),
      ),
    ];
  }

  /// `text-wrap`: whether lines wrap, how their breaks are chosen, or both.
  List<LonghandValue>? _textWrap(List<String> tokens) {
    CssValue? mode;
    CssValue? style;
    for (final token in tokens) {
      final keyword = Kw.byName[token.toLowerCase()];
      switch (keyword) {
        case Kw.wrap || Kw.nowrap when mode == null:
          mode = CssValue.keyword(keyword ?? Kw.wrap);
        case Kw.auto || Kw.balance || Kw.pretty || Kw.stable when style == null:
          style = CssValue.keyword(keyword ?? Kw.auto);
        case _:
          return null;
      }
    }
    if (mode == null && style == null) return null;
    return [
      (prop: Prop.textWrapMode, value: mode ?? const CssValue.keyword(Kw.wrap)),
      (
        prop: Prop.textWrapStyle,
        value: style ?? const CssValue.keyword(Kw.auto),
      ),
    ];
  }

  static const String _whiteSpaceCollapse = 'white-space-collapse';

  /// `white-space-collapse`: how spaces and breaks collapse, written to
  /// `white-space` as the keyword that collapses so and wraps; whether lines
  /// wrap stays with `text-wrap-mode`, which `ComputedStyle.whiteSpace`
  /// weighs against it.
  List<LonghandValue>? _collapse(String value) {
    final keyword = switch (value.toLowerCase()) {
      'collapse' => Kw.normal,
      'preserve' => Kw.preWrap,
      'preserve-breaks' => Kw.preLine,
      'break-spaces' => Kw.breakSpaces,
      _ => null,
    };
    if (keyword == null) return null;
    return [(prop: Prop.whiteSpace, value: CssValue.keyword(keyword))];
  }

  List<LonghandValue>? _global(String property, String keyword) {
    final value = switch (keyword) {
      'inherit' => CssValue.inherit,
      'initial' => CssValue.initial,
      'revert' => CssValue.revert,
      'revert-layer' => CssValue.revertLayer,
      _ => CssValue.unsetKeyword,
    };
    if (property == 'white-space') {
      return [
        (prop: Prop.whiteSpace, value: value),
        (prop: Prop.textWrapMode, value: value),
      ];
    }
    if (property == _whiteSpaceCollapse) {
      return [(prop: Prop.whiteSpace, value: value)];
    }
    if (property == 'text-indent') {
      return [
        (prop: Prop.textIndent, value: value),
        (prop: Prop.textIndentMode, value: value),
      ];
    }
    final direct = PropertyTable.idOf(property);
    final longhands = switch (direct >= 0) {
      true => [direct, ?_verticalRadii[direct], ?_verticalSpacing[direct]],
      false => _longhandsOf(property),
    };
    if (longhands.isEmpty) return null;
    return [for (final id in longhands) (prop: id, value: value)];
  }

  /// The longhands the shorthand [name] sets, in property ids; empty for a
  /// longhand or an unknown name.
  static List<int> longhandsOf(String name) =>
      _longhandsOf(name.trim().toLowerCase());

  static List<int> _longhandsOf(String shorthand) =>
      _longhandIds[shorthand] ?? const [];

  /// The longhands of each shorthand, by name. Kept as data rather than a
  /// switch that builds the lists on every call, which compiled to many
  /// times the size.
  static const Map<String, List<String>> _longhandNames = {
    'margin': ['margin-top', 'margin-right', 'margin-bottom', 'margin-left'],
    'padding': [
      'padding-top',
      'padding-right',
      'padding-bottom',
      'padding-left',
    ],
    'scroll-padding': [
      'scroll-padding-top',
      'scroll-padding-right',
      'scroll-padding-bottom',
      'scroll-padding-left',
    ],
    'scroll-margin': [
      'scroll-margin-top',
      'scroll-margin-right',
      'scroll-margin-bottom',
      'scroll-margin-left',
    ],
    'inset': ['top', 'right', 'bottom', 'left'],
    'margin-inline': ['margin-left', 'margin-right'],
    'inset-inline': ['left', 'right'],
    'inset-block': ['top', 'bottom'],
    'position-try': ['position-try-order', 'position-try-fallbacks'],
    'border-inline': [
      'border-left-width',
      'border-left-style',
      'border-left-color',
      'border-right-width',
      'border-right-style',
      'border-right-color',
    ],
    'border-block': [
      'border-top-width',
      'border-top-style',
      'border-top-color',
      'border-bottom-width',
      'border-bottom-style',
      'border-bottom-color',
    ],
    'border-inline-width': ['border-left-width', 'border-right-width'],
    'border-inline-style': ['border-left-style', 'border-right-style'],
    'border-inline-color': ['border-left-color', 'border-right-color'],
    'border-block-width': ['border-top-width', 'border-bottom-width'],
    'border-block-style': ['border-top-style', 'border-bottom-style'],
    'border-block-color': ['border-top-color', 'border-bottom-color'],
    'margin-block': ['margin-top', 'margin-bottom'],
    'padding-inline': ['padding-left', 'padding-right'],
    'padding-block': ['padding-top', 'padding-bottom'],
    'border-width': [
      'border-top-width',
      'border-right-width',
      'border-bottom-width',
      'border-left-width',
    ],
    'border-style': [
      'border-top-style',
      'border-right-style',
      'border-bottom-style',
      'border-left-style',
    ],
    'border-color': [
      'border-top-color',
      'border-right-color',
      'border-bottom-color',
      'border-left-color',
    ],
    'border': [
      'border-top-width',
      'border-top-style',
      'border-top-color',
      'border-right-width',
      'border-right-style',
      'border-right-color',
      'border-bottom-width',
      'border-bottom-style',
      'border-bottom-color',
      'border-left-width',
      'border-left-style',
      'border-left-color',
    ],
    'border-top': ['border-top-width', 'border-top-style', 'border-top-color'],
    'border-right': [
      'border-right-width',
      'border-right-style',
      'border-right-color',
    ],
    'border-bottom': [
      'border-bottom-width',
      'border-bottom-style',
      'border-bottom-color',
    ],
    'border-left': [
      'border-left-width',
      'border-left-style',
      'border-left-color',
    ],
    'background': [
      'background-color',
      'background-image',
      'background-position',
      'background-size',
      'background-repeat',
      'background-attachment',
      'background-origin',
      'background-clip',
    ],
    'outline': ['outline-width', 'outline-style', 'outline-color'],
    'column-rule': [
      'column-rule-width',
      'column-rule-style',
      'column-rule-color',
    ],
    'mask': [
      'mask-image',
      'mask-position',
      'mask-size',
      'mask-repeat',
      'mask-origin',
      'mask-clip',
      'mask-composite',
    ],
    'animation': [
      'animation-name',
      'animation-duration',
      'animation-timing-function',
      'animation-delay',
      'animation-iteration-count',
      'animation-direction',
      'animation-fill-mode',
      'animation-play-state',
      'animation-timeline',
      'animation-range-start',
      'animation-range-end',
    ],
    'transition': [
      'transition-property',
      'transition-duration',
      'transition-timing-function',
      'transition-delay',
    ],
    'grid-column': ['grid-column-start', 'grid-column-end'],
    'grid-row': ['grid-row-start', 'grid-row-end'],
    'grid-area': [
      'grid-row-start',
      'grid-column-start',
      'grid-row-end',
      'grid-column-end',
    ],
    'grid-template': [
      'grid-template-rows',
      'grid-template-columns',
      'grid-template-areas',
    ],
    'grid': [
      'grid-template-rows',
      'grid-template-columns',
      'grid-template-areas',
      'grid-auto-rows',
      'grid-auto-columns',
      'grid-auto-flow',
    ],
    'container': ['container-name', 'container-type'],
    'place-items': ['align-items', 'justify-items'],
    'place-self': ['align-self', 'justify-self'],
    'place-content': ['align-content', 'justify-content'],
    'flex': ['flex-grow', 'flex-shrink', 'flex-basis'],
    'flex-flow': ['flex-direction', 'flex-wrap'],
    'gap': ['row-gap', 'column-gap'],
    'columns': ['column-width', 'column-count'],
    'overflow': ['overflow-x', 'overflow-y'],
    'text-wrap': ['text-wrap-mode', 'text-wrap-style'],
    'text-decoration': [
      'text-decoration-line',
      'text-decoration-color',
      'text-decoration-style',
      'text-decoration-thickness',
    ],
    'list-style': [
      'list-style-type',
      'list-style-position',
      'list-style-image',
    ],
    'contain-intrinsic-size': [
      'contain-intrinsic-width',
      'contain-intrinsic-height',
    ],
    'font': [
      'font-style',
      'font-weight',
      'font-size',
      'line-height',
      'font-family',
      'font-variant-caps',
      'font-variant-numeric',
      'font-variant-ligatures',
      'font-kerning',
    ],
    'font-variant': [
      'font-variant-caps',
      'font-variant-numeric',
      'font-variant-ligatures',
    ],
  };

  static final Map<String, List<int>> _longhandIds = {
    for (final MapEntry(:key, :value) in _longhandNames.entries)
      key: [for (final name in value) PropertyTable.idOf(name)],
    'all': [
      for (var id = 0; id < Prop.count; id++)
        if (id != Prop.direction && id != Prop.unicodeBidi) id,
    ],
    'border-radius': [
      for (final corner in const [
        'border-top-left-radius',
        'border-top-right-radius',
        'border-bottom-right-radius',
        'border-bottom-left-radius',
      ])
        PropertyTable.idOf(corner),
      ..._verticalRadii.values,
    ],
    for (final MapEntry(:key, :value) in TimelineValues.longhands.entries)
      key: [for (final name in value) PropertyTable.idOf(name)],
  };

  CssValue? _longhand(int prop, String raw) {
    final info = PropertyTable.infos[prop];
    final source = raw.trim();
    // `safe` stays on the keyword of the position, as a flag beside it.
    final safe =
        _safeAlignments.contains(prop) &&
        source.toLowerCase().startsWith('safe ');
    if (safe) return _layoutGrammar?.safeAlignment(this, prop, source);
    final text = _alias(info.name, source.toLowerCase()) ?? source;
    final lower = text.toLowerCase();
    // Insets and sizes placed against an anchor are worked out by layout,
    // once the anchor is laid out.
    final anchored = _anchorProps.contains(prop) && _holdsAnchor(lower);
    if (anchored) return _rawValue(text);
    if (prop == Prop.fontVariationSettings) {
      return _fontVariationSettings(text);
    }
    if (prop == Prop.fontFeatureSettings) return _fontFeatureSettings(text);
    if (prop == Prop.touchAction) {
      return _layoutGrammar?.touchAction(this, lower);
    }
    if (_cornerRadii.contains(prop)) {
      return _layoutGrammar?.cornerRadius(this, text);
    }
    final individualTransform =
        prop == Prop.translate || prop == Prop.rotate || prop == Prop.scale;
    if (individualTransform && lower == 'none') return CssValue.none;
    if (prop == Prop.listStyleType) {
      if (_layout?.listMarker(this, info, text, lower) case final marker?) {
        return marker;
      }
    }
    // A height of these sizes to its content, as `auto` does, but is not
    // stretched between insets.
    if (prop == Prop.width || prop == Prop.height) {
      switch (lower) {
        case 'min-content' || 'max-content' || 'fit-content':
          return CssValue.keyword(Kw.byName[lower] ?? Kw.auto);
      }
    }
    if (_intrinsicLimits.contains(prop)) {
      switch (lower) {
        case 'min-content' || 'max-content' || 'fit-content':
          // Across, the box is limited to its content's width; along, a
          // block's height is its content's: as a minimum it keeps a box
          // set to a height from cutting its content, as a maximum it
          // limits nothing.
          final keeps =
              prop == Prop.minWidth ||
              prop == Prop.maxWidth ||
              prop == Prop.minHeight;
          if (keeps) return CssValue.keyword(Kw.byName[lower] ?? Kw.auto);
          return CssValue.none;
      }
    }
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
      case Grammar.keywordOrLength:
        if (Kw.byName[lower] case final keyword?) {
          if (info.keywords case final allowed?
              when !allowed.contains(keyword)) {
            return null;
          }
          return CssValue.keyword(keyword);
        }
        return _firstOnly(text, (token) => ValueParser.length(token));
      case Grammar.lengthNonNegative:
        if (lower == 'normal' && _gaps.contains(info.name)) {
          return CssValue.normal;
        }
        return _firstOnly(
          text,
          (token) => _nonNegative(ValueParser.length(token)),
        );
      case Grammar.lengthAuto:
        final isSize =
            prop == Prop.width ||
            prop == Prop.height ||
            _intrinsicLimits.contains(prop);
        final stretches = isSize && _stretches.contains(lower);
        if (lower == 'auto' || stretches) return CssValue.auto;
        // A sum that comes out negative is clamped once resolved; only a
        // plain negative length is no size.
        final plain = !lower.contains('(');
        return _firstOnly(
          text,
          (token) => switch (isSize && plain) {
            true => _nonNegative(ValueParser.length(token)),
            false => ValueParser.length(token),
          },
        );
      case Grammar.lengthNone:
        if (lower == 'none' || _stretches.contains(lower)) return CssValue.none;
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
        if (number == null) return null;
        if (number.number >= 0) return number;
        return _clampedMath(lower, number);
      case Grammar.integer:
        final number = ValueParser.number(text);
        if (number == null) return null;
        return _wholeNumber(lower, number);
      case Grammar.integerAuto:
        if (lower == 'auto') return CssValue.auto;
        final number = ValueParser.number(text);
        if (number == null) return null;
        return _wholeNumber(lower, number);
      case Grammar.integerNone:
        if (lower == 'none') return CssValue.none;
        final number = ValueParser.number(text);
        if (number == null) return null;
        final whole = _wholeNumber(lower, number);
        if (whole == null || whole.number < 1) return null;
        return whole;
      case Grammar.opacity:
        return _opacity(text);
      case Grammar.color:
        // A colour property may take keywords of its own, as accent-color
        // takes `auto`.
        if (info.keywords case final allowed?) {
          if (Kw.byName[lower] case final keyword?
              when allowed.contains(keyword)) {
            return CssValue.keyword(keyword);
          }
        }
        return ValueParser.color(text);
      case Grammar.fontSize:
        return _fontSize(lower);
      case Grammar.fontWeight:
        return _fontWeight(lower);
      case Grammar.lineHeight:
        return _lineHeight(lower);
      case Grammar.letterSpacing:
        if (lower == 'normal') return const CssValue.keyword(Kw.normal);
        return ValueParser.length(text);
      case Grammar.tabSize:
        final number = ValueParser.number(text);
        if (number != null) {
          if (number.number >= 0) return number;
          return _clampedMath(text.toLowerCase(), number);
        }
        return _nonNegative(ValueParser.length(text));
      case Grammar.family:
        return _family(text);
      case Grammar.decorationLine:
        return _decorationLine(lower);
      case Grammar.colorScheme:
        return _colorScheme(text);
      case Grammar.flexBasis:
        return _layoutGrammar?.flexBasis(this, lower);
      case Grammar.raw when _timelineProps.contains(prop):
        return _layoutGrammar?.timeline(this, info.name, source);
      case Grammar.raw:
        return _rawValue(text);
      case Grammar.paint:
        return _paint(text);
      case Grammar.svgLength:
        return _svgLength(text);
    }
  }

  /// The properties of scroll-driven animations, whose names keep their
  /// case and whose values are kept as Chrome writes them.
  static const Set<int> _timelineProps = {
    Prop.animationTimeline,
    Prop.animationRangeStart,
    Prop.animationRangeEnd,
    Prop.scrollTimelineName,
    Prop.scrollTimelineAxis,
    Prop.viewTimelineName,
    Prop.viewTimelineAxis,
    Prop.viewTimelineInset,
    Prop.timelineScope,
  };

  static final RegExp _counterStyleName = RegExp(
    r'^(?:--|-?[a-z_])[a-z0-9_-]*$',
  );

  static const Set<int> _cornerRadii = {
    Prop.borderTopLeftRadius,
    Prop.borderTopRightRadius,
    Prop.borderBottomRightRadius,
    Prop.borderBottomLeftRadius,
  };

  /// The longhand keeping the vertical radius of each corner.
  static const Map<int, int> _verticalRadii = {
    Prop.borderTopLeftRadius: Prop.borderTopLeftRadiusY,
    Prop.borderTopRightRadius: Prop.borderTopRightRadiusY,
    Prop.borderBottomRightRadius: Prop.borderBottomRightRadiusY,
    Prop.borderBottomLeftRadius: Prop.borderBottomLeftRadiusY,
  };

  /// The longhand keeping a table's vertical border spacing.
  static const Map<int, int> _verticalSpacing = {
    Prop.borderSpacing: Prop.borderSpacingY,
  };

  /// `border-spacing`: one length for both directions, or the horizontal
  /// then the vertical one, the vertical `auto` when it is the horizontal.
  List<LonghandValue>? _borderSpacing(String text) {
    final tokens = ValueParser.tokens(text);
    final lengths = [
      for (final token in tokens) _nonNegative(ValueParser.length(token)),
    ];
    final (horizontal, vertical) = switch (lengths) {
      [final across?] => (across, CssValue.auto),
      [final across?, final down?] => (across, down),
      _ => (null, null),
    };
    if (horizontal == null || vertical == null) return null;
    return [
      (prop: Prop.borderSpacing, value: horizontal),
      (prop: Prop.borderSpacingY, value: vertical),
    ];
  }

  /// A corner's horizontal radius, of the one or two lengths it is given.
  CssValue? _cornerRadius(String text) => _cornerLengths(text)?.$1;

  /// A corner's radii: one length for a circle, or two for an ellipse, the
  /// vertical one `auto` for a circle.
  (CssValue, CssValue)? _cornerLengths(String text) {
    final tokens = ValueParser.tokens(text);
    if (tokens.isEmpty || tokens.length > 2) return null;
    final radii = [
      for (final token in tokens) _nonNegative(ValueParser.length(token)),
    ];
    return switch (radii) {
      [final horizontal?] => (horizontal, CssValue.auto),
      [final horizontal?, final vertical?] => (horizontal, vertical),
      _ => null,
    };
  }

  List<LonghandValue>? _cornerRadiusPair(
    int horizontal,
    int vertical,
    String text,
  ) {
    final radii = _cornerLengths(text);
    if (radii == null) return null;
    return [
      (prop: horizontal, value: radii.$1),
      (prop: vertical, value: radii.$2),
    ];
  }

  static const Set<int> _intrinsicLimits = {
    Prop.minWidth,
    Prop.minHeight,
    Prop.maxWidth,
    Prop.maxHeight,
  };

  /// Properties that may hold `anchor()` or `anchor-size()`.
  static const Set<int> _anchorProps = {
    Prop.top,
    Prop.right,
    Prop.bottom,
    Prop.left,
    Prop.width,
    Prop.height,
    Prop.minWidth,
    Prop.minHeight,
    Prop.maxWidth,
    Prop.maxHeight,
    Prop.marginTop,
    Prop.marginRight,
    Prop.marginBottom,
    Prop.marginLeft,
  };

  static bool _holdsAnchor(String lower) => AnchorFallbacks.holds(lower);

  /// A margin or inset of a shorthand: `auto`, a length, or one placed
  /// against an anchor, kept as written for layout.
  CssValue? _sideValue(String token) {
    final lower = token.toLowerCase();
    if (lower == 'auto') return CssValue.auto;
    if (_holdsAnchor(lower)) return _rawValue(token);
    return ValueParser.length(token);
  }

  /// The orders `position-try` may name before its fallbacks.
  static const Set<String> _tryOrders = {
    'normal',
    'most-width',
    'most-height',
    'most-block-size',
    'most-inline-size',
  };

  /// Sizes that fill the containing block, as `auto` does for a block.
  static const Set<String> _stretches = {
    'stretch',
    '-webkit-fill-available',
  };

  static const Set<String> _gaps = {'column-gap', 'row-gap'};

  /// The self-alignment properties whose `safe` the cascade keeps.
  static const Set<int> _safeAlignments = {
    Prop.alignSelf,
    Prop.justifySelf,
    Prop.alignItems,
    Prop.alignContent,
    Prop.justifyContent,
    Prop.justifyItems,
  };

  static const Set<String> _alignments = {
    'justify-content',
    'align-content',
    'align-items',
    'align-self',
    'justify-items',
    'justify-self',
  };

  /// Spellings browsers accept for [property] that mean a value this engine
  /// models, written that way; `null` when [lower] needs no change.
  String? _alias(String property, String lower) {
    switch (property) {
      case 'display':
        return _displayAlias(lower);
      case 'font-variant-caps':
        // Petite capitals are drawn as small ones, which is what a font
        // without them gets; the other two are not synthesized.
        return switch (lower) {
          'petite-caps' => 'small-caps',
          'all-petite-caps' => 'all-small-caps',
          'unicase' || 'titling-caps' => 'normal',
          _ => null,
        };
      case 'container-type':
        return _layout?.containerType(lower);
      case '-webkit-box-orient':
        return switch (lower) {
          'inline-axis' => 'horizontal',
          'block-axis' => 'vertical',
          _ => null,
        };
      case 'flex-wrap':
        return switch (lower) {
          'balance' => 'wrap',
          _ => null,
        };
      case 'overflow-x' || 'overflow-y':
        return switch (lower) {
          'overlay' => 'auto',
          _ => null,
        };
      case 'font-style':
        if (lower.startsWith('oblique ')) return 'oblique';
        return null;
      case 'cursor':
        final comma = lower.lastIndexOf(',');
        if (comma < 0) return null;
        return lower.substring(comma + 1).trim();
    }
    if (!_alignments.contains(property)) return null;
    final words = lower.split(RegExp(r'\s+'));
    if (words.length == 1 && lower == 'legacy') return 'normal';
    if (words.length != 2) return null;
    final [first, second] = words;
    return switch ((first, second)) {
      ('safe' || 'unsafe', final position) => position,
      ('first', 'baseline') => 'baseline',
      ('last', 'baseline') when !property.endsWith('content') =>
        'last-baseline',
      ('legacy', final position) => position,
      (final position, 'legacy') => position,
      _ => null,
    };
  }

  /// `normal | [ size | inline-size ] || scroll-state | anchored`: the
  /// kind of size containment this engine draws, which the state queries
  /// do not change. `null` when [lower] needs no change or is no value.
  static String? _containerType(String lower) {
    final words = lower.split(RegExp(r'\s+'));
    if (words.length == 1 &&
        const {'normal', 'size', 'inline-size'}.contains(lower)) {
      return null;
    }
    var size = '';
    var states = 0;
    for (final word in words) {
      switch (word) {
        case 'size' || 'inline-size' when size.isEmpty:
          size = word;
        case 'scroll-state' || 'anchored' when states == 0:
          states = 1;
        case _:
          return null;
      }
    }
    return switch (size.isEmpty) {
      true => 'normal',
      false => size,
    };
  }

  static const Set<String> _displayOutside = {'block', 'inline'};
  static const Set<String> _displayInside = {
    'flow',
    'flow-root',
    'flex',
    'grid',
    'table',
    'ruby',
    'math',
  };

  /// The one-keyword `display` for the two-keyword forms and the display
  /// types laid out as one this engine knows.
  static String? _displayAlias(String lower) {
    final single = switch (lower) {
      'ruby' || 'ruby-text' || 'math' => 'inline',
      'flow' => 'block',
      '-webkit-flex' => 'flex',
      '-webkit-inline-flex' => 'inline-flex',
      'table-column' || 'table-column-group' => 'none',
      _ => null,
    };
    if (single != null) return single;
    final words = lower.split(RegExp(r'\s+'));
    if (words.length < 2) return null;
    // An outside type, an inside type and `list-item`, each at most once and
    // in any order; a list item has a flow inside.
    String? outside;
    String? inside;
    var listItem = false;
    for (final word in words) {
      switch (word) {
        case 'list-item' when !listItem:
          listItem = true;
        case _ when _displayOutside.contains(word) && outside == null:
          outside = word;
        case _ when _displayInside.contains(word) && inside == null:
          inside = word;
        case _:
          return _refused;
      }
    }
    final inline = outside == 'inline';
    if (listItem) {
      return switch ((inline, inside)) {
        (false, null || 'flow' || 'flow-root') => 'list-item',
        (true, null || 'flow') => 'inline',
        (true, 'flow-root') => 'inline-block',
        _ => _refused,
      };
    }
    if (outside == null || inside == null) return _refused;
    return switch ((inline, inside)) {
      (false, 'flow') => 'block',
      (true, 'flow') => 'inline',
      (false, 'flow-root') => 'flow-root',
      (true, 'flow-root') => 'inline-block',
      (false, 'flex') => 'flex',
      (true, 'flex') => 'inline-flex',
      (false, 'grid') => 'grid',
      (true, 'grid') => 'inline-grid',
      (_, 'table') => 'table',
      (true, 'ruby' || 'math') => 'inline',
      (false, 'ruby' || 'math') => 'block',
      _ => _refused,
    };
  }

  /// What an alias gives for a value that is no value, which no keyword of
  /// the property is.
  static const String _refused = 'invalid';

  CssValue? _paint(String text) {
    final lower = text.toLowerCase();
    if (lower == 'none') return CssValue.none;
    if (lower == 'currentcolor') return CssValue.currentColor;
    if (lower.startsWith('url(')) return _rawValue(text);
    // The paint of the element a `<use>` or a marker is drawn for, which
    // the renderer finds where it draws.
    if (lower == 'context-fill' || lower == 'context-stroke') {
      return _rawValue(lower);
    }
    return ValueParser.color(text);
  }

  static final RegExp _bareNumber = RegExp(
    r'^[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:e[+-]?\d+)?$',
  );

  CssValue? _svgLength(String text) {
    final lower = text.toLowerCase();
    final bare = switch (_bareNumber.hasMatch(lower)) {
      true => double.tryParse(lower),
      false => null,
    };
    if (bare != null) return CssValue.px(bare);
    // A number from a calculation is in user units, as a bare one is.
    if (MathFold.startsMath(lower)) {
      final result = MathFold.evaluate(lower);
      if (result != null && result.unit.isEmpty) {
        return CssValue.px(result.value.isNaN ? 0 : result.value);
      }
    }
    return _firstOnly(lower, (token) => ValueParser.length(token));
  }

  /// Whether [text] is one quoted CSS string.
  static bool _isString(String text) {
    if (text.length < 2) return false;
    final quote = text[0];
    if (quote != '"' && quote != "'") return false;
    return text.endsWith(quote) && ValueParser.tokens(text).length == 1;
  }

  /// A string value, kept as written with its quotes so it serializes back
  /// the same.
  CssValue _stringValue(String text) =>
      CssValue(ValueKind.atom, number: atoms.intern(text) * 1.0);

  static final RegExp _variationAxis = RegExp(
    r'''^\s*(["'])[\x20-\x7E]{4}\1\s+[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?\s*$''',
    caseSensitive: false,
  );

  /// `normal`, or axes as four-letter tags in quotes, each with a number.
  CssValue? _fontVariationSettings(String text) {
    if (text.toLowerCase() == 'normal') return CssValue.normal;
    for (final axis in text.split(',')) {
      if (!_variationAxis.hasMatch(axis)) return null;
    }
    return _rawValue(text);
  }

  static final RegExp _feature = RegExp(
    r'''^\s*(["'])([\x20-\x7E]{4})\1(?:\s+(on|off|[+-]?\d+))?\s*$''',
    caseSensitive: false,
  );

  /// `normal`, or features as four-letter tags in quotes, each with a whole
  /// number, `on` or `off`; kept as computed: by tag, the last of each tag,
  /// `1` left out and `off` as `0`.
  CssValue? _fontFeatureSettings(String text) {
    if (text.toLowerCase() == 'normal') return CssValue.normal;
    final features = <String, int>{};
    for (final item in text.split(',')) {
      final match = _feature.firstMatch(item);
      if (match == null) return null;
      final tag = match.group(2) ?? '';
      final value = switch (match.group(3)?.toLowerCase()) {
        null || 'on' => 1,
        'off' => 0,
        final number => int.tryParse(number) ?? 1,
      };
      features[tag] = value;
    }
    final tags = features.keys.toList()..sort();
    final written = [
      for (final tag in tags)
        switch (features[tag]) {
          1 => '"$tag"',
          final value => '"$tag" $value',
        },
    ];
    return _rawValue(written.join(', '));
  }

  CssValue _rawValue(String text) =>
      CssValue(ValueKind.atom, number: atoms.intern(_squashSpaces(text)) * 1.0);

  static final RegExp _spaceRun = RegExp(r'\s+');
  static final RegExp _space = RegExp(r'\s');

  /// [text] trimmed, each run of white space outside its quoted strings made
  /// one space; a string keeps its own, as `content: "\2022  "` needs the
  /// space after the one that ends the escape.
  static String _squashSpaces(String text) {
    if (!text.contains('"') && !text.contains("'")) {
      return text.replaceAll(_spaceRun, ' ').trim();
    }
    final out = StringBuffer();
    String? quote;
    var spaced = false;
    var index = 0;
    while (index < text.length) {
      final char = text[index];
      index++;
      if (quote != null) {
        out.write(char);
        if (char == r'\' && index < text.length) {
          out.write(text[index]);
          index++;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (_space.hasMatch(char)) {
        spaced = true;
        continue;
      }
      if (spaced && out.isNotEmpty) out.write(' ');
      spaced = false;
      out.write(char);
      if (char == '"' || char == "'") quote = char;
    }
    return out.toString();
  }

  CssValue? _firstOnly(String text, CssValue? Function(String) parse) {
    final tokens = ValueParser.tokens(text);
    if (tokens.length != 1) return null;
    return parse(tokens.first);
  }

  /// [value] unless it is negative whatever it is resolved against: a sum
  /// such as `calc(100vh - 98px)` may come out either way, and is clamped
  /// once resolved instead.
  static CssValue? _nonNegative(CssValue? value) {
    if (value == null) return null;
    final parts = [
      value.px,
      value.percent,
      value.em,
      value.rem,
      value.vw,
      value.vh,
      value.cqw,
      value.cqh,
      value.ch,
      value.ex,
    ];
    final negative =
        parts.any((part) => part < 0) && !parts.any((part) => part > 0);
    if (negative) return null;
    return value;
  }

  CssValue? _borderWidth(String lower) => switch (lower) {
    'thin' => const CssValue.px(1),
    'medium' => const CssValue.px(3),
    'thick' => const CssValue.px(5),
    _ => _nonNegative(ValueParser.length(lower)),
  };

  /// [number] as the whole number a property takes. A calculation is
  /// rounded to the nearest, halves up; a plain number must be whole.
  static CssValue? _wholeNumber(String lower, CssValue number) {
    final isWhole = number.number == number.number.truncateToDouble();
    if (isWhole) return number;
    if (!MathFold.startsMath(lower)) return null;
    return CssValue.number((number.number + 0.5).floorToDouble());
  }

  /// A negative [number] from a calculation for a property that takes none:
  /// it is valid and works as 0. A negative plain number is no value.
  static CssValue? _clampedMath(String lower, CssValue number) {
    if (!MathFold.startsMath(lower)) return null;
    return const CssValue.number(0);
  }

  CssValue? _opacity(String text) {
    if (text.endsWith('%')) {
      final percent = double.tryParse(text.substring(0, text.length - 1));
      if (percent == null) return null;
      return CssValue.number((percent / 100).clamp(0.0, 1.0));
    }
    if (MathFold.startsMath(text.toLowerCase())) {
      final result = MathFold.evaluate(text.toLowerCase());
      if (result != null && result.unit == '%') {
        final share = result.value / 100;
        return CssValue.number(share.isNaN ? 0 : share.clamp(0.0, 1.0));
      }
    }
    final number = ValueParser.number(text);
    if (number == null) return null;
    return CssValue.number(number.number.clamp(0.0, 1.0));
  }

  CssValue? _fontSize(String lower) {
    // The size of a formula grows and shrinks by its depth in the formula,
    // and at the top it is the size of the parent.
    if (lower == 'math') return const CssValue(ValueKind.length, em: 1);
    // A keyword's size is kept with its index, which picks its size again
    // for a monospace family.
    switch (lower) {
      case 'xx-small':
        return const CssValue(ValueKind.length, px: 9, number: 1);
      case 'x-small':
        return const CssValue(ValueKind.length, px: 10, number: 2);
      case 'small':
        return const CssValue(ValueKind.length, px: 13, number: 3);
      case 'medium':
        return const CssValue(ValueKind.length, px: 16, number: 4);
      case 'large':
        return const CssValue(ValueKind.length, px: 18, number: 5);
      case 'x-large':
        return const CssValue(ValueKind.length, px: 24, number: 6);
      case 'xx-large':
        return const CssValue(ValueKind.length, px: 32, number: 7);
      case 'xxx-large':
        return const CssValue(ValueKind.length, px: 48, number: 8);
      case 'larger':
        return const CssValue(ValueKind.length, em: 1.2);
      case 'smaller':
        return const CssValue(ValueKind.length, em: 1 / 1.2);
    }
    final length = ValueParser.length(lower);
    // A sum that comes out negative is clamped once resolved.
    final value = switch (lower.contains('(')) {
      true => length,
      false => _nonNegative(length),
    };
    if (value == null) return null;
    if (value.percent == 0) return value;
    return CssValue(
      ValueKind.length,
      px: value.px,
      em: value.em + value.percent / 100,
      rem: value.rem,
      vw: value.vw,
      vh: value.vh,
      cqw: value.cqw,
      cqh: value.cqh,
      ch: value.ch,
      ex: value.ex,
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
    if (number.number >= 1 && number.number <= 1000) return number;
    if (!MathFold.startsMath(lower)) return null;
    // Out of range, a calculation is clamped to it.
    return CssValue.number(number.number.clamp(1.0, 1000.0));
  }

  CssValue? _lineHeight(String lower) {
    if (lower == 'normal') return CssValue.normal;
    final number = ValueParser.number(lower);
    if (number != null) {
      if (number.number >= 0) return number;
      return _clampedMath(lower, number);
    }
    if (lower.endsWith('%')) {
      final percent = double.tryParse(lower.substring(0, lower.length - 1));
      if (percent == null || percent < 0) return null;
      // A percentage is a length of the element's own font size, and
      // descendants inherit that length, not the percentage. Chrome counts
      // whole percents of it: 162.5% is 162%.
      return CssValue(ValueKind.length, em: percent.truncateToDouble() / 100);
    }
    return _nonNegative(ValueParser.length(lower));
  }

  CssValue? _family(String text) {
    final cleaned = text.replaceAll('"', '').replaceAll("'", '').trim();
    if (cleaned.isEmpty) return null;
    return CssValue(ValueKind.atom, number: atoms.intern(cleaned) * 1.0);
  }

  /// `auto | none | manipulation | [pan-x | pan-left | pan-right] ||
  /// [pan-y | pan-up | pan-down] || pinch-zoom`, kept as the words in the
  /// order of that grammar. Anything else is not a value.
  CssValue? _touchAction(String lower) {
    final words = ValueParser.tokens(lower);
    if (words.isEmpty) return null;
    CssValue keep(String text) =>
        CssValue(ValueKind.atom, number: atoms.intern(text) * 1.0);
    if (words.length == 1) {
      switch (words.first) {
        case 'auto':
          return CssValue.auto;
        case 'none' || 'manipulation':
          return keep(words.first);
      }
    }
    String? across;
    String? down;
    var pinch = false;
    for (final word in words) {
      switch (word) {
        case 'pan-x' || 'pan-left' || 'pan-right' when across == null:
          across = word;
        case 'pan-y' || 'pan-up' || 'pan-down' when down == null:
          down = word;
        case 'pinch-zoom' when !pinch:
          pinch = true;
        default:
          return null;
      }
    }
    return keep([?across, ?down, if (pinch) 'pinch-zoom'].join(' '));
  }

  CssValue? _colorScheme(String text) {
    final normalized = ColorSchemeBits.normalize(text);
    if (normalized == null) return null;
    if (normalized == 'normal') return CssValue.normal;
    return CssValue(ValueKind.atom, number: atoms.intern(normalized) * 1.0);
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
      case 'background':
        return _background(tokens);
      case 'mask':
        return _mask(tokens);
      case 'text-wrap':
        return _textWrap(tokens);
      case 'text-decoration':
        return _textDecoration(tokens);
      case 'font':
        return _font(tokens);
      case 'font-variant':
        return _fontVariant(tokens);
    }
    final layout = _layout;
    if (layout == null) {
      _leftOut = property != 'all' && _longhandIds.containsKey(property);
      return null;
    }
    return layout.shorthand(this, property, value, tokens);
  }

  List<LonghandValue>? _boxShorthand(
    String property,
    String value,
    List<String> tokens,
  ) {
    switch (property) {
      case 'position-try':
        final first = tokens.firstOrNull?.toLowerCase() ?? '';
        final hasOrder = _tryOrders.contains(first);
        final fallbacks = switch (hasOrder) {
          true => value.trim().substring(first.length),
          false => value,
        };
        final order = (
          prop: Prop.positionTryOrder,
          value: switch (hasOrder) {
            true => _rawValue(first),
            false => CssValue.normal,
          },
        );
        const id = Prop.positionTryFallbacks;
        if (fallbacks.trim().isEmpty) {
          return [order, (prop: id, value: CssValue.none)];
        }
        return [order, (prop: id, value: _rawValue(fallbacks))];
      case 'margin' || 'padding' || 'inset':
        return _box(property, tokens);
      case 'scroll-padding' || 'scroll-margin':
        return _box(property, tokens);
      case 'margin-inline' || 'padding-inline':
        return _pair(property, ['left', 'right'], tokens);
      case 'inset-inline':
        return _insetPair('left', 'right', tokens);
      case 'inset-block':
        return _insetPair('top', 'bottom', tokens);
      case 'border-inline':
        return _border(['left', 'right'], tokens);
      case 'border-block':
        return _border(['top', 'bottom'], tokens);
      case 'border-inline-width' ||
          'border-inline-style' ||
          'border-inline-color':
        return _borderPair(['left', 'right'], property.substring(14), tokens);
      case 'border-block-width' || 'border-block-style' || 'border-block-color':
        return _borderPair(['top', 'bottom'], property.substring(13), tokens);
      case 'margin-block' || 'padding-block':
        return _pair(property, ['top', 'bottom'], tokens);
      case 'border-width' || 'border-style' || 'border-color':
        return _borderBox(property, tokens);
      case 'border':
        return _border(['top', 'right', 'bottom', 'left'], tokens);
      case 'column-rule':
        return _border([''], tokens, prefix: 'column-rule');
      case 'border-top' || 'border-right' || 'border-bottom' || 'border-left':
        return _border([property.substring(7)], tokens);
      case 'border-radius':
        return _radius(tokens);
      case 'animation':
        return _animation(tokens);
      case 'animation-range' || 'scroll-timeline' || 'view-timeline':
        return _timelineShorthand(property, value);
      case 'transition':
        return _transition(tokens);
      case 'flex':
        return _flex(tokens);
      case 'flex-flow':
        return _flexFlow(tokens);
      case 'gap':
        return _gap(tokens);
      case 'columns':
        return _columns(tokens);
      case 'overflow':
        return _overflow(tokens);
      case 'outline':
        return _outline(tokens);
      case 'grid-column' || 'grid-row':
        return _gridLine(property, tokens);
      case 'grid-area':
        return _gridArea(tokens);
      case 'grid-template':
        return _gridTemplate(value);
      case 'grid':
        return _gridShorthand(value);
      case 'container':
        return _container(value);
      case 'place-items' || 'place-self' || 'place-content':
        return _place(property, tokens);
      case 'list-style':
        return _listStyle(tokens);
      case 'contain-intrinsic-size':
        return _containIntrinsicSize(tokens);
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
          _ => _sideValue(token),
        },
    ];
    final values = _fourValues(parsed, tokens);
    if (values == null) return null;
    return [
      for (var index = 0; index < 4; index++)
        (prop: ids[index], value: values[index]),
    ];
  }

  List<LonghandValue>? _insetPair(
    String first,
    String second,
    List<String> tokens,
  ) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    final values = [for (final token in tokens) _sideValue(token)];
    final head = values.first;
    final tail = values.last;
    if (head == null || tail == null) return null;
    return [
      (prop: PropertyTable.idOf(first), value: head),
      (prop: PropertyTable.idOf(second), value: tail),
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
        switch (base) {
          'margin' => _sideValue(token),
          _ => switch (token.toLowerCase()) {
            'auto' => CssValue.auto,
            _ => ValueParser.length(token),
          },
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

  /// `border-inline-width` and its kin: the width, style or color, as
  /// [aspect] names, of both [sides], one value for both or one for each.
  List<LonghandValue>? _borderPair(
    List<String> sides,
    String aspect,
    List<String> tokens,
  ) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    final parsed = [
      for (final token in tokens)
        switch (aspect) {
          'width' => _borderWidth(token.toLowerCase()),
          'style' => _borderStyle(token),
          _ => ValueParser.color(token),
        },
    ];
    if (parsed.any((value) => value == null)) return null;
    final first = parsed.first;
    final second = parsed.last;
    if (first == null || second == null) return null;
    return [
      (prop: PropertyTable.idOf('border-${sides[0]}-$aspect'), value: first),
      (prop: PropertyTable.idOf('border-${sides[1]}-$aspect'), value: second),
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

  /// The width, style and color of each of [sides] of a border, or of the
  /// lines another [prefix] names, as `column-rule` with the one side ''.
  List<LonghandValue>? _border(
    List<String> sides,
    List<String> tokens, {
    String prefix = 'border-',
  }) {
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
          prop: PropertyTable.idOf('$prefix$side-width'),
          value: width ?? const CssValue.px(3),
        ),
        (
          prop: PropertyTable.idOf('$prefix$side-style'),
          value: style ?? const CssValue.keyword(Kw.none),
        ),
        (
          prop: PropertyTable.idOf('$prefix$side-color'),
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
    final values = _fourRadii(horizontal);
    if (values == null) return null;
    final List<CssValue>? vertical = switch (slash < 0) {
      true => const [
        CssValue.auto,
        CssValue.auto,
        CssValue.auto,
        CssValue.auto,
      ],
      false => _fourRadii(tokens.sublist(slash + 1)),
    };
    if (vertical == null) return null;
    const corners = [
      Prop.borderTopLeftRadius,
      Prop.borderTopRightRadius,
      Prop.borderBottomRightRadius,
      Prop.borderBottomLeftRadius,
    ];
    return [
      for (var index = 0; index < 4; index++) ...[
        (prop: corners[index], value: values[index]),
        (prop: _verticalRadii[corners[index]] ?? 0, value: vertical[index]),
      ],
    ];
  }

  /// One to four radii, given in the order of the corners, as four.
  List<CssValue>? _fourRadii(List<String> tokens) {
    final parsed = [
      for (final token in tokens) _nonNegative(ValueParser.length(token)),
    ];
    return _fourValues(parsed, tokens);
  }

  List<LonghandValue>? _background(List<String> tokens) {
    final layers = <List<String>>[[]];
    for (final token in tokens) {
      if (token == ',') {
        layers.add([]);
        continue;
      }
      layers.last.add(token);
    }
    CssValue color = const CssValue.color(0x00000000);
    final images = <String>[];
    final positions = <String>[];
    final sizes = <String>[];
    final repeats = <String>[];
    final attachments = <String>[];
    final origins = <String>[];
    final clips = <String>[];
    var boxes = false;
    for (final layer in layers) {
      var image = 'none';
      var attachment = 'scroll';
      final box = <String>[];
      final position = <String>[];
      final size = <String>[];
      final repeat = <String>[];
      var afterSlash = false;
      for (final token in layer) {
        final lower = token.toLowerCase();
        if (token == '/') {
          afterSlash = true;
          continue;
        }
        if (lower.startsWith('url(') || lower.contains('gradient(')) {
          image = token;
          continue;
        }
        if (lower == 'none') {
          image = 'none';
          continue;
        }
        if (ValueParser.color(token) case final parsed?) {
          color = parsed;
          continue;
        }
        switch (lower) {
          case 'repeat' ||
              'no-repeat' ||
              'repeat-x' ||
              'repeat-y' ||
              'space' ||
              'round':
            repeat.add(lower);
          case 'fixed' || 'local' || 'scroll':
            attachment = lower;
          case 'border-box' || 'padding-box' || 'content-box' || 'text':
            box.add(lower);
          default:
            if (afterSlash) {
              size.add(token);
            } else {
              position.add(token);
            }
        }
      }
      images.add(image);
      positions.add(position.isEmpty ? '0% 0%' : position.join(' '));
      sizes.add(size.isEmpty ? 'auto' : size.join(' '));
      repeats.add(repeat.isEmpty ? 'repeat' : repeat.join(' '));
      attachments.add(attachment);
      // One box keyword is the origin and the clip, two the origin then
      // the clip.
      if (box.isNotEmpty) boxes = true;
      final (origin, clip) = switch (box) {
        [final one] => (one, one),
        [final first, final second, ...] => (first, second),
        _ => ('padding-box', 'border-box'),
      };
      origins.add(switch (origin) {
        'text' => 'padding-box',
        _ => origin,
      });
      clips.add(clip);
    }
    // Boxes left as they start keep their initial values, which draw
    // without working the boxes out.
    final originValue = switch (boxes) {
      true => _rawValue(origins.join(', ')),
      false => CssValue.none,
    };
    final clipValue = switch (boxes) {
      true => _rawValue(clips.join(', ')),
      false => CssValue.none,
    };
    return [
      (prop: Prop.backgroundColor, value: color),
      (prop: Prop.backgroundImage, value: _rawValue(images.join(', '))),
      (prop: Prop.backgroundPosition, value: _rawValue(positions.join(', '))),
      (prop: Prop.backgroundSize, value: _rawValue(sizes.join(', '))),
      (prop: Prop.backgroundRepeat, value: _rawValue(repeats.join(', '))),
      (
        prop: Prop.backgroundAttachment,
        value: _rawValue(attachments.join(', ')),
      ),
      (prop: Prop.backgroundOrigin, value: originValue),
      (prop: Prop.backgroundClip, value: clipValue),
    ];
  }

  static final RegExp _timeToken = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)m?s$',
  );
  static const Set<String> _timingKeywords = {
    'linear',
    'ease',
    'ease-in',
    'ease-out',
    'ease-in-out',
    'step-start',
    'step-end',
  };

  List<List<String>> _layersOf(List<String> tokens) {
    final layers = <List<String>>[[]];
    for (final token in tokens) {
      if (token == ',') {
        layers.add([]);
        continue;
      }
      layers.last.add(token);
    }
    return layers;
  }

  bool _isTiming(String lower) =>
      _timingKeywords.contains(lower) ||
      lower.startsWith('cubic-bezier(') ||
      lower.startsWith('steps(');

  /// `animation`: one layer per comma, each longhand a comma list.
  List<LonghandValue>? _animation(List<String> tokens) {
    const directions = {'normal', 'reverse', 'alternate', 'alternate-reverse'};
    const fills = {'forwards', 'backwards', 'both'};
    const states = {'running', 'paused'};
    final names = <String>[];
    final durations = <String>[];
    final timings = <String>[];
    final delays = <String>[];
    final counts = <String>[];
    final dirs = <String>[];
    final fillModes = <String>[];
    final playStates = <String>[];
    for (final layer in _layersOf(tokens)) {
      if (layer.isEmpty) return null;
      var name = 'none';
      final times = <String>[];
      var timing = 'ease';
      var count = '1';
      var direction = 'normal';
      var fill = 'none';
      var state = 'running';
      for (final token in layer) {
        final lower = token.toLowerCase();
        if (_timeToken.hasMatch(lower)) {
          times.add(lower);
        } else if (lower == 'auto' && times.isEmpty) {
          // A duration of `auto` is no time at all, and holds the place the
          // delay is counted from.
          times.add('0s');
        } else if (_isTiming(lower)) {
          timing = lower;
        } else if (lower == 'infinite' || double.tryParse(lower) != null) {
          count = lower;
        } else if (directions.contains(lower)) {
          direction = lower;
        } else if (states.contains(lower)) {
          state = lower;
        } else if (fills.contains(lower)) {
          fill = lower;
        } else {
          name = token;
        }
      }
      names.add(name);
      durations.add(times.isNotEmpty ? times[0] : '0s');
      delays.add(times.length > 1 ? times[1] : '0s');
      timings.add(timing);
      counts.add(count);
      dirs.add(direction);
      fillModes.add(fill);
      playStates.add(state);
    }
    return [
      (prop: Prop.animationName, value: _rawValue(names.join(', '))),
      (prop: Prop.animationDuration, value: _rawValue(durations.join(', '))),
      (
        prop: Prop.animationTimingFunction,
        value: _rawValue(timings.join(', ')),
      ),
      (prop: Prop.animationDelay, value: _rawValue(delays.join(', '))),
      (prop: Prop.animationIterationCount, value: _rawValue(counts.join(', '))),
      (prop: Prop.animationDirection, value: _rawValue(dirs.join(', '))),
      (prop: Prop.animationFillMode, value: _rawValue(fillModes.join(', '))),
      (prop: Prop.animationPlayState, value: _rawValue(playStates.join(', '))),
      // The shorthand cannot set these, but resets them.
      (prop: Prop.animationTimeline, value: CssValue.none),
      (prop: Prop.animationRangeStart, value: CssValue.none),
      (prop: Prop.animationRangeEnd, value: CssValue.none),
    ];
  }

  /// `animation-range`, `scroll-timeline` or `view-timeline` as their
  /// longhands.
  List<LonghandValue>? _timelineShorthand(String property, String value) {
    final names = TimelineValues.longhands[property] ?? const <String>[];
    final out = <LonghandValue>[];
    for (final name in names) {
      final part = TimelineValues.longhandOf(property, value, name);
      if (part == null) return null;
      out.add((prop: PropertyTable.idOf(name), value: _rawValue(part)));
    }
    return out;
  }

  /// `transition`: one layer per comma, each longhand a comma list.
  List<LonghandValue>? _transition(List<String> tokens) {
    final properties = <String>[];
    final durations = <String>[];
    final timings = <String>[];
    final delays = <String>[];
    for (final layer in _layersOf(tokens)) {
      if (layer.isEmpty) return null;
      var property = 'all';
      final times = <String>[];
      var timing = 'ease';
      for (final token in layer) {
        final lower = token.toLowerCase();
        if (_timeToken.hasMatch(lower)) {
          times.add(lower);
        } else if (_isTiming(lower)) {
          timing = lower;
        } else {
          property = lower;
        }
      }
      properties.add(property);
      durations.add(times.isNotEmpty ? times[0] : '0s');
      delays.add(times.length > 1 ? times[1] : '0s');
      timings.add(timing);
    }
    return [
      (prop: Prop.transitionProperty, value: _rawValue(properties.join(', '))),
      (prop: Prop.transitionDuration, value: _rawValue(durations.join(', '))),
      (
        prop: Prop.transitionTimingFunction,
        value: _rawValue(timings.join(', ')),
      ),
      (prop: Prop.transitionDelay, value: _rawValue(delays.join(', '))),
    ];
  }

  /// The operators of a `-webkit-mask-composite` [value] as
  /// `mask-composite` names them.
  static String _webkitComposite(String value) => [
    for (final part in value.split(','))
      switch (part.trim().toLowerCase()) {
        'xor' => 'exclude',
        'source-in' => 'intersect',
        'source-out' => 'subtract',
        'source-over' => 'add',
        final other => other,
      },
  ].join(', ');

  /// `mask`: the image layers of `background`, without a color, with the
  /// boxes and the operator of each layer.
  List<LonghandValue>? _mask(List<String> tokens) {
    // Each layer's boxes and operator are the mask's own: one box is the
    // origin and the clip, two the origin then the clip; unset, the border
    // box and `add`.
    final rest = <String>[];
    final origins = <String>[];
    final clips = <String>[];
    final composites = <String>[];
    var boxes = <String>[];
    var composite = 'add';
    var set = false;
    void endLayer() {
      origins.add(switch (boxes) {
        [final first, ...] => first,
        _ => 'border-box',
      });
      clips.add(switch (boxes) {
        [_, final second, ...] => second,
        [final first] => first,
        _ => 'border-box',
      });
      composites.add(composite);
      boxes = <String>[];
      composite = 'add';
    }

    for (final token in tokens) {
      final lower = token.toLowerCase();
      switch (lower) {
        case ',':
          endLayer();
          rest.add(token);
        case 'border-box' ||
            'padding-box' ||
            'content-box' ||
            'fill-box' ||
            'stroke-box' ||
            'view-box' ||
            'no-clip':
          boxes.add(lower);
          set = true;
        case 'add' || 'subtract' || 'intersect' || 'exclude':
          composite = lower;
          set = true;
        case 'alpha' || 'luminance' || 'match-source':
          break;
        default:
          rest.add(token);
      }
    }
    endLayer();
    final layers = _background(rest);
    if (layers == null) return null;
    CssValue listOf(List<String> parts) => switch (set) {
      true => _rawValue(parts.join(', ')),
      false => CssValue.none,
    };
    LonghandValue pick(int from, int to) {
      for (final layer in layers) {
        if (layer.prop == from) return (prop: to, value: layer.value);
      }
      return (prop: to, value: CssValue.none);
    }

    return [
      pick(Prop.backgroundImage, Prop.maskImage),
      pick(Prop.backgroundPosition, Prop.maskPosition),
      pick(Prop.backgroundSize, Prop.maskSize),
      pick(Prop.backgroundRepeat, Prop.maskRepeat),
      (prop: Prop.maskOrigin, value: listOf(origins)),
      (prop: Prop.maskClip, value: listOf(clips)),
      (prop: Prop.maskComposite, value: listOf(composites)),
    ];
  }

  List<LonghandValue>? _textDecoration(List<String> tokens) {
    var bits = 0;
    CssValue color = CssValue.currentColor;
    var lineStyle = const CssValue.keyword(Kw.solid);
    var thickness = const CssValue.keyword(Kw.auto);
    for (final token in tokens) {
      final lower = token.toLowerCase();
      switch (lower) {
        case 'none':
          bits = 0;
        case 'underline':
          bits |= DecorationLine.underline;
        case 'line-through':
          bits |= DecorationLine.lineThrough;
        case 'overline':
          bits |= DecorationLine.overline;
        case 'solid' || 'double' || 'dotted' || 'dashed' || 'wavy':
          lineStyle = CssValue.keyword(Kw.byName[lower] ?? Kw.solid);
        case 'auto' || 'from-font':
          thickness = CssValue.keyword(Kw.byName[lower] ?? Kw.auto);
        default:
          if (ValueParser.length(token) case final length?) {
            thickness = length;
            continue;
          }
          if (ValueParser.color(token) case final parsed?) color = parsed;
      }
    }
    return [
      (prop: Prop.textDecorationLine, value: CssValue.flags(bits)),
      (prop: Prop.textDecorationColor, value: color),
      (prop: Prop.textDecorationStyle, value: lineStyle),
      (prop: Prop.textDecorationThickness, value: thickness),
    ];
  }

  List<LonghandValue>? _outline(List<String> tokens) {
    CssValue? width;
    CssValue? style;
    CssValue? color;
    for (final token in tokens) {
      final asWidth = _borderWidth(token.toLowerCase());
      if (asWidth != null && width == null) {
        width = asWidth;
        continue;
      }
      // `auto` is the focus ring style.
      final asStyle = switch (token.toLowerCase()) {
        'auto' => const CssValue.keyword(Kw.auto),
        _ => _borderStyle(token),
      };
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
      (prop: Prop.outlineWidth, value: width ?? const CssValue.px(3)),
      (
        prop: Prop.outlineStyle,
        value: style ?? const CssValue.keyword(Kw.none),
      ),
      (prop: Prop.outlineColor, value: color ?? CssValue.currentColor),
    ];
  }

  List<LonghandValue>? _gridLine(String property, List<String> tokens) {
    final slash = tokens.indexOf('/');
    final start = switch (slash < 0) {
      true => tokens,
      false => tokens.sublist(0, slash),
    };
    final end = switch (slash < 0) {
      true => <String>[],
      false => tokens.sublist(slash + 1),
    };
    if (start.isEmpty) return null;
    final startText = start.join(' ');
    // `grid-column: span 2` and `grid-column: a` repeat for a named end.
    final endText = switch (end.isEmpty) {
      true => switch (start.length == 1 && int.tryParse(start.first) == null) {
        true => startText,
        false => 'auto',
      },
      false => end.join(' '),
    };
    final base = property.substring(5);
    return [
      (
        prop: PropertyTable.idOf('grid-$base-start'),
        value: _rawValue(startText),
      ),
      (prop: PropertyTable.idOf('grid-$base-end'), value: _rawValue(endText)),
    ];
  }

  List<LonghandValue>? _gridArea(List<String> tokens) {
    final parts = <List<String>>[[]];
    for (final token in tokens) {
      if (token == '/') {
        parts.add([]);
        continue;
      }
      parts.last.add(token);
    }
    if (parts.any((part) => part.isEmpty) || parts.length > 4) return null;
    String text(int index) => parts[index].join(' ');
    final rowStart = text(0);
    final columnStart = switch (parts.length > 1) {
      true => text(1),
      false => rowStart,
    };
    final rowEnd = switch (parts.length > 2) {
      true => text(2),
      false => switch (parts.length == 1) {
        true => rowStart,
        false => 'auto',
      },
    };
    final columnEnd = switch (parts.length > 3) {
      true => text(3),
      false => switch (parts.length == 1) {
        true => rowStart,
        false => switch (parts.length > 1) {
          true => columnStart,
          false => 'auto',
        },
      },
    };
    return [
      (prop: Prop.gridRowStart, value: _rawValue(rowStart)),
      (prop: Prop.gridColumnStart, value: _rawValue(columnStart)),
      (prop: Prop.gridRowEnd, value: _rawValue(rowEnd)),
      (prop: Prop.gridColumnEnd, value: _rawValue(columnEnd)),
    ];
  }

  /// `rows / columns`, where the rows may be interleaved with area strings.
  List<LonghandValue>? _gridTemplate(String value) {
    final slash = _topLevelSlash(value);
    final rowsText = switch (slash < 0) {
      true => value,
      false => value.substring(0, slash),
    };
    final columnsText = switch (slash < 0) {
      true => 'none',
      false => value.substring(slash + 1).trim(),
    };
    final rows = <String>[];
    final areas = <String>[];
    final tokens = ValueParser.tokens(rowsText);
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index];
      if (token.startsWith('"') || token.startsWith("'")) {
        areas.add(token);
        var size = 'auto';
        if (index + 1 < tokens.length &&
            !tokens[index + 1].startsWith('"') &&
            !tokens[index + 1].startsWith("'")) {
          size = tokens[++index];
        }
        rows.add(size);
        continue;
      }
      rows.add(token);
    }
    return [
      (
        prop: Prop.gridTemplateRows,
        value: _rawValue(switch (rows.isEmpty) {
          true => 'none',
          false => rows.join(' '),
        }),
      ),
      (prop: Prop.gridTemplateColumns, value: _rawValue(columnsText)),
      (
        prop: Prop.gridTemplateAreas,
        value: _rawValue(switch (areas.isEmpty) {
          true => 'none',
          false => areas.join(' '),
        }),
      ),
    ];
  }

  int _topLevelSlash(String value) {
    var depth = 0;
    String? quote;
    for (var index = 0; index < value.length; index++) {
      final char = value[index];
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '(':
          depth++;
        case ')':
          depth--;
        case '/' when depth == 0:
          return index;
      }
    }
    return -1;
  }

  List<LonghandValue>? _gridShorthand(String value) {
    final lower = value.toLowerCase();
    if (!lower.contains('auto-flow')) return _gridTemplate(value);
    final slash = _topLevelSlash(value);
    if (slash < 0) return null;
    final left = value.substring(0, slash).trim();
    final right = value.substring(slash + 1).trim();
    final none = _rawValue('none');
    if (left.toLowerCase().startsWith('auto-flow')) {
      // auto-flow [dense] <auto rows>? / <template columns>
      var rest = left.substring(9).trim();
      var flow = 'row';
      if (rest.toLowerCase().startsWith('dense')) {
        flow = 'row dense';
        rest = rest.substring(5).trim();
      }
      return [
        (prop: Prop.gridTemplateRows, value: none),
        (prop: Prop.gridTemplateColumns, value: _rawValue(right)),
        (prop: Prop.gridTemplateAreas, value: none),
        (
          prop: Prop.gridAutoRows,
          value: _rawValue(switch (rest.isEmpty) {
            true => 'auto',
            false => rest,
          }),
        ),
        (prop: Prop.gridAutoColumns, value: _rawValue('auto')),
        (prop: Prop.gridAutoFlow, value: _rawValue(flow)),
      ];
    }
    // <template rows> / auto-flow [dense] <auto columns>?
    var rest = right.substring(9).trim();
    var flow = 'column';
    if (rest.toLowerCase().startsWith('dense')) {
      flow = 'column dense';
      rest = rest.substring(5).trim();
    }
    return [
      (prop: Prop.gridTemplateRows, value: _rawValue(left)),
      (prop: Prop.gridTemplateColumns, value: none),
      (prop: Prop.gridTemplateAreas, value: none),
      (prop: Prop.gridAutoRows, value: _rawValue('auto')),
      (
        prop: Prop.gridAutoColumns,
        value: _rawValue(switch (rest.isEmpty) {
          true => 'auto',
          false => rest,
        }),
      ),
      (prop: Prop.gridAutoFlow, value: _rawValue(flow)),
    ];
  }

  List<LonghandValue>? _place(String property, List<String> tokens) {
    final (alignName, justifyName) = switch (property) {
      'place-items' => ('align-items', 'justify-items'),
      'place-self' => ('align-self', 'justify-self'),
      _ => ('align-content', 'justify-content'),
    };
    // `safe`, `unsafe`, `first` and `last` belong to the word after them.
    final values = <String>[];
    for (var index = 0; index < tokens.length; index++) {
      final lower = tokens[index].toLowerCase();
      final joins = const {'safe', 'unsafe', 'first', 'last'}.contains(lower);
      if (joins && index + 1 < tokens.length) {
        values.add('$lower ${tokens[++index]}');
        continue;
      }
      values.add(tokens[index]);
    }
    if (values.isEmpty || values.length > 2) return null;
    final align = _longhand(PropertyTable.idOf(alignName), values.first);
    // Content cannot be aligned to a baseline along the main axis, where it
    // falls back to the start.
    final baselineContent =
        property == 'place-content' &&
        values.last.toLowerCase().endsWith('baseline');
    final justify = switch (baselineContent) {
      true => const CssValue.keyword(Kw.flexStart),
      false => _longhand(PropertyTable.idOf(justifyName), values.last),
    };
    if (align == null || justify == null) return null;
    return [
      (prop: PropertyTable.idOf(alignName), value: align),
      (prop: PropertyTable.idOf(justifyName), value: justify),
    ];
  }

  List<LonghandValue>? _flex(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 3) return null;
    if (tokens.length == 1) {
      switch (tokens.first.toLowerCase()) {
        case 'none':
          return _flexValues(
            const CssValue.number(0),
            const CssValue.number(0),
            CssValue.auto,
          );
        case 'auto':
          return _flexValues(
            const CssValue.number(1),
            const CssValue.number(1),
            CssValue.auto,
          );
        case 'initial':
          return _flexValues(
            const CssValue.number(0),
            const CssValue.number(1),
            CssValue.auto,
          );
      }
    }
    // What the shorthand leaves out is 1, 1 and 0%, not the longhands'
    // initial values.
    CssValue grow = const CssValue.number(1);
    CssValue shrink = const CssValue.number(1);
    CssValue basis = _zeroPercent;
    var numbers = 0;
    var hasBasis = false;
    for (final token in tokens) {
      final number = switch (ValueParser.number(token)) {
        final value? when value.number < 0 => _clampedMath(
          token.toLowerCase(),
          value,
        ),
        final value => value,
      };
      if (number != null && numbers < 2) {
        switch (numbers) {
          case 0:
            grow = number;
          case _:
            shrink = number;
        }
        numbers++;
        continue;
      }
      final length = _flexBasis(token.toLowerCase());
      if (length == null || hasBasis) return null;
      basis = length;
      hasBasis = true;
    }
    return _flexValues(grow, shrink, basis);
  }

  /// A flex basis: a length, `auto`, `content`, a size taken from the item's
  /// content, or one that fills the container, which a flex item's `auto`
  /// stands for here.
  CssValue? _flexBasis(String lower) {
    if (lower == 'auto' || _stretches.contains(lower)) return CssValue.auto;
    return switch (lower) {
      'content' ||
      'min-content' ||
      'max-content' ||
      'fit-content' => CssValue.keyword(
        Kw.byName[lower] ?? Kw.auto,
      ),
      _ => _basisLength(lower),
    };
  }

  /// A basis of `0%` is not a basis of `0px`: it is read back as a
  /// percentage, and in a column of no set height it is the item's content.
  /// The percent of zero is the same number as zero pixels, so it is stored
  /// as a share too small to move anything.
  static const CssValue _zeroPercent = CssValue(
    ValueKind.length,
    percent: 1e-9,
  );

  static CssValue? _basisLength(String lower) {
    final length = _nonNegative(ValueParser.length(lower));
    if (length == null) return null;
    final isZeroPercent =
        lower.endsWith('%') &&
        length.percent == 0 &&
        length.px == 0 &&
        length.math == null;
    if (isZeroPercent) return _zeroPercent;
    return length;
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
      final keyword = switch (token.toLowerCase()) {
        'balance' => Kw.wrap,
        final word => Kw.byName[word],
      };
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

  /// `container: name / type`, the type being optional.
  List<LonghandValue>? _container(String value) {
    final parts = value.split('/');
    if (parts.length > 2) return null;
    final name = parts.first.trim();
    if (name.isEmpty) return null;
    var type = const CssValue.keyword(Kw.normal);
    if (parts.length == 2) {
      final keyword = Kw.byName[parts[1].trim().toLowerCase()];
      if (keyword == null ||
          !(PropertyTable.infos[Prop.containerType].keywords?.contains(
                keyword,
              ) ??
              false)) {
        return null;
      }
      type = CssValue.keyword(keyword);
    }
    return [
      (prop: Prop.containerName, value: _rawValue(name)),
      (prop: Prop.containerType, value: type),
    ];
  }

  List<LonghandValue>? _gap(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    CssValue? gapOf(String token) => switch (token.toLowerCase()) {
      'normal' => CssValue.normal,
      _ => _nonNegative(ValueParser.length(token)),
    };
    final row = gapOf(tokens.first);
    final column = gapOf(tokens.last);
    if (row == null || column == null) return null;
    return [
      (prop: Prop.rowGap, value: row),
      (prop: Prop.columnGap, value: column),
    ];
  }

  /// `font` set to a system font of [size]: Arial, and every other longhand
  /// the shorthand sets reset, as for any `font` value.
  List<LonghandValue>? _systemFont(double size) {
    final family = _family('Arial');
    if (family == null) return null;
    return [
      (prop: Prop.fontStyle, value: const CssValue.keyword(Kw.normal)),
      (prop: Prop.fontWeight, value: const CssValue.number(400)),
      (prop: Prop.fontSize, value: CssValue.px(size)),
      (prop: Prop.lineHeight, value: CssValue.normal),
      (prop: Prop.fontFamily, value: family),
      (
        prop: Prop.fontVariantCaps,
        value: const CssValue.keyword(Kw.normal),
      ),
      (prop: Prop.fontVariantNumeric, value: CssValue.normal),
      (prop: Prop.fontVariantLigatures, value: CssValue.normal),
      (prop: Prop.fontKerning, value: CssValue.auto),
    ];
  }

  /// `columns`: a column width, a column count, or both, in either order;
  /// what is left out is `auto`.
  List<LonghandValue>? _columns(List<String> parts) {
    // `column-height` after a slash is not drawn, but it is a value.
    var tokens = parts;
    final slash = tokens.indexOf('/');
    if (slash >= 0) {
      if (slash != tokens.length - 2 || slash == 0) return null;
      final height = tokens.last.toLowerCase();
      final fits =
          height == 'auto' || _nonNegative(ValueParser.length(height)) != null;
      if (!fits) return null;
      tokens = tokens.sublist(0, slash);
    }
    if (tokens.isEmpty || tokens.length > 2) return null;
    CssValue? width;
    CssValue? count;
    for (final token in tokens) {
      if (token.toLowerCase() == 'auto') continue;
      final number = ValueParser.number(token);
      if (number != null && count == null && number.number >= 1) {
        count = CssValue.number(number.number.truncateToDouble());
        continue;
      }
      final length = _nonNegative(ValueParser.length(token));
      if (length == null || width != null) return null;
      width = length;
    }
    return [
      (prop: Prop.columnWidth, value: width ?? CssValue.auto),
      (prop: Prop.columnCount, value: count ?? CssValue.auto),
    ];
  }

  List<LonghandValue>? _overflow(List<String> tokens) {
    if (tokens.isEmpty || tokens.length > 2) return null;
    final allowed = PropertyTable.infos[Prop.overflowX].keywords;
    final parsed = <CssValue>[];
    for (final token in tokens) {
      final keyword = switch (token.toLowerCase()) {
        'overlay' => Kw.auto,
        final word => Kw.byName[word],
      };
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
    CssValue type = const CssValue.keyword(Kw.disc);
    CssValue position = const CssValue.keyword(Kw.outside);
    CssValue image = CssValue.none;
    for (final token in tokens) {
      final lower = token.toLowerCase();
      if (lower.startsWith('url(') || lower.contains('gradient(')) {
        image = _rawValue(token);
        continue;
      }
      if (_isString(token)) {
        type = _stringValue(token);
        continue;
      }
      final keyword = Kw.byName[token.toLowerCase()];
      if (keyword == null) continue;
      if (keyword == Kw.inside || keyword == Kw.outside) {
        position = CssValue.keyword(keyword);
        continue;
      }
      if (allowed == null || !allowed.contains(keyword)) continue;
      type = CssValue.keyword(keyword);
    }
    return [
      (prop: Prop.listStyleType, value: type),
      (prop: Prop.listStylePosition, value: position),
      (prop: Prop.listStyleImage, value: image),
    ];
  }

  /// The size of the fonts named for a part of the desktop, as Chrome sizes
  /// them where there is no desktop to ask.
  static const Map<String, double> _systemFonts = {
    'caption': 16,
    'icon': 16,
    'menu': 16,
    'message-box': 16,
    'small-caption': 16,
    'status-bar': 16,
    '-webkit-small-control': 13.3333,
    '-webkit-mini-control': 13.3333,
    '-webkit-control': 13.3333,
  };

  /// The `font-stretch` keywords `font` takes before the size; the stretch
  /// does not change the layout this engine produces, so it is not kept.
  static const Set<String> _fontStretches = {
    'ultra-condensed',
    'extra-condensed',
    'condensed',
    'semi-condensed',
    'semi-expanded',
    'expanded',
    'extra-expanded',
    'ultra-expanded',
  };

  /// The angle of `oblique <angle>`.
  static final RegExp _fontAngle = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:deg|grad|rad|turn)$',
    caseSensitive: false,
  );

  List<LonghandValue>? _font(List<String> tokens) {
    if (tokens.length == 1) {
      final size = _systemFonts[tokens.single.toLowerCase()];
      if (size != null) return _systemFont(size);
    }
    var sizeIndex = -1;
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index];
      final lower = token.toLowerCase();
      final isStyleWord = switch (lower) {
        'normal' ||
        'italic' ||
        'oblique' ||
        'bold' ||
        'bolder' ||
        'lighter' ||
        'small-caps' => true,
        _ => _fontStretches.contains(lower),
      };
      final angleFollows =
          lower == 'oblique' &&
          index + 1 < tokens.length &&
          _fontAngle.hasMatch(tokens[index + 1]);
      if (angleFollows) index++;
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
    final hasSmallCaps = tokens
        .take(sizeIndex)
        .any((token) => token.toLowerCase() == 'small-caps');
    return [
      (prop: Prop.fontStyle, value: style),
      (prop: Prop.fontWeight, value: weight),
      (prop: Prop.fontSize, value: size),
      (prop: Prop.lineHeight, value: lineHeight),
      (prop: Prop.fontFamily, value: family),
      (
        prop: Prop.fontVariantCaps,
        value: CssValue.keyword(switch (hasSmallCaps) {
          true => Kw.smallCaps,
          false => Kw.normal,
        }),
      ),
      (prop: Prop.fontVariantNumeric, value: CssValue.normal),
      (prop: Prop.fontVariantLigatures, value: CssValue.normal),
      (prop: Prop.fontKerning, value: CssValue.auto),
    ];
  }

  /// The caps, the numeric and the ligature parts of `font-variant` are
  /// kept; `none` turns the ligatures off. East Asian forms and the like
  /// do not change the layout this engine produces.
  List<LonghandValue> _fontVariant(List<String> tokens) {
    var caps = Kw.normal;
    final numeric = <String>[];
    final ligatures = <String>[];
    for (final token in tokens) {
      final lower = token.toLowerCase();
      caps = switch (lower) {
        'small-caps' || 'petite-caps' => Kw.smallCaps,
        'all-small-caps' || 'all-petite-caps' => Kw.allSmallCaps,
        _ => caps,
      };
      if (_numericWords.contains(lower)) numeric.add(lower);
      if (_ligatureWords.contains(lower)) ligatures.add(lower);
    }
    final numbers = switch (numeric.isEmpty) {
      true => null,
      false => _longhand(Prop.fontVariantNumeric, numeric.join(' ')),
    };
    final joined = switch (ligatures.isEmpty) {
      true => null,
      false => _longhand(Prop.fontVariantLigatures, ligatures.join(' ')),
    };
    return [
      (prop: Prop.fontVariantCaps, value: CssValue.keyword(caps)),
      (prop: Prop.fontVariantNumeric, value: numbers ?? CssValue.normal),
      (prop: Prop.fontVariantLigatures, value: joined ?? CssValue.normal),
    ];
  }

  /// The keywords of `font-variant` that are `font-variant-ligatures`'s.
  static const Set<String> _ligatureWords = {
    'none',
    'common-ligatures',
    'no-common-ligatures',
    'discretionary-ligatures',
    'no-discretionary-ligatures',
    'historical-ligatures',
    'no-historical-ligatures',
    'contextual',
    'no-contextual',
  };

  /// The keywords of `font-variant` that are `font-variant-numeric`'s.
  static const Set<String> _numericWords = {
    'lining-nums',
    'oldstyle-nums',
    'proportional-nums',
    'tabular-nums',
    'diagonal-fractions',
    'stacked-fractions',
    'ordinal',
    'slashed-zero',
  };
}

/// What only box layout, scrolling and animation read: the shorthands that
/// set nothing else and the value forms of their longhands that need more
/// than their grammar. [DeclarationParser.svg] has none, so an app that
/// parses only SVG documents' sheets leaves this code out.
final class _LayoutGrammar {
  const _LayoutGrammar();

  List<LonghandValue>? shorthand(
    DeclarationParser parser,
    String property,
    String value,
    List<String> tokens,
  ) => parser._boxShorthand(property, value, tokens);

  List<LonghandValue>? positionAxis(
    DeclarationParser parser,
    (int, String) axis,
    String value,
  ) {
    final (prop, side) = axis;
    final marked = PositionValue.partial(side, value);
    if (marked == null) return null;
    return [(prop: prop, value: parser._rawValue(marked))];
  }

  List<LonghandValue>? textIndent(DeclarationParser parser, String value) =>
      parser._textIndent(value);

  List<LonghandValue>? cornerRadiusPair(
    DeclarationParser parser,
    int prop,
    int vertical,
    String value,
  ) => parser._cornerRadiusPair(prop, vertical, value);

  List<LonghandValue>? borderSpacing(DeclarationParser parser, String value) =>
      parser._borderSpacing(value);

  List<LonghandValue>? borderImage(DeclarationParser parser, String value) =>
      parser._borderImage(value);

  /// `safe` before a position, kept as a flag beside its keyword.
  CssValue? safeAlignment(DeclarationParser parser, int prop, String source) {
    final position = parser._longhand(prop, source.substring(5));
    if (position == null || position.kind != ValueKind.keyword) {
      return position;
    }
    return CssValue(ValueKind.keyword, number: position.number, px: 1);
  }

  CssValue? touchAction(DeclarationParser parser, String lower) =>
      parser._touchAction(lower);

  CssValue? cornerRadius(DeclarationParser parser, String text) =>
      parser._cornerRadius(text);

  /// A `list-style-type` that is a string or names a counter style;
  /// `null` for a keyword of its grammar.
  CssValue? listMarker(
    DeclarationParser parser,
    PropertyInfo info,
    String text,
    String lower,
  ) {
    if (DeclarationParser._isString(text)) return parser._stringValue(text);
    final namesCounterStyle =
        DeclarationParser._counterStyleName.hasMatch(lower) &&
        lower != 'default' &&
        !(info.keywords?.contains(Kw.byName[lower]) ?? false);
    // A counter style the engine has no glyphs for is drawn as decimal, as
    // Chrome draws one that is not defined.
    if (namesCounterStyle) return const CssValue.keyword(Kw.decimal);
    return null;
  }

  CssValue? flexBasis(DeclarationParser parser, String lower) =>
      parser._flexBasis(lower);

  CssValue? timeline(DeclarationParser parser, String name, String source) =>
      switch (TimelineValues.canonical(name, source)) {
        final written? => parser._rawValue(written),
        null => null,
      };

  String? containerType(String lower) =>
      DeclarationParser._containerType(lower);
}

/// Bit flags of `text-decoration-line`.
abstract final class DecorationLine {
  static const int underline = 1;
  static const int lineThrough = 2;
  static const int overline = 4;
}
