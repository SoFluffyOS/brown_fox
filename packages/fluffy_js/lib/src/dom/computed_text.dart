import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/dom/style_api.dart';

/// What `getComputedStyle` reads for the properties whose computed value is
/// written differently from the way the cascade keeps it: initial values the
/// engine holds as `none`, colors and lengths resolved, a transform as its
/// matrix, and the shorthands made of several longhands.
final class ComputedText {
  ComputedText({
    required this.atoms,
    required this.style,
    required this.parent,
    required this.baseUrl,
  });

  final AtomTable atoms;
  final ComputedStyle style;

  /// The style of the parent element, or `null` at the root.
  final ComputedStyle? parent;

  final Uri? baseUrl;

  /// The initial values Chrome writes for properties the engine keeps as
  /// `none` until a page sets them.
  static const Map<String, String> _initials = {
    'animation-delay': '0s',
    'animation-direction': 'normal',
    'animation-duration': '0s',
    'animation-fill-mode': 'none',
    'animation-iteration-count': '1',
    'animation-play-state': 'running',
    'animation-timing-function': 'ease',
    'animation-timeline': 'auto',
    'animation-range-start': 'normal',
    'animation-range-end': 'normal',
    'aspect-ratio': 'auto',
    'background-clip': 'border-box',
    'background-origin': 'padding-box',
    'background-position': '0% 0%',
    'background-repeat': 'repeat',
    'background-size': 'auto',
    'content': 'normal',
    'grid-auto-columns': 'auto',
    'grid-auto-flow': 'row',
    'grid-auto-rows': 'auto',
    'grid-column-end': 'auto',
    'grid-column-start': 'auto',
    'grid-row-end': 'auto',
    'grid-row-start': 'auto',
    'image-rendering': 'auto',
    'object-position': '50% 50%',
    'scroll-timeline-name': 'none',
    'shape-rendering': 'auto',
    'text-rendering': 'auto',
    'scroll-timeline-axis': 'block',
    'timeline-scope': 'none',
    'view-timeline-name': 'none',
    'view-timeline-axis': 'block',
    'view-timeline-inset': 'auto',
    'transition-delay': '0s',
    'transition-duration': '0s',
    'transform-box': 'view-box',
    'transition-property': 'all',
    'transition-timing-function': 'ease',
  };

  /// The initial values of properties the engine does not model at all.
  static const Map<String, String> _unmodeled = {
    'accent-color': 'auto',
    'background-attachment': 'scroll',
    'background-origin': 'padding-box',
    'border-image-slice': '100%',
    'border-image-source': 'none',
    'empty-cells': 'show',
    'font-kerning': 'auto',
    'font-stretch': '100%',
    'hyphens': 'manual',
    'list-style-image': 'none',
    'orphans': '2',
    'overflow-anchor': 'auto',
    'quotes': 'auto',
    'resize': 'none',
    'text-align-last': 'auto',
    'widows': '2',
    'zoom': '1',
  };

  /// Whether [name] is a property with an initial value written here.
  static bool knowsInitial(String name) =>
      _unmodeled.containsKey(name) ||
      _positionAxes.contains(name) ||
      name == 'caret-color';

  static const _positionAxes = {
    'background-position-x',
    'background-position-y',
    'mask-position-x',
    'mask-position-y',
  };

  static final RegExp _logical = RegExp(
    r'^(?:(?:min-|max-)?(?:block|inline)-size|(?:margin|padding|inset)-'
    r'(?:block|inline)-(?:start|end)|border-(?:block|inline)-(?:start|end)-'
    r'(?:width|style|color))$',
  );

  /// Whether [name] is a logical longhand that stands for a physical one.
  static bool isLogical(String name) => _logical.hasMatch(name);

  /// What the property [name] the engine does not model reads as.
  String unmodeled(String name) => switch (name) {
    'caret-color' => ComputedValue.color(_currentColor),
    _ => _unmodeled[name] ?? '',
  };

