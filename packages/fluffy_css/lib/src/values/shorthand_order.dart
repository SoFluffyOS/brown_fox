import 'package:fluffy_css/src/values/named_colors.dart';
import 'package:fluffy_css/src/values/system_colors.dart';
import 'package:fluffy_css/src/values/timeline_values.dart';

/// The words of a specified value in the order Chrome writes them, with what
/// a shorthand leaves out written as the browser does, for the properties
/// whose parts a page may give in any order.
///
/// Every function takes the text after the generic pass, which has put
/// keywords in lower case, colors as `rgb()` and numbers at their shortest,
/// and returns `null` for a value the property does not take.
abstract final class ShorthandOrder {
  /// [text] as the value of [property] in Chrome's order, `text` itself for a
  /// property with no rule here, or `null` for an invalid value.
  static String? apply(String property, String text) {
    if (_globals.contains(text)) return text;
    return switch (property) {
      'box-shadow' => _shadows(text, box: true),
      'text-shadow' => _shadows(text, box: false),
      'outline' => _outline(text),
      'column-rule' => _border(text),
      'border' ||
      'border-top' ||
      'border-right' ||
      'border-bottom' ||
      'border-left' ||
      'border-block' ||
      'border-inline' ||
      'border-block-start' ||
      'border-block-end' ||
      'border-inline-start' ||
      'border-inline-end' => _border(text),
      'list-style' => _listStyle(text),
      'animation' => _animation(text),
      'animation-timeline' ||
      'animation-range' ||
      'animation-range-start' ||
      'animation-range-end' ||
      'scroll-timeline' ||
      'scroll-timeline-name' ||
      'scroll-timeline-axis' ||
      'view-timeline' ||
      'view-timeline-name' ||
      'view-timeline-axis' ||
      'view-timeline-inset' ||
      'timeline-scope' => TimelineValues.canonical(property, text),
      'display' => _display(text),
      'color-scheme' => _colorScheme(text),
      'container-type' => _containerType(text),
      'transform-origin' ||
      'perspective-origin' ||
      'object-position' ||
      'background-position' ||
      'mask-position' => _position(text),
      'background-size' || 'mask-size' => _size(text),
      'background-repeat' || 'mask-repeat' => _repeat(text),
      'background' => _background(text),
      'columns' => _columns(text),
      'text-decoration' => _textDecoration(text),
      'flex-flow' => _flexFlow(text),
      'grid-auto-flow' => _autoFlow(text),
      'grid-column' || 'grid-row' => _gridLine(text),
      'white-space' => _whiteSpace(text),
      'gap' ||
      'grid-gap' ||
      'margin-inline' ||
      'margin-block' ||
      'padding-inline' ||
      'padding-block' ||
      'inset-inline' ||
      'inset-block' ||
      'border-spacing' => _repeated(text),
      'place-items' ||
      'place-content' ||
      'place-self' => _repeated(_firstBaseline(text)),
      'align-items' ||
      'align-self' ||
      'align-content' ||
      'justify-items' ||
      'justify-self' => _firstBaseline(text),
      'text-decoration-line' => _lines(text),
      'text-wrap' => _textWrap(text),
      'counter-reset' => _counters(text, 0),
      'counter-set' => _counters(text, 0),
      'counter-increment' => _counters(text, 1),
      'overscroll-behavior' => _repeated(text),
      'scroll-snap-type' => text.replaceAll(' proximity', ''),
      'fill-opacity' || 'stroke-opacity' => _percentAsNumber(text),
      'filter' || 'backdrop-filter' => _filter(text),
      'scale' => _scale(text),
      'translate' => _translate(text),
      'rotate' => _rotate(text),
      'aspect-ratio' => _aspectRatio(text),
      'transform' => _transform(text),
      _ => text,
    };
  }

  static const Set<String> _globals = {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
  };

