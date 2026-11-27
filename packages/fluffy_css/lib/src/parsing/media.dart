import 'package:fluffy_css/src/values/values.dart';

/// What media queries are evaluated against.
final class MediaEnvironment {
  const MediaEnvironment({
    this.width = 800,
    this.height = 600,
    this.prefersDark = false,
    this.darkDefaults = false,
    this.darkCanvas = defaultDarkCanvas,
  });

  /// The canvas a browser paints under a page in a dark scheme.
  static const int defaultDarkCanvas = 0xFF121212;

  final double width;
  final double height;
  final bool prefersDark;

  /// Whether a page that chose no colours of its own is shown as a browser
  /// shows a page in `color-scheme: dark`: light text on a dark canvas, with
  /// links, form controls and borders to match. A page with a background of
  /// its own, or a `color-scheme` that says light, keeps the light defaults.
  final bool darkDefaults;

  /// The opaque ARGB colour painted under a dark page that paints no
  /// background of its own. A host that shows the page inside its own dark
  /// surface passes that surface here.
  final int darkCanvas;

  /// This environment at another viewport size.
  MediaEnvironment resized(double width, double height) => MediaEnvironment(
    width: width,
    height: height,
    prefersDark: prefersDark,
    darkDefaults: darkDefaults,
    darkCanvas: darkCanvas,
  );

  @override
  bool operator ==(Object other) =>
      other is MediaEnvironment &&
      other.width == width &&
      other.height == height &&
      other.prefersDark == prefersDark &&
      other.darkDefaults == darkDefaults &&
      other.darkCanvas == darkCanvas;

  @override
  int get hashCode =>
      Object.hash(width, height, prefersDark, darkDefaults, darkCanvas);
}

/// A parsed `@media` condition list. Unknown features never match.
final class MediaCondition {
  const MediaCondition._(this._queries);

  final List<_Query> _queries;

  /// Parses [text], the prelude between `@media` and `{`.
  factory MediaCondition.parse(String text) {
    final queries = <_Query>[];
    for (final part in text.split(',')) {
      final query = _Query.parse(part.trim().toLowerCase());
      if (query != null) queries.add(query);
    }
    return MediaCondition._(queries);
  }

  bool matches(MediaEnvironment environment) {
    if (_queries.isEmpty) return true;
    return _queries.any((query) => query.matches(environment));
  }
}

final class _Query {
  const _Query(this.negated, this.typeMatches, this.condition);

  final bool negated;
  final bool typeMatches;
  final bool Function(MediaEnvironment) condition;

  static _Query? parse(String text) {
    if (text.isEmpty) return null;
    var rest = text;
    var negated = false;
    if (rest.startsWith('not ')) {
      negated = true;
      rest = rest.substring(4);
    }
    if (rest.startsWith('only ')) rest = rest.substring(5);
    var typeMatches = true;
    final typeMatch = RegExp(r'^([a-z]+)\s*(?:and\s+|$)').firstMatch(rest);
    if (typeMatch != null && !rest.startsWith('(')) {
      final type = typeMatch.group(1) ?? '';
      typeMatches = type == 'all' || type == 'screen';
      rest = rest.substring(typeMatch.end);
    }
    return _Query(negated, typeMatches, _condition(rest.trim()));
  }

  bool matches(MediaEnvironment environment) {
    final result = typeMatches && condition(environment);
    return switch (negated) {
      true => !result,
      false => result,
    };
  }