  /// The physical property a logical one stands for, in the writing mode and
  /// direction of [style], or `null` when [name] is not a logical property.
  String? physical(String name) {
    final vertical = switch (style.keywordOf(Prop.writingMode)) {
      Kw.horizontalTb => false,
      _ => true,
    };
    final rightToLeft = style.keywordOf(Prop.direction) == Kw.rtl;
    final rightFirst = style.keywordOf(Prop.writingMode) == Kw.verticalRl;
    // The sides each logical side stands for: the block axis, then the
    // inline axis.
    final (String blockStart, String blockEnd) = switch ((
      vertical,
      rightFirst,
    )) {
      (false, _) => ('top', 'bottom'),
      (true, true) => ('right', 'left'),
      (true, false) => ('left', 'right'),
    };
    final (String inlineStart, String inlineEnd) = switch ((
      vertical,
      rightToLeft,
    )) {
      (false, false) => ('left', 'right'),
      (false, true) => ('right', 'left'),
      (true, false) => ('top', 'bottom'),
      (true, true) => ('bottom', 'top'),
    };
    String? side(String logical) => switch (logical) {
      'block-start' => blockStart,
      'block-end' => blockEnd,
      'inline-start' => inlineStart,
      'inline-end' => inlineEnd,
      _ => null,
    };
    final sizes = {
      'block-size': vertical ? 'width' : 'height',
      'inline-size': vertical ? 'height' : 'width',
      'min-block-size': vertical ? 'min-width' : 'min-height',
      'min-inline-size': vertical ? 'min-height' : 'min-width',
      'max-block-size': vertical ? 'max-width' : 'max-height',
      'max-inline-size': vertical ? 'max-height' : 'max-width',
    };
    if (sizes[name] case final size?) return size;
    for (final prefix in const ['margin', 'padding', 'inset']) {
      final lead = '$prefix-';
      if (!name.startsWith(lead)) continue;
      final physical = side(name.substring(lead.length));
      if (physical == null) continue;
      return switch (prefix) {
        'inset' => physical,
        _ => '$prefix-$physical',
      };
    }
    final border = RegExp(
      r'^border-((?:block|inline)-(?:start|end))-(width|style|color)$',
    ).firstMatch(name);
    if (border != null) {
      final physical = side(border.group(1) ?? '');
      if (physical != null) return 'border-$physical-${border.group(2)}';
    }
    return null;
  }

  /// `transform-origin` or `perspective-origin` as [value] gives it, in
  /// pixels of a box [width] by [height] when there is one, in percentages
  /// when there is not.
  String origin(
    String value,
    double? width,
    double? height, {
    bool edgeOffsets = false,
  }) {
    final tokens = value.split(RegExp(r'\s+'));
    if (edgeOffsets && tokens.length > 2) {
      if (_offsetPlane(tokens, width, height) case final plane?) return plane;
    }
    String axis(String token, double? size, bool horizontal) {
      final lower = token.toLowerCase();
      final percent = switch (lower) {
        'left' || 'top' => 0.0,
        'right' || 'bottom' => 100.0,
        'center' => 50.0,
        _ when lower.endsWith('%') => double.tryParse(
          lower.substring(0, lower.length - 1),
        ),
        _ => null,
      };
      if (percent != null) {
        if (size == null) return '${JsComputedStyle.trim(percent)}%';
        return '${JsComputedStyle.trim(size * percent / 100)}px';
      }
      return lower;
    }

    var first = tokens.first;
    var second = switch (tokens.length > 1) {
      true => tokens[1],
      false => 'center',
    };
    // A vertical keyword written first, or a horizontal one second, swaps.
    if (const {'top', 'bottom'}.contains(first.toLowerCase()) ||
        const {'left', 'right'}.contains(second.toLowerCase())) {
      (first, second) = (second, first);
    }
    if (tokens.length == 1 &&
        const {'top', 'bottom'}.contains(tokens.first.toLowerCase())) {
      first = 'center';
      second = tokens.first;
    }
    final plane = '${axis(first, width, true)} ${axis(second, height, false)}';
    // A third value is the depth, which has no box to be a share of.
    if (tokens.length != 3) return plane;
    final depth = double.tryParse(tokens[2].replaceFirst(RegExp('px\$'), ''));
    if (depth == null) return plane;
    return '$plane ${JsComputedStyle.trim(depth)}px';
  }

