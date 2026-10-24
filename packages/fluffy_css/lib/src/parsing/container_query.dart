import 'package:fluffy_css/src/parsing/media.dart';

/// One `@container [name] (condition)` a rule sits in. The condition is
/// judged against the size of the nearest ancestor container that matches
/// [name], not against the viewport.
final class ContainerQuery {
  const ContainerQuery({required this.name, required this.condition});

  /// Parses the prelude of `@container`. A `style()` or `scroll-state()`
  /// query is one this engine does not answer, so it never holds.
  factory ContainerQuery.parse(String prelude) {
    final text = prelude.trim();
    final lower = text.toLowerCase();
    final firstWord = RegExp(r'^[^\s(]+').firstMatch(text)?.group(0) ?? '';
    final hasName = firstWord.isNotEmpty && firstWord.toLowerCase() != 'not';
    final name = switch (hasName) {
      true => firstWord.toLowerCase(),
      false => '',
    };
    final condition = switch (hasName) {
      true => lower.substring(firstWord.length).trim(),
      false => lower,
    };
    final unsupported =
        condition.contains('style(') || condition.contains('scroll-state(');
    return ContainerQuery(
      name: name,
      condition: MediaCondition.parse(switch (unsupported) {
        true => 'not all',
        false => 'all and $condition',
      }),
    );
  }

  /// The container name the query asks for, or an empty string for the
  /// nearest container of any name.
  final String name;
  final MediaCondition condition;

  /// Whether the condition holds for a container of this content size. A
  /// negative [height] is a size the container does not report, as the block
  /// axis of an `inline-size` container, and matches no height test.
  bool holds(double width, double height, {required bool prefersDark}) =>
      condition.matches(
        MediaEnvironment(
          width: width,
          height: switch (height < 0) {
            true => double.nan,
            false => height,
          },
          prefersDark: prefersDark,
        ),
      );
}
