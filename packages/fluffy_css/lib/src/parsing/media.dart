import 'package:fluffy_css/src/values/values.dart';

/// What media queries are evaluated against.
final class MediaEnvironment {
  const MediaEnvironment({
    this.width = 800,
    this.height = 600,
    this.prefersDark = false,
  });

  final double width;
  final double height;
  final bool prefersDark;

  @override
  bool operator ==(Object other) =>
      other is MediaEnvironment &&
      other.width == width &&
      other.height == height &&
      other.prefersDark == prefersDark;

  @override
  int get hashCode => Object.hash(width, height, prefersDark);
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
  const _Query(this.negated, this.typeMatches, this.features);

  final bool negated;
  final bool typeMatches;
  final List<_Feature> features;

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
    final features = <_Feature>[];
    for (final match in RegExp(r'\(([^)]*)\)').allMatches(rest)) {
      features.add(_Feature.parse((match.group(1) ?? '').trim()));
    }
    return _Query(negated, typeMatches, features);
  }

  bool matches(MediaEnvironment environment) {
    final result =
        typeMatches &&
        features.every((feature) => feature.matches(environment));
    return switch (negated) {
      true => !result,
      false => result,
    };
  }
}

final class _Feature {
  const _Feature(this._test);

  final bool Function(MediaEnvironment) _test;

  bool matches(MediaEnvironment environment) => _test(environment);

  static _Feature parse(String text) {
    final range = RegExp(
      r'^(width|height)\s*(>=|<=|>|<|=)\s*(.+)$',
    ).firstMatch(text);
    if (range != null) {
      final axis = range.group(1) ?? '';
      final operator = range.group(2) ?? '';
      final limit = _px(range.group(3) ?? '');
      if (limit == null) return const _Feature(_never);
      return _Feature(
        (environment) => _compare(
          switch (axis) {
            'width' => environment.width,
            _ => environment.height,
          },
          operator,
          limit,
        ),
      );
    }
    final colon = text.indexOf(':');
    if (colon < 0) {
      return switch (text) {
        'color' || 'hover' || 'pointer' => const _Feature(_always),
        _ => const _Feature(_never),
      };
    }
    final name = text.substring(0, colon).trim();
    final value = text.substring(colon + 1).trim();
    switch (name) {
      case 'min-width' || 'max-width' || 'min-height' || 'max-height':
        final limit = _px(value);
        if (limit == null) return const _Feature(_never);
        final isWidth = name.endsWith('width');
        final isMin = name.startsWith('min');
        return _Feature((environment) {
          final actual = switch (isWidth) {
            true => environment.width,
            false => environment.height,
          };
          return switch (isMin) {
            true => actual >= limit,
            false => actual <= limit,
          };
        });
      case 'prefers-color-scheme':
        return _Feature(
          (environment) => switch (value) {
            'dark' => environment.prefersDark,
            'light' => !environment.prefersDark,
            _ => false,
          },
        );
      case 'orientation':
        return _Feature(
          (environment) => switch (value) {
            'landscape' => environment.width >= environment.height,
            'portrait' => environment.width < environment.height,
            _ => false,
          },
        );
      case 'hover' || 'any-hover':
        return _Feature((_) => value == 'hover');
      case 'prefers-reduced-motion':
        return _Feature((_) => value == 'no-preference');
    }
    return const _Feature(_never);
  }

  static bool _always(MediaEnvironment _) => true;

  static bool _never(MediaEnvironment _) => false;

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