  /// A position of three or four words, where a side keyword takes an offset
  /// from that side (`right 10px bottom 5px`), in pixels of a box [width] by
  /// [height], or `null` when it is not one or there is no box.
  String? _offsetPlane(List<String> tokens, double? width, double? height) {
    if (width == null || height == null) return null;
    final words = [for (final token in tokens) token.toLowerCase()];
    const sides = {'left', 'right', 'top', 'bottom'};
    final hasAcross = words.any((word) => word == 'left' || word == 'right');
    final hasDown = words.any((word) => word == 'top' || word == 'bottom');
    double? across;
    double? down;
    var index = 0;
    while (index < words.length) {
      final word = words[index];
      final isSide = sides.contains(word);
      if (!isSide && word != 'center') return null;
      // A `center` stands on the axis the other word leaves free.
      final horizontal = switch (word) {
        'left' || 'right' => true,
        'center' => hasDown && !hasAcross,
        _ => false,
      };
      final size = switch (horizontal) {
        true => width,
        false => height,
      };
      var offset = 0.0;
      var step = 1;
      if (isSide && index + 1 < words.length) {
        final next = ValueParser.length(words[index + 1]);
        if (next != null && next.math == null) {
          offset = next.percent * size / 100 + next.px + next.em * _fontSize;
          step = 2;
        }
      }
      final from = switch (word) {
        'left' || 'top' => offset,
        'right' || 'bottom' => size - offset,
        _ => size / 2,
      };
      switch (horizontal) {
        case true when across == null:
          across = from;
        case false when down == null:
          down = from;
        default:
          return null;
      }
      index += step;
    }
    return '${JsComputedStyle.trim(across ?? width / 2)}px '
        '${JsComputedStyle.trim(down ?? height / 2)}px';
  }

  int get _currentColor => style.numberOf(Prop.color).toInt();

  double get _fontSize => style.pxOf(Prop.fontSize);

  /// The value of the longhand [prop] named [name].
  String longhand(int prop, String name) {
    final kind = style.kindOf(prop);
    switch (kind) {
      case ValueKind.currentColor:
        return ComputedValue.color(_currentColor);
      case ValueKind.none when _initials.containsKey(name):
        return _initials[name] ?? '';
      case ValueKind.atom:
        return _atom(prop, name);
      // Word spacing written `normal` is no extra space, which is how it
      // is reported.
      case ValueKind.keyword when name == 'word-spacing':
        return '0px';
      case ValueKind.normal when name == 'font-family':
        return '"Times New Roman"';
      case ValueKind.number when name == 'line-height':
        final px = style.numberOf(prop) * _fontSize;
        return '${JsComputedStyle.trim(px)}px';
      case ValueKind.auto when name == 'min-width' || name == 'min-height':
        return switch (_inFlexOrGrid) {
          true => 'auto',
          false => '0px',
        };
    }
    final written = JsComputedStyle.serialize(atoms, style, prop);
    if (_verticalRadius(prop) case final vertical?) {
      return pair(written, vertical);
    }
    final hasVerticalSpacing =
        prop == Prop.borderSpacing &&
        style.kindOf(Prop.borderSpacingY) != ValueKind.auto;
    if (hasVerticalSpacing) {
      return pair(
        written,
        JsComputedStyle.serialize(atoms, style, Prop.borderSpacingY),
      );
    }
    if (prop == Prop.textIndent) {
      final bits = style.numberOf(Prop.textIndentMode).toInt();
      return TextIndentMode.write(written, bits);
    }
    if (written.isEmpty && name == 'caret-color') {
      return ComputedValue.color(_currentColor);
    }
    if (written.isEmpty) return _unmodeled[name] ?? '';
    return written;
  }

  static final RegExp _emLength = RegExp(
    r'(?<![\w.-])([+-]?(?:\d+\.?\d*|\.\d+))(r?em)\b',
  );

