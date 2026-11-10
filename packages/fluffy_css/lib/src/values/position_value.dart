import 'package:fluffy_css/src/values/value_parser.dart';

/// One axis of a background or mask position: a share of the room left
/// around the image and a length, which add up as `calc()` does, and whether
/// a percentage was written for it, which `calc()` keeps even at zero.
typedef PositionAxis = ({double percent, double px, bool hasPercent});

/// `background-position` and `mask-position` as text: each comma separated
/// layer read as the two axes Chrome treats as properties of their own, the
/// keywords as their percentages and the edge offsets (`right 10px`) as a
/// percentage with a length taken from it.
abstract final class PositionValue {
  /// Starts the value a `background-position-x` or `-y` declaration leaves
  /// in `background-position`, for the cascade to merge with what the
  /// property holds at that point: `\u0001x 10px`.
  static const String partialMarker = '\u0001';

  /// The marked value of a declaration of the [axis] (`x` or `y`) longhand
  /// with [value], or `null` when [value] is not a position of that axis.
  static String? partial(String axis, String value) {
    final layers = <String>[];
    for (final layer in _split(value)) {
      if (_axis(ValueParser.tokens(layer.toLowerCase()), axis) == null) {
        return null;
      }
      layers.add(layer.trim());
    }
    if (layers.isEmpty) return null;
    return '$partialMarker$axis ${layers.join(', ')}';
  }

  /// Whether [text] is a value [partial] made.
  static bool isPartial(String text) => text.startsWith(partialMarker);

  /// What a position that holds [current] (`null` for none written) comes to
  /// with the axis of the [partial] value replaced.
  static String merge(String? current, String partial) {
    final axis = partial[1];
    final replacement = _split(partial.substring(3));
    final held = switch (current) {
      final String text when !isPartial(text) => parse(text),
      _ => null,
    };
    final layers = held ?? const [(_start, _start)];
    final count = layers.length > replacement.length
        ? layers.length
        : replacement.length;
    final merged = <String>[];
    for (var index = 0; index < count; index++) {
      final (x, y) = layers[index % layers.length];
      final given = _axis(
        ValueParser.tokens(
          replacement[index % replacement.length].toLowerCase(),
        ),
        axis,
      );
      if (given == null) continue;
      merged.add(switch (axis) {
        'x' => '${write(given)} ${write(y)}',
        _ => '${write(x)} ${write(given)}',
      });
    }
    return merged.join(', ');
  }

  static const PositionAxis _start = (percent: 0, px: 0, hasPercent: true);

  /// [text] as a computed value is written: keywords as percentages and
  /// every layer as two lengths or percentages. Text this does not read is
  /// given back as it is.
  static String computed(String text) {
    final layers = parse(text);
    if (layers == null) return text;
    return [
      for (final (x, y) in layers) '${write(x)} ${write(y)}',
    ].join(', ');
  }

  /// The `x` or `y` values of every layer of [text], as the longhand of
  /// that axis computes to.
  static String axisText(String text, String axis) {
    final layers = parse(text);
    if (layers == null) return text;
    return [
      for (final (x, y) in layers)
        write(switch (axis) {
          'x' => x,
          _ => y,
        }),
    ].join(', ');
  }

  /// The layers of [text], each as its x and y axis, or `null` when a word
  /// is not one this reads (units that need the font or viewport).
  static List<(PositionAxis, PositionAxis)>? parse(String text) {
    final layers = <(PositionAxis, PositionAxis)>[];
    for (final layer in _split(text)) {
      final axes = _layer(ValueParser.tokens(layer.toLowerCase()));
      if (axes == null) return null;
      layers.add(axes);
    }
    if (layers.isEmpty) return null;
    return layers;
  }