  /// Parses `(a) and (b)`, `(a) or (b)`, `not (a)` and nested forms of them.
  static bool Function(MediaEnvironment) _condition(String text) {
    final terms = <bool Function(MediaEnvironment)>[];
    var isOr = false;
    var negate = false;
    var index = 0;
    while (index < text.length) {
      final unit = text[index];
      if (unit == ' ') {
        index++;
        continue;
      }
      if (unit == '(') {
        var depth = 0;
        var end = index;
        while (end < text.length) {
          if (text[end] == '(') depth++;
          if (text[end] == ')') {
            depth--;
            if (depth == 0) break;
          }
          end++;
        }
        final inner = text.substring(index + 1, end.clamp(0, text.length));
        final term = _term(inner.trim());
        terms.add(switch (negate) {
          true => (environment) => !term(environment),
          false => term,
        });
        negate = false;
        index = end + 1;
        continue;
      }
      var end = index;
      while (end < text.length && text[end] != ' ' && text[end] != '(') {
        end++;
      }
      switch (text.substring(index, end)) {
        case 'or':
          isOr = true;
        case 'not':
          negate = true;
      }
      index = end;
    }
    if (terms.isEmpty) return (_) => true;
    return (environment) => switch (isOr) {
      true => terms.any((term) => term(environment)),
      false => terms.every((term) => term(environment)),
    };
  }

  static bool Function(MediaEnvironment) _term(String inner) {
    if (inner.startsWith('(') || inner.startsWith('not ')) {
      return _condition(inner);
    }
    final feature = _Feature.parse(inner);
    return feature.matches;
  }
}

final class _Feature {
  const _Feature(this._reads, [this._bounds = const []]);

  /// What of the environment the feature reads: one of the constants
  /// below.
  final int _reads;

  /// The comparisons a width, height or aspect ratio must pass.
  final List<(String, double)> _bounds;

  static const int _true = 0;
  static const int _false = 1;
  static const int _width = 2;
  static const int _height = 3;
  static const int _aspectRatio = 4;
  static const int _dark = 5;
  static const int _light = 6;
  static const int _landscape = 7;
  static const int _portrait = 8;

  static const _Feature _always = _Feature(_true);
  static const _Feature _never = _Feature(_false);

  bool matches(MediaEnvironment environment) {
    final width = environment.width;
    final height = environment.height;
    switch (_reads) {
      case _true:
        return true;
      case _false:
        return false;
      case _dark:
        return environment.prefersDark;
      case _light:
        return !environment.prefersDark;
      case _landscape:
        return width >= height;
      case _portrait:
        return width < height;
    }
    final actual = switch (_reads) {
      _width => width,
      _height => height,
      _ => width / height,
    };
    return _bounds.every((bound) => _compare(actual, bound.$1, bound.$2));
  }

  static _Feature _when(bool holds) => switch (holds) {
    true => _always,
    false => _never,
  };

  static _Feature parse(String text) {
    final range = _rangeFeature(text);
    if (range != null) return range;
    final colon = text.indexOf(':');
    if (colon < 0) {
      return _when(text == 'color' || text == 'hover' || text == 'pointer');
    }
    final name = text.substring(0, colon).trim();
    final value = text.substring(colon + 1).trim();
    switch (name) {
      case 'min-width' ||
          'max-width' ||
          'min-height' ||
          'max-height' ||
          'min-inline-size' ||
          'max-inline-size' ||
          'min-block-size' ||
          'max-block-size' ||
          'width' ||
          'height' ||
          'inline-size' ||
          'block-size':
        final limit = _px(value);
        if (limit == null) return _never;
        final isWidth = name.endsWith('width') || name.endsWith('inline-size');
        final operator = switch (name) {
          _ when name.startsWith('min') => '>=',
          _ when name.startsWith('max') => '<=',
          _ => '=',
        };
        return _Feature(
          switch (isWidth) {
            true => _width,
            false => _height,
          },
          [(operator, limit)],
        );
      case 'prefers-color-scheme':
        return switch (value) {
          'dark' => const _Feature(_dark),
          'light' => const _Feature(_light),
          _ => _never,
        };
      case 'aspect-ratio':
        final ratio = _ratio(value);
        if (ratio == null) return _never;
        return _Feature(_aspectRatio, [('=', ratio)]);
      case 'orientation':
        return switch (value) {
          'landscape' => const _Feature(_landscape),
          'portrait' => const _Feature(_portrait),
          _ => _never,
        };
      case 'hover' || 'any-hover':
        return _when(value == 'hover');
      case 'prefers-reduced-motion' || 'prefers-contrast':
        return _when(value == 'no-preference');
      case 'forced-colors':
        return _when(value == 'none');
      case 'scripting':
        return _when(value == 'enabled');
      case 'display-mode':
        return _when(value == 'browser');
      case 'min-resolution' || '-webkit-min-device-pixel-ratio':
        final limit = _resolution(value);
        return _when(limit != null && limit <= 1);
      case 'max-resolution' || '-webkit-max-device-pixel-ratio':
        final limit = _resolution(value);
        return _when(limit != null && limit >= 1);
      case 'resolution':
        return _when(_resolution(value) == 1);
    }
    return _never;
  }