  /// [text] with its `em` and `rem` lengths in pixels, as a computed value
  /// is written.
  String _fontRelative(String text) {
    if (!text.contains('em')) return text;
    return text.replaceAllMapped(_emLength, (match) {
      final number = double.tryParse(match.group(1) ?? '') ?? 0;
      final size = switch (match.group(2)) {
        'rem' => 16.0,
        _ => _fontSize,
      };
      return '${JsComputedStyle.trim(number * size)}px';
    });
  }

  bool get _inFlexOrGrid {
    final box = parent;
    if (box == null) return false;
    return switch (box.display) {
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      _ => false,
    };
  }

  /// `quotes` as Chrome reports it: each mark a double-quoted string with
  /// its escapes resolved.
  static String _quotes(String text) {
    final marks =
        RegExp(
              r'"((?:[^"\\]|\\.)*)"|'
              "'((?:[^'\\\\]|\\\\.)*)'",
            )
            .allMatches(text)
            .map((match) => _unescaped(match.group(1) ?? match.group(2) ?? ''))
            .map((mark) => '"$mark"')
            .toList();
    if (marks.isEmpty) return text.trim();
    return marks.join(' ');
  }

  static String _unescaped(String text) => text.replaceAllMapped(
    RegExp(r'\\([0-9a-fA-F]{1,6}) ?|\\(.)'),
    (match) => switch (match.group(1)) {
      final hex? => String.fromCharCode(int.parse(hex, radix: 16)),
      null => match.group(2) ?? '',
    },
  );

  String _atom(int prop, String name) {
    final text = atoms.resolve(style.numberOf(prop).toInt());
    switch (name) {
      case 'animation-range-start' ||
          'animation-range-end' ||
          'view-timeline-inset':
        return _fontRelative(text);
      case 'aspect-ratio':
        return text.replaceAll(RegExp(r'\s*/\s*'), ' / ');
      case 'quotes':
        return _quotes(text);
      case 'font-family':
        return ComputedValue.families(text);
      case 'box-shadow' || 'text-shadow':
        return ComputedValue.shadows(
          text,
          currentColor: _currentColor,
          fontSize: _fontSize,
          text: name == 'text-shadow',
        );
      case 'transform':
        return ComputedValue.transform(text, fontSize: _fontSize) ?? text;
      case 'background-position' || 'mask-position':
        return PositionValue.computed(text);
      case 'background-image' || 'list-style-image' || 'mask-image':
        return ComputedValue.colors(
          ComputedValue.urls(text, baseUrl),
          currentColor: _currentColor,
        );
    }
    return JsComputedStyle.serialize(atoms, style, prop);
  }

  /// The vertical radius of the corner [prop] stands for, written, or
  /// `null` when [prop] is no corner or the corner is a circle.
  String? _verticalRadius(int prop) {
    final vertical = switch (prop) {
      Prop.borderTopLeftRadius => Prop.borderTopLeftRadiusY,
      Prop.borderTopRightRadius => Prop.borderTopRightRadiusY,
      Prop.borderBottomRightRadius => Prop.borderBottomRightRadiusY,
      Prop.borderBottomLeftRadius => Prop.borderBottomLeftRadiusY,
      _ => -1,
    };
    if (vertical < 0 || style.kindOf(vertical) == ValueKind.auto) return null;
    return JsComputedStyle.serialize(atoms, style, vertical);
  }

  String _named(String name) {
    final id = PropertyTable.idOf(name);
    if (id < 0) return _unmodeled[name] ?? '';
    return longhand(id, name);
  }

  /// A box of four sides written the shortest way.
  static String sides(List<String> values) {
    final [top, right, bottom, left] = values;
    if (left != right) return values.join(' ');
    if (bottom != top) return '$top $right $bottom';
    if (right != top) return '$top $right';
    return top;
  }

  /// Two values written once when they are the same.
  static String pair(String first, String second) {
    if (first == second) return first;
    return '$first $second';
  }

