/// A node of a value definition, such as `[ <length> | auto ]{1,2}`.
sealed class SyntaxNode {
  const SyntaxNode();
}

/// A keyword.
final class KeywordNode extends SyntaxNode {
  const KeywordNode(this.name);

  final String name;
}

/// A data type in angle brackets, with the range of numbers it keeps to.
final class TypeNode extends SyntaxNode {
  const TypeNode(
    this.name, {
    this.min = double.negativeInfinity,
    this.max = double.infinity,
  });

  final String name;
  final double min;
  final double max;
}

/// `<'property'>`: whatever the property takes.
final class PropertyNode extends SyntaxNode {
  const PropertyNode(this.name);

  final String name;
}

/// A `,` or `/` that stands for itself.
final class DelimiterNode extends SyntaxNode {
  const DelimiterNode(this.char);

  final String char;
}

/// `name( inner )`.
final class FunctionNode extends SyntaxNode {
  const FunctionNode(this.name, this.inner);

  final String name;
  final SyntaxNode inner;
}

/// Terms one after the other.
final class SequenceNode extends SyntaxNode {
  const SequenceNode(this.items);

  final List<SyntaxNode> items;
}

/// `a | b`: one of the terms.
final class ChoiceNode extends SyntaxNode {
  const ChoiceNode(this.items);

  final List<SyntaxNode> items;
}

/// `a || b` (some, at least one, in any order) or `a && b` (all of them,
/// in any order).
final class AnyOrderNode extends SyntaxNode {
  const AnyOrderNode(this.items, {required this.all});

  final List<SyntaxNode> items;
  final bool all;
}

/// A term repeated [min] to [max] times, with commas between the repeats
/// when [commas] is set.
final class RepeatNode extends SyntaxNode {
  const RepeatNode(
    this.item,
    this.min,
    this.max, {
    this.commas = false,
  });

  final SyntaxNode item;
  final int min;
  final int max;
  final bool commas;
}
