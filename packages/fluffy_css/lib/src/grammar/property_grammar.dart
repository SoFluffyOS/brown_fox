import 'package:fluffy_css/src/grammar/css_token.dart';
import 'package:fluffy_css/src/grammar/grid_areas.dart';
import 'package:fluffy_css/src/grammar/macro_syntaxes.dart';
import 'package:fluffy_css/src/grammar/property_syntaxes.dart';
import 'package:fluffy_css/src/grammar/syntax_matcher.dart';
import 'package:fluffy_css/src/grammar/syntax_node.dart';
import 'package:fluffy_css/src/grammar/syntax_parser.dart';
import 'package:fluffy_css/src/grammar/value_types.dart';

/// Checks a value against what its property takes. Only the properties with
/// a definition are checked; the others are the business of the parsers that
/// read them.
abstract final class PropertyGrammar {
  static final Map<String, SyntaxNode> _nodes = {};
  static final Map<String, bool> _verdicts = {};

  /// Properties this checks but the engine draws nothing for: their values
  /// are valid and have no effect.
  static const Set<String> checkedOnly = {'orphans', 'widows'};

  /// Whether [property] has a definition.
  static bool covers(String property) => propertySyntaxes.containsKey(property);

  /// Whether [value] is a value of [property]: `true` also for a property
  /// with no definition, and for a value whose words wait for a lookup.
  static bool accepts(String property, String value) {
    if (!propertySyntaxes.containsKey(property)) return true;
    if (_waits.hasMatch(value)) return true;
    final key = '$property\u0000$value';
    final known = _verdicts[key];
    if (known != null) return known;
    if (_verdicts.length > 4096) _verdicts.clear();
    return _verdicts[key] = _check(property, value);
  }

  static final RegExp _waits = RegExp(
    r'(?:var|env|attr|if)\([^)]',
    caseSensitive: false,
  );

  /// What is wrong with the definitions: one that does not read, or a name
  /// in one that has no definition. Empty when they are sound.
  static List<String> verifyDefinitions() {
    final problems = <String>[];
    void visit(String owner, SyntaxNode node) {
      switch (node) {
        case TypeNode(:final name) when !ValueTypes.isLeaf(name):
          if (!macroSyntaxes.containsKey(name) &&
              !propertySyntaxes.containsKey(name)) {
            problems.add('$owner: no definition for <$name>');
          }
        case PropertyNode(:final name):
          if (!propertySyntaxes.containsKey(name)) {
            problems.add("$owner: no definition for <'$name'>");
          }
        case FunctionNode(:final inner):
          visit(owner, inner);
        case SequenceNode(:final items) || ChoiceNode(:final items):
          for (final item in items) {
            visit(owner, item);
          }
        case AnyOrderNode(:final items):
          for (final item in items) {
            visit(owner, item);
          }
        case RepeatNode(:final item):
          visit(owner, item);
        case _:
      }
    }

    final definitions = {...macroSyntaxes, ...propertySyntaxes};
    for (final MapEntry(:key, :value) in definitions.entries) {
      try {
        visit(key, SyntaxParser.parse(value));
      } on FormatException catch (error) {
        problems.add('$key: ${error.message}');
      }
    }
    return problems;
  }

  static bool _check(String property, String value) {
    final tokens = CssTokenizer.tokenize(value);
    if (tokens == null || tokens.isEmpty) return false;
    final root = _property(property);
    if (!SyntaxMatcher(tokens, _macro).matches(root)) return false;
    return switch (property) {
      'grid-template-areas' => GridAreas.wellFormed(tokens),
      _ => true,
    };
  }

  static SyntaxNode _property(String name) => _nodes.putIfAbsent(
    'property:$name',
    () => SyntaxParser.parse(propertySyntaxes[name] ?? ''),
  );

  static SyntaxNode _macro(String name) {
    final cached = _nodes['macro:$name'];
    if (cached != null) return cached;
    final text = macroSyntaxes[name] ?? propertySyntaxes[name];
    if (text == null) {
      throw StateError('No definition for <$name>');
    }
    return _nodes['macro:$name'] = SyntaxParser.parse(text);
  }
}
