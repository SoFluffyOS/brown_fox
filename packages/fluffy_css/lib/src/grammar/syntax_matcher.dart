import 'package:fluffy_css/src/grammar/css_token.dart';
import 'package:fluffy_css/src/grammar/syntax_node.dart';
import 'package:fluffy_css/src/grammar/value_types.dart';

/// Finds out whether a run of tokens is a value of a definition. Every way
/// a term can match is followed, so a `||` or a `?` that could take a word
/// does not stop a later term from taking it.
final class SyntaxMatcher {
  SyntaxMatcher(this._tokens, this._resolve);

  final List<CssToken> _tokens;

  /// The tree of a named macro or property definition.
  final SyntaxNode Function(String name) _resolve;

  /// Whether the whole token list matches [root].
  bool matches(SyntaxNode root) => _ends(root, 0).contains(_tokens.length);

  final Map<(SyntaxNode, int), Set<int>> _memo = {};

  Set<int> _ends(SyntaxNode node, int at) {
    final key = (node, at);
    final known = _memo[key];
    if (known != null) return known;
    final result = _compute(node, at);
    _memo[key] = result;
    return result;
  }

  Set<int> _compute(SyntaxNode node, int at) {
    switch (node) {
      case KeywordNode(:final name):
        final ok =
            at < _tokens.length &&
            _tokens[at].kind == TokenKind.ident &&
            _tokens[at].name == name;
        return switch (ok) {
          true => {at + 1},
          false => const {},
        };
      case DelimiterNode(:final char):
        final ok =
            at < _tokens.length &&
            _tokens[at].kind == TokenKind.delim &&
            _tokens[at].name == char;
        return switch (ok) {
          true => {at + 1},
          false => const {},
        };
      case TypeNode(:final name, :final min, :final max):
        if (!ValueTypes.isLeaf(name)) return _ends(_resolve(name), at);
        if (at >= _tokens.length) return const {};
        if (ValueTypes.matches(name, _tokens[at], min, max)) return {at + 1};
        return const {};
      case PropertyNode(:final name):
        return _ends(_resolve(name), at);
      case FunctionNode(:final name, :final inner):
        if (at >= _tokens.length) return const {};
        final token = _tokens[at];
        final isCall = token.kind == TokenKind.function && token.name == name;
        if (!isCall) return const {};
        final inside = CssTokenizer.tokenize(token.inner);
        if (inside == null) return const {};
        if (_matchTokens(inside, inner)) return {at + 1};
        return const {};
      case SequenceNode(:final items):
        var current = {at};
        for (final item in items) {
          final next = <int>{};
          for (final position in current) {
            next.addAll(_ends(item, position));
          }
          if (next.isEmpty) return const {};
          current = next;
        }
        return current;
      case ChoiceNode(:final items):
        final result = <int>{};
        for (final item in items) {
          result.addAll(_ends(item, at));
        }
        return result;
      case AnyOrderNode(:final items, :final all):
        final result = <int>{};
        _anyOrder(items, all, 0, at, <(int, int)>{}, result);
        return result;
      case RepeatNode():
        return _repeat(node, at);
    }
  }

  bool _matchTokens(List<CssToken> tokens, SyntaxNode node) =>
      SyntaxMatcher(tokens, _resolve).matches(node);

  Set<int> _repeat(RepeatNode node, int at) {
    final result = <int>{};
    if (node.min == 0) result.add(at);
    var frontier = {at};
    var count = 0;
    final limit = _tokens.length + 1;
    while (frontier.isNotEmpty && count < node.max && count < limit) {
      final next = <int>{};
      for (final position in frontier) {
        var from = position;
        if (node.commas && count > 0) {
          final hasComma = from < _tokens.length && _tokens[from].isComma;
          if (!hasComma) continue;
          from++;
        }
        for (final end in _ends(node.item, from)) {
          if (end > position) next.add(end);
        }
      }
      count++;
      if (count >= node.min) result.addAll(next);
      frontier = next;
    }
    return result;
  }

  bool _canBeEmpty(SyntaxNode node) => switch (node) {
    RepeatNode(:final min) => min == 0,
    SequenceNode(:final items) => items.every(_canBeEmpty),
    ChoiceNode(:final items) => items.any(_canBeEmpty),
    AnyOrderNode(:final items) => items.every(_canBeEmpty),
    _ => false,
  };

  void _anyOrder(
    List<SyntaxNode> items,
    bool all,
    int used,
    int at,
    Set<(int, int)> seen,
    Set<int> result,
  ) {
    if (!seen.add((used, at))) return;
    final complete = switch (all) {
      true => _allUsed(items, used),
      false => used != 0,
    };
    if (complete) result.add(at);
    for (var index = 0; index < items.length; index++) {
      if (used & (1 << index) != 0) continue;
      for (final end in _ends(items[index], at)) {
        if (end == at) continue;
        _anyOrder(items, all, used | (1 << index), end, seen, result);
      }
    }
  }

  bool _allUsed(List<SyntaxNode> items, int used) {
    for (var index = 0; index < items.length; index++) {
      if (used & (1 << index) != 0) continue;
      if (!_canBeEmpty(items[index])) return false;
    }
    return true;
  }
}