  static const _sides = ['top', 'right', 'bottom', 'left'];

  /// The shorthand [name], or `null` when it is none this writes.
  String? shorthand(String name) {
    switch (name) {
      case 'background-position-x' ||
          'background-position-y' ||
          'mask-position-x' ||
          'mask-position-y':
        final whole = _named(name.substring(0, name.length - 2));
        final axis = name.substring(name.length - 1);
        return PositionValue.axisText(
          switch (whole.isEmpty) {
            true => '0% 0%',
            false => whole,
          },
          axis,
        );
      case 'border-color' || 'border-style':
        final part = name.substring(7);
        return sides([for (final side in _sides) _named('border-$side-$part')]);
      case 'border-radius':
        const corners = [
          Prop.borderTopLeftRadius,
          Prop.borderTopRightRadius,
          Prop.borderBottomRightRadius,
          Prop.borderBottomLeftRadius,
        ];
        final horizontal = [
          for (final corner in corners)
            JsComputedStyle.serialize(atoms, style, corner),
        ];
        final vertical = [
          for (var index = 0; index < 4; index++)
            _verticalRadius(corners[index]) ?? horizontal[index],
        ];
        final across = sides(horizontal);
        final down = sides(vertical);
        if (across == down) return across;
        return '$across / $down';
      case 'border-top' || 'border-right' || 'border-bottom' || 'border-left':
        final side = name.substring(7);
        return [
          _named('border-$side-width'),
          _named('border-$side-style'),
          _named('border-$side-color'),
        ].join(' ');
      case 'border':
        final all = [
          for (final side in _sides) shorthand('border-$side') ?? '',
        ];
        if (all.any((side) => side != all.first)) return '';
        return all.first;
      case 'column-rule':
        // Chrome leaves out a style of none.
        return [
          _named('column-rule-width'),
          if (style.keywordOf(Prop.columnRuleStyle) != Kw.none)
            _named('column-rule-style'),
          _named('column-rule-color'),
        ].join(' ');
      case 'outline':
        return [
          _named('outline-color'),
          _named('outline-style'),
          _named('outline-width'),
        ].join(' ');
      case 'flex':
        return [
          _named('flex-grow'),
          _named('flex-shrink'),
          _named('flex-basis'),
        ].join(' ');
      case 'flex-flow':
        return '${_named('flex-direction')} ${_named('flex-wrap')}';
      case 'gap':
        return pair(_named('row-gap'), _named('column-gap'));
      case 'place-content':
        return pair(_named('align-content'), _named('justify-content'));
      case 'place-items':
        return pair(_named('align-items'), _named('justify-items'));
      case 'place-self':
        return pair(_named('align-self'), _named('justify-self'));
      case 'list-style':
        return [
          _named('list-style-position'),
          _named('list-style-image'),
          _named('list-style-type'),
        ].join(' ');
      case 'font-variant':
        return _named('font-variant-caps');
      case 'text-wrap':
        final mode = _named('text-wrap-mode');
        final wrapStyle = _named('text-wrap-style');
        if (wrapStyle == 'auto') return mode;
        if (mode == 'wrap') return wrapStyle;
        return '$mode $wrapStyle';
      case 'grid-area':
        final parts = [
          _named('grid-row-start'),
          _named('grid-column-start'),
          _named('grid-row-end'),
          _named('grid-column-end'),
        ];
        if (parts.every((part) => part == parts.first)) return parts.first;
        return parts.join(' / ');
      case 'text-decoration':
        final line = _named('text-decoration-line');
        if (line == 'none') return line;
        // The thickness, style and color are left out when they are the
        // initial ones: auto, solid, and the text's own color.
        final color = _named('text-decoration-color');
        final thickness = _named('text-decoration-thickness');
        return [
          line,
          if (thickness != 'auto') thickness,
          if (_named('text-decoration-style') != 'solid')
            _named('text-decoration-style'),
          if (color != ComputedValue.color(_currentColor)) color,
        ].join(' ');
      case 'transition':
        return _transition();
      case 'animation':
        return _animation();
      case 'animation-range':
        return TimelineValues.joinRange(
          _named('animation-range-start'),
          _named('animation-range-end'),
        );
      case 'scroll-timeline':
        return TimelineValues.joinScrollTimeline(
          _named('scroll-timeline-name'),
          _named('scroll-timeline-axis'),
        );
      case 'view-timeline':
        return TimelineValues.joinViewTimeline(
          _named('view-timeline-name'),
          _named('view-timeline-axis'),
          _named('view-timeline-inset'),
        );
      case 'font':
        return _font();
      case 'background':
        return _background();
    }
    return null;
  }