  /// `width > 400px`, `400px <= width`, `200px < width <= 600px` and the same
  /// for `height`, `inline-size`, `block-size` and `aspect-ratio`.
  static _Feature? _rangeFeature(String text) {
    final match = RegExp(
      r'^(?:(.+?)\s*(<=|>=|<|>|=)\s*)?'
      r'(width|height|inline-size|block-size|aspect-ratio)'
      r'(?:\s*(<=|>=|<|>|=)\s*(.+))?$',
    ).firstMatch(text);
    if (match == null) return null;
    final leftText = match.group(1);
    final leftOperator = match.group(2);
    final feature = match.group(3) ?? '';
    final rightOperator = match.group(4);
    final rightText = match.group(5);
    if (leftText == null && rightText == null) return null;
    final isRatio = feature == 'aspect-ratio';
    double? parse(String raw) => switch (isRatio) {
      true => _ratio(raw.trim()),
      false => _px(raw.trim()),
    };
    final bounds = <(String, double)>[];
    if (leftText != null && leftOperator != null) {
      final limit = parse(leftText);
      if (limit == null) return _never;
      bounds.add((_flip(leftOperator), limit));
    }
    if (rightText != null && rightOperator != null) {
      final limit = parse(rightText);
      if (limit == null) return _never;
      bounds.add((rightOperator, limit));
    }
    return _Feature(switch (feature) {
      'width' || 'inline-size' => _width,
      'aspect-ratio' => _aspectRatio,
      _ => _height,
    }, bounds);
  }

  static String _flip(String operator) => switch (operator) {
    '<' => '>',
    '<=' => '>=',
    '>' => '<',
    '>=' => '<=',
    _ => operator,
  };

  /// `16/9`, `16 / 9` or `1.5` as a width over height.
  static double? _ratio(String value) {
    final parts = value.split('/');
    final numerator = double.tryParse(parts.first.trim());
    if (numerator == null) return null;
    if (parts.length == 1) return numerator;
    final denominator = double.tryParse(parts[1].trim());
    if (denominator == null || denominator == 0) return null;
    return numerator / denominator;
  }

  /// A resolution in dots per CSS pixel; the preview is always 1.
  static double? _resolution(String value) {
    final match = RegExp(r'^([0-9.]+)\s*(dppx|x|dpi|dpcm)?$').firstMatch(value);
    if (match == null) return null;
    final number = double.tryParse(match.group(1) ?? '');
    if (number == null) return null;
    return switch (match.group(2)) {
      'dpi' => number / 96,
      'dpcm' => number / 37.795,
      _ => number,
    };
  }

  static bool _compare(double actual, String operator, double limit) =>
      switch (operator) {
        '>=' => actual >= limit,
        '<=' => actual <= limit,
        '>' => actual > limit,
        '<' => actual < limit,
        _ => actual == limit,
      };

  static double? _px(String text) {
    final value = ValueParser.length(text);
    if (value == null) return null;
    return value.resolvePx(
      fontSize: 16,
      rootFontSize: 16,
      viewportWidth: 0,
      viewportHeight: 0,
    );
  }
}
