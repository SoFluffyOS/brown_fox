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
  /// Properties this checks but the engine draws nothing for: their values
  /// are valid and have no effect. None at present.
  static const Set<String> checkedOnly = {};

  /// Whether [property] has a definition.
  static bool covers(String property) => PropertyChecks.all.covers(property);

  /// Whether [value] is a value of [property]: `true` also for a property
  /// with no definition, and for a value whose words wait for a lookup.
  static bool accepts(String property, String value) =>
      PropertyChecks.all.accepts(property, value);

  /// What is wrong with the definitions: one that does not read, or a name
  /// in one that has no definition. Empty when they are sound.
  static List<String> verifyDefinitions() =>
      PropertyChecks.all.verifyDefinitions();
}

/// The checks of one set of property definitions.
final class PropertyChecks {
  const PropertyChecks._(this._properties, this._macros, this._further);

  /// Every property with a definition.
  static const PropertyChecks all = PropertyChecks._(
    propertySyntaxes,
    macroSyntaxes,
    _gridAreas,
  );

  /// The properties SVG drawing and text read, which an SVG document's
  /// parser checks: the others go unchecked there, and an app that checks
  /// only these leaves the rest of the definitions out.
  static const PropertyChecks drawing = PropertyChecks._(
    drawingPropertySyntaxes,
    drawingMacroSyntaxes,
    null,
  );

  final Map<String, String> _properties;
  final Map<String, String> _macros;

  /// What a property's value must be past its grammar.
  final bool Function(String property, List<CssToken> tokens)? _further;

  static final Map<String, SyntaxNode> _nodes = {};
  static final Map<String, bool> _verdicts = {};

  /// Whether [property] has a definition.
  bool covers(String property) => _properties.containsKey(property);

  /// Whether [value] is a value of [property]: `true` also for a property
  /// with no definition, and for a value whose words wait for a lookup.
  bool accepts(String property, String value) {
    if (!_properties.containsKey(property)) return true;
    if (_plainlyAccepts(property, value)) return true;
    if (_waits.hasMatch(value)) return true;
    // A property's definition is the same in every set that has it, so
    // the sets share their verdicts.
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
  List<String> verifyDefinitions() {
    final problems = <String>[];
    void visit(String owner, SyntaxNode node) {
      switch (node) {
        case TypeNode(:final name) when !ValueTypes.isLeaf(name):
          if (!_macros.containsKey(name) && !_properties.containsKey(name)) {
            problems.add('$owner: no definition for <$name>');
          }
        case PropertyNode(:final name):
          if (!_properties.containsKey(name)) {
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

    final definitions = {..._macros, ..._properties};
    for (final MapEntry(:key, :value) in definitions.entries) {
      try {
        visit(key, SyntaxParser.parse(value));
      } on FormatException catch (error) {
        problems.add('$key: ${error.message}');
      }
    }
    return problems;
  }

  /// Whether [value] is of a plain form the definition of [property]
  /// takes: a colour in hex or `none` for a paint, a number for an
  /// opacity, one not below zero for a stroke's width, as presentation
  /// attributes mostly are. Read without the definitions, which are parsed
  /// on first use: a first picture would parse that of `<color>` for one
  /// `fill`. `false` only says the definition must answer.
  static bool _plainlyAccepts(String property, String value) =>
      switch (property) {
        'fill' || 'stroke' => value == 'none' || _isHexColor(value),
        'opacity' ||
        'fill-opacity' ||
        'stroke-opacity' ||
        'stop-opacity' => _isNumber(value, signed: true),
        'stroke-width' ||
        'stroke-miterlimit' => _isNumber(value, signed: false),
        _ => false,
      };

  /// `#` and three, four, six or eight hex digits.
  static bool _isHexColor(String value) {
    final digits = value.length - 1;
    if (digits != 3 && digits != 4 && digits != 6 && digits != 8) {
      return false;
    }
    if (value.codeUnitAt(0) != 0x23) return false;
    for (var index = 1; index < value.length; index++) {
      final unit = value.codeUnitAt(index) | 0x20;
      final hex =
          (unit >= 0x30 && unit <= 0x39) || (unit >= 0x61 && unit <= 0x66);
      if (!hex) return false;
    }
    return true;
  }

  /// Digits with at most one point between them, as `2`, `1.5` or `.5`,
  /// after a sign when [signed].
  static bool _isNumber(String value, {required bool signed}) {
    var index = 0;
    if (signed && value.isNotEmpty) {
      final first = value.codeUnitAt(0);
      if (first == 0x2B || first == 0x2D) index++;
    }
    var digits = 0;
    var point = false;
    var afterPoint = 0;
    for (; index < value.length; index++) {
      final unit = value.codeUnitAt(index);
      if (unit == 0x2E && !point) {
        point = true;
        continue;
      }
      if (unit < 0x30 || unit > 0x39) return false;
      digits++;
      if (point) afterPoint++;
    }
    return digits > 0 && (!point || afterPoint > 0);
  }

  /// [_check] alone, for tests: what the definitions say of [value].
  bool definitionAccepts(String property, String value) =>
      !_properties.containsKey(property) || _check(property, value);

  bool _check(String property, String value) {
    final tokens = CssTokenizer.tokenize(value);
    if (tokens == null || tokens.isEmpty) return false;
    final root = _property(property);
    if (!SyntaxMatcher(tokens, _macro).matches(root)) return false;
    return _further?.call(property, tokens) ?? true;
  }

  static bool _gridAreas(String property, List<CssToken> tokens) =>
      switch (property) {
        'grid-template-areas' => GridAreas.wellFormed(tokens),
        _ => true,
      };

  SyntaxNode _property(String name) => _nodes.putIfAbsent(
    'property:$name',
    () => SyntaxParser.parse(_properties[name] ?? ''),
  );

  SyntaxNode _macro(String name) {
    final cached = _nodes['macro:$name'];
    if (cached != null) return cached;
    final text = _macros[name] ?? _properties[name];
    if (text == null) {
      throw StateError('No definition for <$name>');
    }
    return _nodes['macro:$name'] = SyntaxParser.parse(text);
  }
}