  List<String> _list(String name) {
    final text = _named(name);
    return ShorthandListSplit.commas(text);
  }

  String _transition() {
    final properties = _list('transition-property');
    final durations = _list('transition-duration');
    final timings = _list('transition-timing-function');
    final delays = _list('transition-delay');
    final layers = <String>[];
    for (var index = 0; index < properties.length; index++) {
      String at(List<String> from, String fallback) =>
          from.isEmpty ? fallback : from[index % from.length];
      final duration = at(durations, '0s');
      final timing = at(timings, 'ease');
      final delay = at(delays, '0s');
      final property = properties[index];
      final parts = [
        if (property != 'all') property,
        if (duration != '0s' || delay != '0s') duration,
        if (timing != 'ease') timing,
        if (delay != '0s') delay,
      ];
      layers.add(parts.isEmpty ? 'all' : parts.join(' '));
    }
    return layers.join(', ');
  }

  String _animation() {
    // The shorthand resets the timeline and the range, so it writes
    // nothing for an animation that has either.
    final plain =
        _named('animation-timeline') == 'auto' &&
        _named('animation-range-start') == 'normal' &&
        _named('animation-range-end') == 'normal';
    if (!plain) return '';
    final names = _list('animation-name');
    final durations = _list('animation-duration');
    final timings = _list('animation-timing-function');
    final delays = _list('animation-delay');
    final counts = _list('animation-iteration-count');
    final directions = _list('animation-direction');
    final fills = _list('animation-fill-mode');
    final states = _list('animation-play-state');
    final layers = <String>[];
    for (var index = 0; index < names.length; index++) {
      String at(List<String> from, String fallback) =>
          from.isEmpty ? fallback : from[index % from.length];
      final parts = <String>[
        if (at(durations, '0s') != '0s') at(durations, '0s'),
        if (at(timings, 'ease') != 'ease') at(timings, 'ease'),
        if (at(delays, '0s') != '0s') at(delays, '0s'),
        if (at(counts, '1') != '1') at(counts, '1'),
        if (at(directions, 'normal') != 'normal') at(directions, 'normal'),
        if (at(fills, 'none') != 'none') at(fills, 'none'),
        if (at(states, 'running') != 'running') at(states, 'running'),
        if (names[index] != 'none') names[index],
      ];
      layers.add(parts.isEmpty ? 'none' : parts.join(' '));
    }
    return layers.join(', ');
  }

  String _font() {
    final italic = _named('font-style');
    final caps = _named('font-variant-caps');
    final weight = _named('font-weight');
    final size = _named('font-size');
    final height = _named('line-height');
    final family = _named('font-family');
    final sized = switch (height == 'normal') {
      true => size,
      false => '$size / $height',
    };
    return [
      if (italic != 'normal') italic,
      if (caps != 'normal') caps,
      if (weight != '400') weight,
      sized,
      family,
    ].join(' ');
  }

  String _background() {
    return [
      _named('background-color'),
      _named('background-image'),
      _named('background-repeat'),
      _named('background-attachment'),
      '${_named('background-position')} / ${_named('background-size')}',
      _named('background-origin'),
      _named('background-clip'),
    ].join(' ');
  }
}

/// Splits a computed list on its top-level commas.
abstract final class ShorthandListSplit {
  static List<String> commas(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          parts.add(text.substring(start, index).trim());
          start = index + 1;
      }
    }
    parts.add(text.substring(start).trim());
    return parts;
  }
}