  static List<String> _split(String text) {
    final layers = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          layers.add(text.substring(start, index));
          start = index + 1;
      }
    }
    layers.add(text.substring(start));
    return layers;
  }

  static PositionAxis? _length(String token) {
    final value = ValueParser.length(token);
    if (value == null || value.math != null) return null;
    final relative =
        value.em != 0 ||
        value.rem != 0 ||
        value.vw != 0 ||
        value.vh != 0 ||
        value.ch != 0 ||
        value.ex != 0;
    if (relative) {
      return null;
    }
    return (
      percent: value.percent,
      px: value.px,
      hasPercent: value.percent != 0 || token.contains('%'),
    );
  }

  /// The axis a keyword stands on, `null` for `center` and for a length,
  /// and where it sits along it.
  static (String?, double)? _keyword(String word) => switch (word) {
    'left' => ('x', 0),
    'right' => ('x', 100),
    'top' => ('y', 0),
    'bottom' => ('y', 100),
    'center' => (null, 50),
    _ => null,
  };

  static (PositionAxis, PositionAxis)? _layer(List<String> words) {
    const center = (percent: 50.0, px: 0.0, hasPercent: true);
    if (words.isEmpty || words.length > 4) return null;
    if (words.length > 2) return _edges(words);
    final axes = <(String?, PositionAxis)>[];
    for (final word in words) {
      if (_keyword(word) case (final axis, final at)?) {
        axes.add((axis, _share(at)));
        continue;
      }
      final length = _length(word);
      if (length == null) return null;
      axes.add((null, length));
    }
    final (firstAxis, first) = axes.first;
    if (axes.length == 1) {
      return switch (firstAxis) {
        'y' => (center, first),
        _ => (first, center),
      };
    }
    final (secondAxis, second) = axes.last;
    final swapped = firstAxis == 'y' || secondAxis == 'x';
    final fits = switch (swapped) {
      true => firstAxis != 'x' && secondAxis != 'y',
      false => firstAxis != 'y' && secondAxis != 'x',
    };
    if (!fits) return null;
    return switch (swapped) {
      true => (second, first),
      false => (first, second),
    };
  }

  /// The three and four word forms: each keyword with the offset after it.
  static (PositionAxis, PositionAxis)? _edges(List<String> words) {
    PositionAxis? x;
    PositionAxis? y;
    var index = 0;
    while (index < words.length) {
      final word = words[index++];
      final keyword = _keyword(word);
      if (keyword == null) return null;
      final (axis, at) = keyword;
      var place = _share(at);
      if (index < words.length && _keyword(words[index]) == null) {
        final offset = _length(words[index++]);
        if (offset == null || axis == null) return null;
        final sign = switch (at) {
          0.0 => 1.0,
          _ => -1.0,
        };
        place = (
          percent: at + sign * offset.percent,
          px: sign * offset.px,
          hasPercent: true,
        );
      }
      switch (axis) {
        case 'x':
          if (x != null) return null;
          x = place;
        case 'y':
          if (y != null) return null;
          y = place;
        case _:
          // `center` takes whichever axis is still free.
          if (x == null) {
            x = place;
          } else if (y == null) {
            y = place;
          } else {
            return null;
          }
      }
    }
    if (x == null || y == null) return null;
    return (x, y);
  }

  static PositionAxis _share(double percent) =>
      (percent: percent, px: 0, hasPercent: true);

  static String write(PositionAxis axis) {
    String number(double value) {
      final text = value.toStringAsFixed(4);
      return text.replaceFirst(RegExp(r'\.?0+$'), '');
    }

    if (!axis.hasPercent) return '${number(axis.px)}px';
    if (axis.px == 0) return '${number(axis.percent)}%';
    final sign = switch (axis.px < 0) {
      true => '-',
      false => '+',
    };
    return 'calc(${number(axis.percent)}% $sign ${number(axis.px.abs())}px)';
  }

  /// One axis out of the words of a longhand's value: a keyword of the axis
  /// or `center`, a length or percentage, or a keyword with an offset.
  static PositionAxis? _axis(List<String> words, String axis) {
    if (words.isEmpty || words.length > 2) return null;
    final first = words.first;
    final keyword = _keyword(first);
    if (keyword == null) {
      if (words.length != 1) return null;
      return _length(first);
    }
    final (on, at) = keyword;
    if (on != null && on != axis) return null;
    if (words.length == 1) return _share(at);
    if (on == null) return null;
    final offset = _length(words.last);
    if (offset == null) return null;
    final sign = switch (at) {
      0.0 => 1.0,
      _ => -1.0,
    };
    return (
      percent: at + sign * offset.percent,
      px: sign * offset.px,
      hasPercent: true,
    );
  }
}