  /// The pieces of [text] apart at the top level: spaces, or commas.
  static List<String> split(String text, {bool commas = false}) {
    final parts = <String>[];
    final current = StringBuffer();
    var depth = 0;
    int? quote;
    void flush() {
      if (current.isNotEmpty) parts.add(current.toString());
      current.clear();
    }

    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (quote != null) {
        current.writeCharCode(unit);
        if (unit == 0x5C && index + 1 < text.length) {
          current.writeCharCode(text.codeUnitAt(++index));
        } else if (unit == quote) {
          quote = null;
        }
        continue;
      }
      switch (unit) {
        case 0x22 || 0x27:
          quote = unit;
          current.writeCharCode(unit);
        case 0x28:
          depth++;
          current.writeCharCode(unit);
        case 0x29:
          depth--;
          current.writeCharCode(unit);
        case 0x2C when depth == 0 && commas:
          flush();
        case 0x20 when depth == 0 && !commas:
          flush();
        case 0x20 when depth == 0 && commas && current.isEmpty:
          break;
        default:
          current.writeCharCode(unit);
      }
    }
    flush();
    return parts;
  }

  static final RegExp _dimension = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?([a-z%]*)$',
  );

  static bool _isLength(String token) {
    if (token.startsWith(RegExp(r'(calc|min|max|clamp)\('))) return true;
    final match = _dimension.firstMatch(token);
    if (match == null) return false;
    final unit = match.group(1) ?? '';
    return unit.isNotEmpty || token == '0';
  }

  static bool _isNumber(String token) =>
      _dimension.firstMatch(token)?.group(1) == '';

  static bool _isColor(String token) {
    if (namedColors.containsKey(token) || SystemColors.named(token) != null) {
      return true;
    }
    if (token == 'currentcolor' || token == 'transparent') return true;
    return token.startsWith(
      RegExp(
        r'(rgb|rgba|hsl|hsla|hwb|lab|lch|oklab|oklch|color|color-mix|'
        r'light-dark)\(',
      ),
    );
  }

  static String _length(String token) => switch (token) {
    '0' => '0px',
    _ => token,
  };

  /// A layer of a shadow: `[color] x y [blur [spread]] [inset]`.
  static String? _shadowLayer(String layer, {required bool box}) {
    String? color;
    var inset = false;
    final lengths = <String>[];
    for (final token in split(layer)) {
      if (token == 'inset' && box && !inset) {
        inset = true;
      } else if (_isColor(token) && color == null) {
        color = token;
      } else if (_isLength(token)) {
        lengths.add(_length(token));
      } else {
        return null;
      }
    }
    final most = switch (box) {
      true => 4,
      false => 3,
    };
    if (lengths.length < 2 || lengths.length > most) return null;
    if (lengths.length > 2 && lengths[2].startsWith('-')) return null;
    return [?color, ...lengths, if (inset) 'inset'].join(' ');
  }

  static String? _shadows(String text, {required bool box}) {
    if (text == 'none') return text;
    final layers = <String>[];
    for (final layer in split(text, commas: true)) {
      final written = _shadowLayer(layer, box: box);
      if (written == null) return null;
      layers.add(written);
    }
    return layers.join(', ');
  }

  /// `drop-shadow()` of a filter: the color first, as in a shadow.
  static String? dropShadow(String inner) => _shadowLayer(inner, box: false);

  static const Set<String> _lineStyles = {
    'none',
    'hidden',
    'dotted',
    'dashed',
    'solid',
    'double',
    'groove',
    'ridge',
    'inset',
    'outset',
  };

  static const Set<String> _widths = {'thin', 'medium', 'thick'};

  static String? _outline(String text) {
    String? width;
    String? style;
    String? color;
    for (final token in split(text)) {
      if ((_widths.contains(token) || _isLength(token)) && width == null) {
        width = _length(token);
      } else if ((_lineStyles.contains(token) || token == 'auto') &&
          style == null) {
        style = token;
      } else if ((_isColor(token) || token == 'invert') && color == null) {
        color = token;
      } else {
        return null;
      }
    }
    return [?color, ?style, ?width].join(' ');
  }

  /// A border, which leaves out the parts that have their initial value, and
  /// all of them as nothing.
  static String? _border(String text) {
    String? width;
    String? style;
    String? color;
    for (final token in split(text)) {
      if ((_widths.contains(token) || _isLength(token)) && width == null) {
        width = _length(token);
      } else if (_lineStyles.contains(token) && style == null) {
        style = token;
      } else if (_isColor(token) && color == null) {
        color = token;
      } else {
        return null;
      }
    }
    return [
      if (width != null && width != 'medium') width,
      if (style != null && style != 'none') style,
      if (color != null && color != 'currentcolor') color,
    ].join(' ');
  }

  static String? _listStyle(String text) {
    String? position;
    String? image;
    String? type;
    for (final token in split(text)) {
      final isImage =
          token.startsWith('url(') ||
          token.contains('gradient(') ||
          token.startsWith('image-set(');
      if ((token == 'inside' || token == 'outside') && position == null) {
        position = token;
      } else if (isImage && image == null) {
        image = token;
      } else if (type == null && !isImage) {
        type = token;
      } else if (token == 'none' && image == null) {
        image = token;
      } else {
        return null;
      }
    }
    return [?position, ?image, ?type].join(' ');
  }

  static const Set<String> _timings = {
    'linear',
    'ease',
    'ease-in',
    'ease-out',
    'ease-in-out',
    'step-start',
    'step-end',
  };

  static final RegExp _time = RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)m?s$');

  /// `animation` with all of its longhands, each layer in the order
  /// duration, timing, delay, count, direction, fill, play state, name.
  static String? _animation(String text) {
    final layers = <String>[];
    for (final layer in split(text, commas: true)) {
      String? name;
      final times = <String>[];
      String? timing;
      String? count;
      String? direction;
      String? fill;
      String? state;
      for (final written in split(layer)) {
        final token = written.toLowerCase();
        final isTiming =
            _timings.contains(token) ||
            token.startsWith(RegExp(r'(cubic-bezier|steps|linear)\('));
        if (_time.hasMatch(token) && times.length < 2) {
          times.add(token);
        } else if (isTiming && timing == null) {
          timing = token;
        } else if ((token == 'infinite' || _isNumber(token)) && count == null) {
          if (token.startsWith('-')) return null;
          count = token;
        } else if (const {
              'normal',
              'reverse',
              'alternate',
              'alternate-reverse',
            }.contains(token) &&
            direction == null) {
          direction = token;
        } else if (const {'forwards', 'backwards', 'both'}.contains(token) &&
            fill == null) {
          fill = token;
        } else if (const {'running', 'paused'}.contains(token) &&
            state == null) {
          state = token;
        } else if (token == 'none' && fill == null && name != null) {
          fill = token;
        } else if (name == null && !_isNumber(token)) {
          name = written;
        } else {
          return null;
        }
      }
      layers.add(
        [
          times.isNotEmpty ? times[0] : 'auto',
          timing ?? 'ease',
          times.length > 1 ? times[1] : '0s',
          count ?? '1',
          direction ?? 'normal',
          fill ?? 'none',
          state ?? 'running',
          name ?? 'none',
        ].join(' '),
      );
    }
    return layers.join(', ');
  }

  /// A `display` of two or three words, written as the one word it stands
  /// for, or as its words when it has none.
  static String? _display(String text) {
    final words = split(text);
    if (words.length < 2) {
      return switch (text) {
        'flow' => 'block',
        _ => text,
      };
    }
    final set = words.toSet();
    if (set.length != words.length) return null;
    final listItem = set.remove('list-item');
    final inline = set.remove('inline');
    final block = set.remove('block');
    if (inline && block) return null;
    final outer = switch (inline) {
      true => 'inline',
      false => 'block',
    };
    if (set.length > 1) return null;
    final inner = switch (set.isEmpty) {
      true => 'flow',
      false => set.single,
    };
    if (listItem) {
      return switch ((outer, inner)) {
        ('block', 'flow') => 'list-item',
        ('inline', 'flow') => 'inline list-item',
        ('block', 'flow-root') => 'flow-root list-item',
        ('inline', 'flow-root') => 'inline flow-root list-item',
        _ => null,
      };
    }
    return switch ((outer, inner)) {
      ('block', 'flow') => 'block',
      ('inline', 'flow') => 'inline',
      ('block', 'flow-root') => 'flow-root',
      ('inline', 'flow-root') => 'inline-block',
      ('block', 'flex') => 'flex',
      ('inline', 'flex') => 'inline-flex',
      ('block', 'grid') => 'grid',
      ('inline', 'grid') => 'inline-grid',
      ('block', 'table') => 'table',
      ('inline', 'table') => 'inline-table',
      ('inline', 'ruby') => 'ruby',
      ('block', 'ruby') => 'block ruby',
      ('inline', 'math') => 'math',
      ('block', 'math') => 'block math',
      _ => null,
    };
  }

  /// `container-type` with the size first and the state queries after it.
  static String? _containerType(String text) {
    final words = split(text);
    if (words.length < 2) return text;
    const sizes = {'size', 'inline-size'};
    return [
      ...words.where(sizes.contains),
      ...words.where((word) => !sizes.contains(word)),
    ].join(' ');
  }

  /// `color-scheme` with `only` last.
  static String? _colorScheme(String text) {
    final words = split(text);
    if (!words.contains('only')) return text;
    return [...words.where((word) => word != 'only'), 'only'].join(' ');
  }

  static const Set<String> _horizontal = {'left', 'right'};
  static const Set<String> _vertical = {'top', 'bottom'};

  /// One layer of a position as two values, the horizontal one first.
  static String? _positionLayer(String layer) {
    final tokens = split(layer);
    bool isOffset(String token) => _isLength(token) || token.endsWith('%');
    String zero(String token) => _length(token);
    if (tokens.length == 1) {
      final only = tokens.single;
      if (only == 'center') return 'center center';
      if (_vertical.contains(only)) return 'center $only';
      if (_horizontal.contains(only) || isOffset(only)) {
        return '${zero(only)} center';
      }
      return null;
    }
    if (tokens.length == 2) {
      var [first, second] = tokens;
      bool isWord(String token) =>
          token == 'center' ||
          _horizontal.contains(token) ||
          _vertical.contains(token);
      final flipped = _vertical.contains(first) || _horizontal.contains(second);
      if (flipped) {
        // Only keywords may come in the other order.
        if (!isWord(first) || !isWord(second)) return null;
        (first, second) = (second, first);
      }
      final firstOk =
          first == 'center' || _horizontal.contains(first) || isOffset(first);
      final secondOk =
          second == 'center' || _vertical.contains(second) || isOffset(second);
      if (!firstOk || !secondOk) return null;
      return '${zero(first)} ${zero(second)}';
    }
    return layer;
  }

  static String? _position(String text) {
    final layers = <String>[];
    for (final layer in split(text, commas: true)) {
      final written = _positionLayer(layer);
      if (written == null) return null;
      layers.add(written);
    }
    return layers.join(', ');
  }

  static String? _size(String text) {
    final layers = <String>[];
    for (final layer in split(text, commas: true)) {
      layers.add(_sizeLayer(layer) ?? '');
      if (layers.last.isEmpty) return null;
    }
    return layers.join(', ');
  }

  static String? _sizeLayer(String layer) {
    final tokens = split(layer);
    bool ok(String token) =>
        token == 'auto' || _isLength(token) || token.endsWith('%');
    if (tokens.length == 1) {
      final only = tokens.single;
      if (only == 'cover' || only == 'contain' || only == 'auto') return only;
      if (ok(only)) return '${_length(only)} auto';
      return null;
    }
    if (tokens.length == 2 && tokens.every(ok)) {
      if (tokens.every((token) => token == 'auto')) return 'auto';
      return tokens.map(_length).join(' ');
    }
    return null;
  }

  static String? _repeat(String text) {
    final layers = <String>[];
    for (final layer in split(text, commas: true)) {
      final written = _repeatLayer(layer);
      if (written == null) return null;
      layers.add(written);
    }
    return layers.join(', ');
  }

  static String? _repeatLayer(String layer) {
    final tokens = split(layer);
    const styles = {'repeat', 'space', 'round', 'no-repeat'};
    if (tokens.length == 1) {
      final only = tokens.single;
      if (only == 'repeat-x' || only == 'repeat-y' || styles.contains(only)) {
        return only;
      }
      return null;
    }
    if (tokens.length != 2 || !tokens.every(styles.contains)) return null;
    final [horizontal, vertical] = tokens;
    if (horizontal == vertical) return horizontal;
    if (horizontal == 'repeat' && vertical == 'no-repeat') return 'repeat-x';
    if (horizontal == 'no-repeat' && vertical == 'repeat') return 'repeat-y';
    return layer;
  }

  static const Set<String> _boxes = {
    'border-box',
    'padding-box',
    'content-box',
  };

  static bool _isImage(String token) =>
      token == 'none' ||
      token.startsWith('url(') ||
      token.contains('gradient(') ||
      token.startsWith('image-set(');

  /// `background`: per layer the image, the position and size, the repeat,
  /// the attachment and the boxes, the color after the last layer.
  static String? _background(String text) {
    final layers = split(text, commas: true);
    final out = <String>[];
    String? color;
    for (var index = 0; index < layers.length; index++) {
      String? image;
      final position = <String>[];
      final size = <String>[];
      final repeat = <String>[];
      String? attachment;
      final boxes = <String>[];
      var afterSlash = false;
      for (final token in split(layers[index])) {
        if (token == '/') {
          afterSlash = true;
        } else if (_isImage(token) && image == null) {
          image = token;
        } else if (_isColor(token) && color == null) {
          if (index != layers.length - 1) return null;
          color = token;
        } else if (const {
          'repeat',
          'no-repeat',
          'repeat-x',
          'repeat-y',
          'space',
          'round',
        }.contains(token)) {
          repeat.add(token);
        } else if (const {'scroll', 'fixed', 'local'}.contains(token)) {
          attachment = token;
        } else if (_boxes.contains(token) || token == 'text') {
          boxes.add(token);
        } else if (afterSlash) {
          size.add(token);
        } else {
          position.add(token);
        }
      }
      final parts = <String>[?image];
      if (position.isNotEmpty) {
        final written = _positionLayer(position.join(' '));
        if (written == null) return null;
        final sized = switch (size.isEmpty) {
          true => '',
          false => ' / ${_sizeLayer(size.join(' ')) ?? size.join(' ')}',
        };
        parts.add('$written$sized');
      }
      if (repeat.isNotEmpty) {
        final written = _repeatLayer(repeat.join(' '));
        if (written == null) return null;
        parts.add(written);
      }
      if (attachment != null) parts.add(attachment);
      if (boxes.isNotEmpty) {
        parts.addAll(switch (boxes.length) {
          1 => [boxes.single, boxes.single],
          _ => boxes,
        });
      }
      if (index == layers.length - 1 && color != null) parts.add(color);
      if (parts.isEmpty) return null;
      out.add(parts.join(' '));
    }
    return out.join(', ');
  }

  /// `columns` with the width first and what is `auto` left out.
  static String? _columns(String text) {
    var tokens = split(text.replaceAll('/', ' / '));
    // The column height after a slash is written when it is not `auto`.
    String? height;
    final slash = tokens.indexOf('/');
    if (slash >= 0) {
      if (slash == 0 || slash != tokens.length - 2) return null;
      final written = tokens.last;
      if (written != 'auto') {
        if (!_isLength(written)) return null;
        height = _length(written);
      }
      tokens = tokens.sublist(0, slash);
    }
    if (tokens.isEmpty || tokens.length > 2) return null;
    String? width;
    String? count;
    for (final token in tokens) {
      if (token == 'auto') continue;
      if (_isNumber(token) && count == null) {
        count = token;
      } else if (_isLength(token) && width == null) {
        width = _length(token);
      } else {
        return null;
      }
    }
    final parts = [?width, ?count];
    final written = switch (parts.isEmpty) {
      true => 'auto',
      false => parts.join(' '),
    };
    if (height == null) return written;
    return '$written / $height';
  }

  /// The `text-decoration-line` values that stand alone.
  static const Set<String> _loneLines = {
    'none',
    'spelling-error',
    'grammar-error',
  };

  static String? _textDecoration(String text) {
    final lines = <String>[];
    String? style;
    String? thickness;
    String? color;
    for (final token in split(text)) {
      if (const {
        'underline',
        'overline',
        'line-through',
        'blink',
      }.contains(token)) {
        if (lines.any(_loneLines.contains)) return null;
        lines.add(token);
      } else if (_loneLines.contains(token)) {
        // Each of these is the whole line on its own.
        if (lines.isNotEmpty) return null;
        lines.add(token);
      } else if (const {
        'solid',
        'double',
        'dotted',
        'dashed',
        'wavy',
      }.contains(token)) {
        style = token;
      } else if (_isColor(token)) {
        color = token;
      } else if (token == 'auto' || token == 'from-font' || _isLength(token)) {
        thickness = _length(token);
      } else {
        return null;
      }
    }
    const order = ['underline', 'overline', 'line-through', 'blink'];
    final sorted = [
      for (final word in order)
        if (lines.contains(word)) word,
    ];
    final line = switch (sorted.isEmpty) {
      true => lines,
      false => sorted,
    };
    final hasOther = style != null || thickness != null || color != null;
    return [
      if (!(line.length == 1 && line.single == 'none' && hasOther)) ...line,
      if (style != null && style != 'solid') style,
      if (thickness != null && thickness != 'auto') thickness,
      ?color,
    ].join(' ');
  }

  static String? _flexFlow(String text) {
    String? direction;
    String? wrap;
    for (final token in split(text)) {
      if (const {
            'row',
            'row-reverse',
            'column',
            'column-reverse',
          }.contains(token) &&
          direction == null) {
        direction = token;
      } else if (const {'nowrap', 'wrap', 'wrap-reverse'}.contains(token) &&
          wrap == null) {
        wrap = token;
      } else {
        return null;
      }
    }
    final parts = [
      if (direction != null && direction != 'row') direction,
      if (wrap != null && wrap != 'nowrap') wrap,
    ];
    return switch (parts.isEmpty) {
      true => 'row',
      false => parts.join(' '),
    };
  }

  static String? _autoFlow(String text) {
    final tokens = split(text);
    if (tokens.isEmpty || tokens.length > 2) return null;
    String? axis;
    var dense = false;
    for (final token in tokens) {
      if ((token == 'row' || token == 'column') && axis == null) {
        axis = token;
      } else if (token == 'dense' && !dense) {
        dense = true;
      } else {
        return null;
      }
    }
    if (axis == 'row' && dense) return 'dense';
    return [?axis, if (dense) 'dense'].join(' ');
  }

  /// `grid-column` and `grid-row` without an end that is `auto` or repeats
  /// the start's name.
  static String? _gridLine(String text) {
    if (!text.contains(' / ')) return text;
    final parts = text.split(' / ');
    if (parts.length != 2) return text;
    final [start, end] = parts;
    final isName = RegExp(r'^-?[a-z_][\w-]*$').hasMatch(start);
    if (end == 'auto' || (end == start && isName && start != 'auto')) {
      return start;
    }
    return text;
  }

  static String? _whiteSpace(String text) {
    final tokens = split(text);
    const parts = {'collapse', 'preserve', 'preserve-breaks', 'wrap'};
    if (!tokens.any(parts.contains)) return text;
    String? collapse;
    String? wrap;
    for (final token in tokens) {
      if (const {
        'collapse',
        'preserve',
        'preserve-breaks',
        'break-spaces',
      }.contains(token)) {
        collapse = token;
      } else if (token == 'wrap' || token == 'nowrap') {
        wrap = token;
      } else {
        return null;
      }
    }
    final oneLine = wrap == 'nowrap';
    return switch (collapse) {
      'preserve' when oneLine => 'pre',
      'preserve' => 'pre-wrap',
      'preserve-breaks' when oneLine => 'preserve-breaks nowrap',
      'preserve-breaks' => 'pre-line',
      'break-spaces' when oneLine => 'break-spaces nowrap',
      'break-spaces' => 'break-spaces',
      _ when oneLine => 'nowrap',
      _ => 'normal',
    };
  }

  static String _firstBaseline(String text) =>
      text.replaceAll('first baseline', 'baseline');

  static const Set<String> _filterFunctions = {
    'blur',
    'brightness',
    'contrast',
    'drop-shadow',
    'grayscale',
    'hue-rotate',
    'invert',
    'opacity',
    'saturate',
    'sepia',
  };

  /// `filter` of functions Chrome knows, or `none`, or a `url()`.
  static String? _filter(String text) {
    if (text == 'none') return text;
    for (final call in split(text)) {
      if (call.startsWith('url(')) continue;
      final open = call.indexOf('(');
      if (open <= 0 || !_filterFunctions.contains(call.substring(0, open))) {
        return null;
      }
    }
    return text;
  }

  static String? _textWrap(String text) {
    String? mode;
    String? style;
    for (final token in split(text)) {
      if ((token == 'wrap' || token == 'nowrap') && mode == null) {
        mode = token;
      } else if (const {
            'auto',
            'balance',
            'pretty',
            'stable',
          }.contains(token) &&
          style == null) {
        style = token;
      } else {
        return null;
      }
    }
    final parts = [
      if (mode == 'nowrap' || (style == null || style == 'auto')) ?mode,
      if (style != null && style != 'auto') style,
    ];
    return switch (parts.isEmpty) {
      true => 'wrap',
      false => parts.join(' '),
    };
  }

  /// `counter-reset` and its kin: each name with the number it counts from,
  /// which is written even when it is the default.
  static String? _counters(String text, int fallback) {
    if (text == 'none') return text;
    final tokens = split(text);
    final out = <String>[];
    for (var index = 0; index < tokens.length; index++) {
      final name = tokens[index];
      if (!RegExp(r'^-?[A-Za-z_][\w-]*$').hasMatch(name)) return null;
      final next = switch (index + 1 < tokens.length) {
        true => tokens[index + 1],
        false => '',
      };
      if (RegExp(r'^[+-]?\d+$').hasMatch(next)) {
        out.add('$name $next');
        index++;
      } else {
        out.add('$name $fallback');
      }
    }
    return out.join(' ');
  }

  /// The lines of a `text-decoration-line` in Chrome's order.
  static String? _lines(String text) {
    final words = split(text);
    if (words.length < 2) return text;
    const order = ['underline', 'overline', 'line-through', 'blink'];
    if (!words.every(order.contains)) return null;
    return [
      for (final word in order)
        if (words.contains(word)) word,
    ].join(' ');
  }

  /// Two values that are the same written once.
  static String? _repeated(String text) {
    final tokens = split(text);
    if (tokens.length == 2 && tokens.first == tokens.last) return tokens.first;
    return text;
  }

  /// `scale` without a depth of 1 and with one value for two that are the
  /// same.
  static String? _scale(String text) {
    final tokens = [
      for (final token in split(text))
        switch (token.endsWith('%')) {
          true => _percentAsNumber(token),
          false => token,
        },
    ];
    if (tokens.length == 3 && tokens[2] == '1') tokens.removeLast();
    if (tokens.length == 2 && tokens[0] == tokens[1]) tokens.removeLast();
    return tokens.join(' ');
  }

  static String _percentAsNumber(String token) {
    if (!token.endsWith('%')) return token;
    final percent = double.tryParse(token.substring(0, token.length - 1));
    if (percent == null) return token;
    final number = percent / 100;
    if (number == number.truncateToDouble()) return number.toInt().toString();
    return number.toString();
  }

  static String? _translate(String text) {
    final tokens = split(text).map(_length).toList();
    final zeros = {'0px'};
    if (tokens.length == 3 && zeros.contains(tokens[2])) tokens.removeLast();
    if (tokens.length == 2 && zeros.contains(tokens[1])) tokens.removeLast();
    return tokens.join(' ');
  }

  static String? _rotate(String text) {
    final tokens = split(text);
    if (tokens.length == 4) {
      final axis = tokens.take(3).join(' ');
      final angle = tokens.last;
      return switch (axis) {
        '1 0 0' => 'x $angle',
        '0 1 0' => 'y $angle',
        '0 0 1' => angle,
        _ => text,
      };
    }
    if (tokens.length == 2 && tokens.first == 'z') return tokens.last;
    return text;
  }

  static String? _aspectRatio(String text) {
    final tokens = split(text);
    if (!tokens.contains('auto') || tokens.length == 1) return text;
    return ['auto', ...tokens.where((token) => token != 'auto')].join(' ');
  }

  static const Set<String> _sizeWords = {
    'xx-small',
    'x-small',
    'small',
    'medium',
    'large',
    'x-large',
    'xx-large',
    'xxx-large',
    'larger',
    'smaller',
    'math',
  };

  static const Set<String> _stretches = {
    'ultra-condensed',
    'extra-condensed',
    'condensed',
    'semi-condensed',
    'semi-expanded',
    'expanded',
    'extra-expanded',
    'ultra-expanded',
  };

  static final RegExp _angle = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:deg|grad|rad|turn)$',
  );

  /// `font` with the style, variant, weight and stretch in that order, what
  /// is `normal` left out, and the family's names written by [families].
  static String? font(String text, String Function(String) families) {
    final tokens = split(text);
    var sizeAt = -1;
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index];
      final isAngle = _angle.hasMatch(token);
      final isSize =
          _sizeWords.contains(token) ||
          (_isLength(token) && token != '0' && !isAngle) ||
          token.endsWith('%') ||
          token.startsWith(RegExp(r'(calc|min|max|clamp)\('));
      if (isSize) {
        sizeAt = index;
        break;
      }
    }
    if (sizeAt < 0) return text;
    String? style;
    String? variant;
    String? weight;
    String? stretch;
    final before = tokens.sublist(0, sizeAt);
    for (var index = 0; index < before.length; index++) {
      final token = before[index];
      if (token == 'normal') continue;
      if (token == 'italic' && style == null) {
        style = token;
      } else if (token == 'oblique' && style == null) {
        style = token;
        if (index + 1 < before.length && _angle.hasMatch(before[index + 1])) {
          style = '$token ${before[++index]}';
        }
      } else if (token == 'small-caps' && variant == null) {
        variant = token;
      } else if ((const {'bold', 'bolder', 'lighter'}.contains(token) ||
              _isNumber(token)) &&
          weight == null) {
        weight = token;
      } else if (_stretches.contains(token) && stretch == null) {
        stretch = token;
      } else {
        return null;
      }
    }
    var size = tokens[sizeAt];
    var rest = tokens.sublist(sizeAt + 1);
    if (rest.isNotEmpty && rest.first == '/') {
      if (rest.length < 3) return null;
      if (rest[1] != 'normal') size = '$size / ${rest[1]}';
      rest = rest.sublist(2);
    }
    if (rest.isEmpty) return null;
    final family = families(rest.join(' '));
    return [?style, ?variant, ?weight, ?stretch, size, family].join(' ');
  }

  static const Map<String, List<String>> _transformArguments = {
    'matrix': ['n', 'n', 'n', 'n', 'n', 'n'],
    'translate': ['l', 'l?'],
    'translatex': ['l'],
    'translatey': ['l'],
    'translatez': ['l'],
    'translate3d': ['l', 'l', 'l'],
    'scale': ['n', 'n?'],
    'scalex': ['n'],
    'scaley': ['n'],
    'scalez': ['n'],
    'scale3d': ['n', 'n', 'n'],
    'rotate': ['a'],
    'rotatex': ['a'],
    'rotatey': ['a'],
    'rotatez': ['a'],
    'rotate3d': ['n', 'n', 'n', 'a'],
    'skew': ['a', 'a?'],
    'skewx': ['a'],
    'skewy': ['a'],
    'perspective': ['l'],
  };

  /// A `transform` list of functions this knows, each with arguments of the
  /// kinds it takes; `matrix3d` and anything else is let through.
  static String? _transform(String text) {
    if (text == 'none') return text;
    final functions = split(text);
    for (final call in functions) {
      final open = call.indexOf('(');
      if (open <= 0 || !call.endsWith(')')) return null;
      final name = call.substring(0, open).toLowerCase();
      if (name == 'matrix3d') continue;
      final shape = _transformArguments[name];
      if (shape == null) return null;
      final args = split(
        call.substring(open + 1, call.length - 1),
        commas: true,
      );
      final required = shape.where((kind) => !kind.endsWith('?')).length;
      if (args.length < required || args.length > shape.length) return null;
      for (var index = 0; index < args.length; index++) {
        final kind = shape[index].replaceAll('?', '');
        final arg = args[index];
        final math = arg.startsWith(RegExp(r'(calc|min|max|clamp)\('));
        if (math) continue;
        final fits = switch (kind) {
          'n' => _isNumber(arg) || arg.endsWith('%'),
          'l' => _isLength(arg) || arg.endsWith('%'),
          _ => _isLength(arg) && arg != '0' || arg == '0' || arg == '0deg',
        };
        if (!fits) return null;
        if (kind == 'a' && _isNumber(arg) && arg != '0') return null;
      }
    }
    return text;
  }
}
