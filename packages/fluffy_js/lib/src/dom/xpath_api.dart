import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A value an XPath expression produces.
typedef XValue = Object; // List<int> of nodes, String, double or bool.

/// An XPath 1.0 expression, parsed once and evaluated against a context.
abstract class XExpr {
  XValue evaluate(XContext context);
}

/// What an expression is evaluated against.
final class XContext {
  XContext(this.arena, this.node, {this.position = 1, this.size = 1});

  final DocumentArena arena;
  final int node;
  final int position;
  final int size;
}

/// An error in an XPath expression's syntax.
final class XPathSyntaxError implements Exception {
  XPathSyntaxError(this.message);

  final String message;
}

/// The XPath subset pages use: paths with the common axes, predicates,
/// unions, comparisons and the usual string, number and node functions.
final class XPath {
  XPath._(this.root);

  final XExpr root;

  static XPath parse(String text) {
    final parser = _XParser(text);
    final expression = parser.parseExpression();
    parser.expectEnd();
    return XPath._(expression);
  }

  XValue evaluate(DocumentArena arena, int node) =>
      root.evaluate(XContext(arena, node));

  // ───────────── value conversions ─────────────

  static String stringOf(DocumentArena arena, XValue value) {
    switch (value) {
      case final String text:
        return text;
      case final double number:
        return numberToString(number);
      case final bool flag:
        return '$flag';
      case final List<int> nodes:
        if (nodes.isEmpty) return '';
        return nodeString(arena, nodes.first);
    }
    return '';
  }

  static String numberToString(double value) {
    if (value.isNaN) return 'NaN';
    if (value.isInfinite) {
      return switch (value < 0) {
        true => '-Infinity',
        false => 'Infinity',
      };
    }
    if (value == value.roundToDouble()) return '${value.toInt()}';
    return '$value';
  }

  static double numberOf(DocumentArena arena, XValue value) {
    switch (value) {
      case final double number:
        return number;
      case final bool flag:
        return flag ? 1 : 0;
      default:
        return double.tryParse(stringOf(arena, value).trim()) ?? double.nan;
    }
  }

  static bool booleanOf(XValue value) {
    switch (value) {
      case final bool flag:
        return flag;
      case final double number:
        return number != 0 && !number.isNaN;
      case final String text:
        return text.isNotEmpty;
      case final List<int> nodes:
        return nodes.isNotEmpty;
    }
    return false;
  }

  /// The string-value of a node: text content for elements and text.
  static String nodeString(DocumentArena arena, int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.text || tag == Atoms.comment) return arena.textOf(node);
    if (arena.isElement(node) || tag == Atoms.document) {
      return arena.textContent(node);
    }
    return '';
  }
}

// ───────────── parsing ─────────────

enum _Axis {
  child,
  descendant,
  descendantOrSelf,
  parent,
  ancestor,
  ancestorOrSelf,
  followingSibling,
  precedingSibling,
  following,
  preceding,
  self,
  attribute,
}

final class _Step {
  _Step(this.axis, this.test, this.predicates);

  final _Axis axis;

  /// `*`, a name, or a node type such as `text()`.
  final String test;
  final List<XExpr> predicates;
}

/// A node of an attribute axis: the element and which attribute.
final class _AttributeRef {
  const _AttributeRef(this.element, this.name, this.value);

  final int element;
  final String name;
  final String value;
}

final class _Literal extends XExpr {
  _Literal(this.value);

  final XValue value;

  @override
  XValue evaluate(XContext context) => value;
}

final class _Path extends XExpr {
  _Path({required this.absolute, required this.steps, this.start});

  final bool absolute;
  final List<_Step> steps;
  final XExpr? start;

  @override
  XValue evaluate(XContext context) {
    var nodes = <int>[];
    final from = start;
    if (from != null) {
      final value = from.evaluate(context);
      if (value is! List<int>) return value;
      nodes = value;
    } else if (absolute) {
      var root = context.node;
      while (context.arena.parentIdx[root] != DocumentArena.noNode) {
        root = context.arena.parentIdx[root];
      }
      nodes = [root];
    } else {
      nodes = [context.node];
    }
    var result = nodes;
    for (final step in steps) {
      final next = <int>[];
      final seen = <int>{};
      for (final node in result) {
        for (final found in _apply(context.arena, step, node)) {
          if (seen.add(found)) next.add(found);
        }
      }
      result = next;
    }
    return result;
  }
}

/// Attribute nodes are tracked in a side table of fake node ids so paths
/// like `//a/@href` can return them as strings.
final Map<int, _AttributeRef> _attributeNodes = {};

List<int> _apply(DocumentArena arena, _Step step, int node) {
  final candidates = _axis(arena, step.axis, node);
  var matched = [
    for (final candidate in candidates)
      if (_test(arena, step, candidate)) candidate,
  ];
  for (final predicate in step.predicates) {
    final kept = <int>[];
    for (var index = 0; index < matched.length; index++) {
      final value = predicate.evaluate(
        XContext(
          arena,
          matched[index],
          position: index + 1,
          size: matched.length,
        ),
      );
      final keep = switch (value) {
        final double number => number == index + 1,
        _ => XPath.booleanOf(value),
      };
      if (keep) kept.add(matched[index]);
    }
    matched = kept;
  }
  return matched;
}

List<int> _children(DocumentArena arena, int node) {
  final out = <int>[];
  var child = arena.firstChildIdx[node];
  while (child != DocumentArena.noNode) {
    out.add(child);
    child = arena.nextSiblingIdx[child];
  }
  return out;
}

void _descendants(DocumentArena arena, int node, List<int> out) {
  for (final child in _children(arena, node)) {
    out.add(child);
    _descendants(arena, child, out);
  }
}

List<int> _axis(DocumentArena arena, _Axis axis, int node) {
  if (_attributeNodes.containsKey(node) && axis != _Axis.self) {
    return axis == _Axis.parent
        ? [_attributeNodes[node]?.element ?? DocumentArena.noNode]
        : const [];
  }
  switch (axis) {
    case _Axis.child:
      return _children(arena, node);
    case _Axis.descendant:
      final out = <int>[];
      _descendants(arena, node, out);
      return out;
    case _Axis.descendantOrSelf:
      final out = <int>[node];
      _descendants(arena, node, out);
      return out;
    case _Axis.self:
      return [node];
    case _Axis.parent:
      final parent = arena.parentIdx[node];
      return switch (parent) {
        DocumentArena.noNode => const [],
        _ => [parent],
      };
    case _Axis.ancestor || _Axis.ancestorOrSelf:
      final out = <int>[];
      var cursor = switch (axis == _Axis.ancestorOrSelf) {
        true => node,
        false => arena.parentIdx[node],
      };
      while (cursor != DocumentArena.noNode) {
        out.add(cursor);
        cursor = arena.parentIdx[cursor];
      }
      return out;
    case _Axis.followingSibling:
      final out = <int>[];
      var cursor = arena.nextSiblingIdx[node];
      while (cursor != DocumentArena.noNode) {
        out.add(cursor);
        cursor = arena.nextSiblingIdx[cursor];
      }
      return out;
    case _Axis.precedingSibling:
      final out = <int>[];
      var cursor = arena.prevSiblingIdx[node];
      while (cursor != DocumentArena.noNode) {
        out.add(cursor);
        cursor = arena.prevSiblingIdx[cursor];
      }
      return out;
    case _Axis.following:
      final out = <int>[];
      var cursor = node;
      while (cursor != DocumentArena.noNode) {
        var sibling = arena.nextSiblingIdx[cursor];
        while (sibling != DocumentArena.noNode) {
          out.add(sibling);
          _descendants(arena, sibling, out);
          sibling = arena.nextSiblingIdx[sibling];
        }
        cursor = arena.parentIdx[cursor];
      }
      return out;
    case _Axis.preceding:
      final out = <int>[];
      var cursor = node;
      while (cursor != DocumentArena.noNode) {
        var sibling = arena.prevSiblingIdx[cursor];
        while (sibling != DocumentArena.noNode) {
          final inner = <int>[];
          _descendants(arena, sibling, inner);
          out
            ..addAll(inner.reversed)
            ..add(sibling);
          sibling = arena.prevSiblingIdx[sibling];
        }
        cursor = arena.parentIdx[cursor];
      }
      return out;
    case _Axis.attribute:
      final out = <int>[];
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        final name = arena.atoms.resolve(arena.attrName[slot]);
        final value = arena.attributeAt(slot);
        // A negative id stands for the attribute; it cannot clash with nodes.
        final id = -(_attributeNodes.length + 2);
        _attributeNodes[id] = _AttributeRef(node, name, value);
        out.add(id);
        slot = arena.attrNext[slot];
      }
      if (_attributeNodes.length > 20000) _attributeNodes.clear();
      return out;
  }
}

bool _test(DocumentArena arena, _Step step, int node) {
  final attribute = _attributeNodes[node];
  if (step.axis == _Axis.attribute) {
    if (attribute == null) return false;
    return step.test == '*' || step.test == attribute.name;
  }
  if (attribute != null) return step.test == 'node()';
  final tag = arena.tagAtom[node];
  switch (step.test) {
    case 'node()':
      return true;
    case 'text()':
      return tag == Atoms.text;
    case 'comment()':
      return tag == Atoms.comment;
    case '*':
      return arena.isElement(node);
    default:
      return arena.isElement(node) &&
          arena.atoms.resolve(tag).toLowerCase() == step.test.toLowerCase();
  }
}

final class _Binary extends XExpr {
  _Binary(this.operator, this.left, this.right);

  final String operator;
  final XExpr left;
  final XExpr right;

  @override
  XValue evaluate(XContext context) {
    final arena = context.arena;
    switch (operator) {
      case 'or':
        return XPath.booleanOf(left.evaluate(context)) ||
            XPath.booleanOf(right.evaluate(context));
      case 'and':
        return XPath.booleanOf(left.evaluate(context)) &&
            XPath.booleanOf(right.evaluate(context));
      case '|':
        final a = left.evaluate(context);
        final b = right.evaluate(context);
        if (a is! List<int> || b is! List<int>) {
          throw XPathSyntaxError('The union operator needs node sets');
        }
        final merged = {...a, ...b}.toList();
        return merged;
      case '+' || '-' || '*' || 'div' || 'mod':
        final a = XPath.numberOf(arena, left.evaluate(context));
        final b = XPath.numberOf(arena, right.evaluate(context));
        return switch (operator) {
          '+' => a + b,
          '-' => a - b,
          '*' => a * b,
          'div' => a / b,
          _ => a.remainder(b),
        };
    }
    return _compare(arena, left.evaluate(context), right.evaluate(context));
  }

  bool _compare(DocumentArena arena, XValue a, XValue b) {
    List<String> strings(XValue value) => switch (value) {
      final List<int> nodes => [
        for (final node in nodes) _stringOfNode(arena, node),
      ],
      _ => [XPath.stringOf(arena, value)],
    };
    if (a is List<int> || b is List<int>) {
      final left = strings(a);
      final right = strings(b);
      for (final x in left) {
        for (final y in right) {
          if (_atoms(arena, x, y, a, b)) return true;
        }
      }
      return false;
    }
    return _atoms(
      arena,
      XPath.stringOf(arena, a),
      XPath.stringOf(arena, b),
      a,
      b,
    );
  }

  bool _atoms(DocumentArena arena, String x, String y, XValue a, XValue b) {
    final numeric =
        operator != '=' && operator != '!=' || a is double || b is double;
    if (a is bool || b is bool) {
      final p = a is bool ? a : XPath.booleanOf(a);
      final q = b is bool ? b : XPath.booleanOf(b);
      return switch (operator) {
        '=' => p == q,
        '!=' => p != q,
        _ => false,
      };
    }
    if (numeric) {
      final p = double.tryParse(x.trim()) ?? double.nan;
      final q = double.tryParse(y.trim()) ?? double.nan;
      return switch (operator) {
        '=' => p == q,
        '!=' => p != q,
        '<' => p < q,
        '>' => p > q,
        '<=' => p <= q,
        _ => p >= q,
      };
    }
    return switch (operator) {
      '=' => x == y,
      _ => x != y,
    };
  }
}

String _stringOfNode(DocumentArena arena, int node) {
  final attribute = _attributeNodes[node];
  if (attribute != null) return attribute.value;
  return XPath.nodeString(arena, node);
}

final class _Negate extends XExpr {
  _Negate(this.inner);

  final XExpr inner;

  @override
  XValue evaluate(XContext context) =>
      -XPath.numberOf(context.arena, inner.evaluate(context));
}

final class _Call extends XExpr {
  _Call(this.name, this.args);

  final String name;
  final List<XExpr> args;

  @override
  XValue evaluate(XContext context) {
    final arena = context.arena;
    String text(int index) => switch (index < args.length) {
      true => XPath.stringOf(arena, args[index].evaluate(context)),
      false => _stringOfNode(arena, context.node),
    };
    double number(int index) =>
        XPath.numberOf(arena, args[index].evaluate(context));
    switch (name) {
      case 'last':
        return context.size.toDouble();
      case 'position':
        return context.position.toDouble();
      case 'count':
        final value = args.first.evaluate(context);
        return switch (value) {
          final List<int> nodes => nodes.length.toDouble(),
          _ => throw XPathSyntaxError('count() needs a node set'),
        };
      case 'string':
        return text(0);
      case 'number':
        return switch (args.isEmpty) {
          true => XPath.numberOf(arena, _stringOfNode(arena, context.node)),
          false => number(0),
        };
      case 'boolean':
        return XPath.booleanOf(args.first.evaluate(context));
      case 'not':
        return !XPath.booleanOf(args.first.evaluate(context));
      case 'true':
        return true;
      case 'false':
        return false;
      case 'contains':
        return text(0).contains(text(1));
      case 'starts-with':
        return text(0).startsWith(text(1));
      case 'ends-with':
        return text(0).endsWith(text(1));
      case 'concat':
        return [
          for (var index = 0; index < args.length; index++) text(index),
        ].join();
      case 'string-length':
        return text(0).length.toDouble();
      case 'normalize-space':
        return text(0).trim().replaceAll(RegExp(r'\s+'), ' ');
      case 'substring':
        final source = text(0);
        final start = number(1).round() - 1;
        final length = switch (args.length > 2) {
          true => number(2).round(),
          false => source.length,
        };
        final from = start.clamp(0, source.length);
        final to = (start + length).clamp(from, source.length);
        return source.substring(from, to);
      case 'substring-before':
        final source = text(0);
        final at = source.indexOf(text(1));
        return switch (at < 0) {
          true => '',
          false => source.substring(0, at),
        };
      case 'substring-after':
        final source = text(0);
        final needle = text(1);
        final at = source.indexOf(needle);
        return switch (at < 0) {
          true => '',
          false => source.substring(at + needle.length),
        };
      case 'translate':
        final from = text(1);
        final to = text(2);
        final buffer = StringBuffer();
        for (final char in text(0).split('')) {
          final at = from.indexOf(char);
          if (at < 0) {
            buffer.write(char);
          } else if (at < to.length) {
            buffer.write(to[at]);
          }
        }
        return buffer.toString();
      case 'name' || 'local-name':
        final node = switch (args.isEmpty) {
          true => context.node,
          false => switch (args.first.evaluate(context)) {
            final List<int> nodes when nodes.isNotEmpty => nodes.first,
            _ => DocumentArena.noNode,
          },
        };
        if (node == DocumentArena.noNode) return '';
        final attribute = _attributeNodes[node];
        if (attribute != null) return attribute.name;
        return arena.atoms.resolve(arena.tagAtom[node]).toLowerCase();
      case 'sum':
        final value = args.first.evaluate(context);
        if (value is! List<int>) return double.nan;
        return value.fold<double>(
          0,
          (total, node) =>
              total +
              (double.tryParse(_stringOfNode(arena, node).trim()) ??
                  double.nan),
        );
      case 'floor':
        return number(0).floorToDouble();
      case 'ceiling':
        return number(0).ceilToDouble();
      case 'round':
        return number(0).roundToDouble();
      case 'lang':
        return false;
    }
    throw XPathSyntaxError('Unknown function $name()');
  }
}

final class _XParser {
  _XParser(this.text);

  final String text;
  var index = 0;

  void expectEnd() {
    _space();
    if (index < text.length) {
      throw XPathSyntaxError("Unexpected '${text[index]}' in the expression");
    }
  }

  void _space() {
    while (index < text.length && ' \t\r\n'.contains(text[index])) {
      index++;
    }
  }

  bool _eat(String token) {
    _space();
    if (!text.startsWith(token, index)) return false;
    index += token.length;
    return true;
  }

  bool _eatWord(String word) {
    _space();
    if (!text.startsWith(word, index)) return false;
    final end = index + word.length;
    if (end < text.length && _isNameChar(text.codeUnitAt(end))) return false;
    index = end;
    return true;
  }

  static bool _isNameChar(int unit) =>
      unit >= 0x30 && unit <= 0x39 ||
      unit >= 0x41 && unit <= 0x5A ||
      unit >= 0x61 && unit <= 0x7A ||
      unit == 0x5F ||
      unit == 0x2D ||
      unit == 0x2E ||
      unit == 0x3A ||
      unit > 0x7F;

  XExpr parseExpression() => _or();

  XExpr _or() {
    var left = _and();
    while (_eatWord('or')) {
      left = _Binary('or', left, _and());
    }
    return left;
  }

  XExpr _and() {
    var left = _equality();
    while (_eatWord('and')) {
      left = _Binary('and', left, _equality());
    }
    return left;
  }

  XExpr _equality() {
    var left = _relational();
    while (true) {
      if (_eat('!=')) {
        left = _Binary('!=', left, _relational());
      } else if (_eat('=')) {
        left = _Binary('=', left, _relational());
      } else {
        return left;
      }
    }
  }

  XExpr _relational() {
    var left = _additive();
    while (true) {
      if (_eat('<=')) {
        left = _Binary('<=', left, _additive());
      } else if (_eat('>=')) {
        left = _Binary('>=', left, _additive());
      } else if (_eat('<')) {
        left = _Binary('<', left, _additive());
      } else if (_eat('>')) {
        left = _Binary('>', left, _additive());
      } else {
        return left;
      }
    }
  }

  XExpr _additive() {
    var left = _multiplicative();
    while (true) {
      _space();
      if (index < text.length && text[index] == '+') {
        index++;
        left = _Binary('+', left, _multiplicative());
      } else if (index < text.length &&
          text[index] == '-' &&
          index + 1 < text.length &&
          !_isNameChar(text.codeUnitAt(index + 1))) {
        index++;
        left = _Binary('-', left, _multiplicative());
      } else {
        return left;
      }
    }
  }

  XExpr _multiplicative() {
    var left = _unary();
    while (true) {
      _space();
      if (index < text.length && text[index] == '*') {
        index++;
        left = _Binary('*', left, _unary());
      } else if (_eatWord('div')) {
        left = _Binary('div', left, _unary());
      } else if (_eatWord('mod')) {
        left = _Binary('mod', left, _unary());
      } else {
        return left;
      }
    }
  }

  XExpr _unary() {
    _space();
    if (index < text.length && text[index] == '-') {
      index++;
      return _Negate(_unary());
    }
    return _union();
  }

  XExpr _union() {
    var left = _pathExpression();
    while (_eat('|')) {
      left = _Binary('|', left, _pathExpression());
    }
    return left;
  }

  XExpr _pathExpression() {
    _space();
    if (index >= text.length) {
      throw XPathSyntaxError('Unexpected end of expression');
    }
    final char = text[index];
    // Primary expressions: literals, numbers, calls, groups.
    if (char == '"' || char == "'") {
      final end = text.indexOf(char, index + 1);
      if (end < 0) throw XPathSyntaxError('Unterminated string');
      final value = text.substring(index + 1, end);
      index = end + 1;
      return _Literal(value);
    }
    if (char == '(') {
      index++;
      final inner = parseExpression();
      if (!_eat(')')) throw XPathSyntaxError("Expected ')'");
      return _continuePath(inner);
    }
    final digits = RegExp(r'\d+(\.\d+)?|\.\d+').matchAsPrefix(text, index);
    if (digits != null &&
        !(char == '.' && index + 1 < text.length && text[index + 1] == '.')) {
      index = digits.end;
      return _Literal(double.parse(digits.group(0) ?? '0'));
    }
    final call = RegExp(r'([A-Za-z_][\w.-]*)\s*\(').matchAsPrefix(text, index);
    if (call != null) {
      final name = call.group(1) ?? '';
      const nodeTypes = {'text', 'node', 'comment', 'processing-instruction'};
      if (!nodeTypes.contains(name)) {
        index = call.end;
        final args = <XExpr>[];
        if (!_eat(')')) {
          do {
            args.add(parseExpression());
          } while (_eat(','));
          if (!_eat(')')) throw XPathSyntaxError("Expected ')'");
        }
        return _continuePath(_Call(name, args));
      }
    }
    return _locationPath();
  }

  XExpr _continuePath(XExpr start) {
    _space();
    final steps = <_Step>[];
    while (true) {
      if (_eat('//')) {
        steps.add(_Step(_Axis.descendantOrSelf, 'node()', const []));
        steps.add(_step());
      } else if (_eat('/')) {
        steps.add(_step());
      } else {
        break;
      }
    }
    if (steps.isEmpty) return start;
    return _Path(absolute: false, steps: steps, start: start);
  }

  XExpr _locationPath() {
    _space();
    final steps = <_Step>[];
    var absolute = false;
    if (_eat('//')) {
      absolute = true;
      steps.add(_Step(_Axis.descendantOrSelf, 'node()', const []));
      steps.add(_step());
    } else if (_eat('/')) {
      absolute = true;
      _space();
      if (index < text.length && _startsStep()) steps.add(_step());
    } else {
      steps.add(_step());
    }
    while (true) {
      if (_eat('//')) {
        steps.add(_Step(_Axis.descendantOrSelf, 'node()', const []));
        steps.add(_step());
      } else if (_eat('/')) {
        steps.add(_step());
      } else {
        break;
      }
    }
    return _Path(absolute: absolute, steps: steps);
  }

  bool _startsStep() {
    if (index >= text.length) return false;
    final char = text[index];
    return char == '.' ||
        char == '@' ||
        char == '*' ||
        _isNameChar(text.codeUnitAt(index)) && char != '-';
  }

  _Step _step() {
    _space();
    if (_eat('..')) return _Step(_Axis.parent, 'node()', const []);
    if (index < text.length && text[index] == '.') {
      index++;
      return _Step(_Axis.self, 'node()', const []);
    }
    var axis = _Axis.child;
    if (_eat('@')) {
      axis = _Axis.attribute;
    } else {
      final named = RegExp(r'([a-z-]+)::').matchAsPrefix(text, index);
      if (named != null) {
        final axes = {
          'child': _Axis.child,
          'descendant': _Axis.descendant,
          'descendant-or-self': _Axis.descendantOrSelf,
          'parent': _Axis.parent,
          'ancestor': _Axis.ancestor,
          'ancestor-or-self': _Axis.ancestorOrSelf,
          'following-sibling': _Axis.followingSibling,
          'preceding-sibling': _Axis.precedingSibling,
          'following': _Axis.following,
          'preceding': _Axis.preceding,
          'self': _Axis.self,
          'attribute': _Axis.attribute,
        };
        final found = axes[named.group(1)];
        if (found == null) {
          throw XPathSyntaxError('Unknown axis ${named.group(1)}');
        }
        axis = found;
        index = named.end;
      }
    }
    _space();
    String test;
    if (index < text.length && text[index] == '*') {
      index++;
      test = '*';
    } else {
      final match = RegExp(r'[A-Za-z_][\w.:-]*').matchAsPrefix(text, index);
      if (match == null) {
        throw XPathSyntaxError('Expected a name test at position $index');
      }
      test = match.group(0) ?? '';
      index = match.end;
      if (_eat('(')) {
        if (!_eat(')')) throw XPathSyntaxError("Expected ')'");
        test = '$test()';
      }
    }
    final predicates = <XExpr>[];
    while (true) {
      _space();
      if (index < text.length && text[index] == '[') {
        index++;
        predicates.add(parseExpression());
        if (!_eat(']')) throw XPathSyntaxError("Expected ']'");
      } else {
        break;
      }
    }
    return _Step(axis, test, predicates);
  }
}

// ───────────── JavaScript API ─────────────

/// An `XPathResult`.
final class JsXPathResult extends JsObject {
  JsXPathResult(super.proto, this.type, this.value, this.arena);

  final int type;
  final XValue value;
  final DocumentArena arena;
  var cursor = 0;

  List<int> get nodes => switch (value) {
    final List<int> list => list,
    _ => const [],
  };

  @override
  String get className => 'XPathResult';
}

/// `XPathEvaluator`, `XPathResult` and `document.evaluate`.
final class XPathApi {
  XPathApi(this.ctx, this.exceptions);

  final DomContext ctx;
  final DomExceptionApi exceptions;

  late final JsObject resultProto;
  late final JsObject expressionProto;
  late final JsObject evaluatorProto;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  /// The attribute a negative node id stands for, as an object script sees.
  Object? _wrapNode(int node) {
    final attribute = _attributeNodes[node];
    if (attribute == null) return ctx.wrap(node);
    final attr = vm.getProp(ctx.wrap(attribute.element), 'getAttributeNode');
    if (attr is! JsFunction) return null;
    return vm.callFunction(attr, ctx.wrap(attribute.element), [attribute.name]);
  }

  JsXPathResult _evaluate(XPath expression, int context, int requested) {
    final XValue value;
    try {
      value = expression.evaluate(arena, context);
    } on XPathSyntaxError catch (error) {
      throw JsThrow(exceptions.make('SyntaxError', error.message));
    }
    final type = switch (requested) {
      0 => switch (value) {
        final double _ => 1,
        final String _ => 2,
        final bool _ => 3,
        _ => 4,
      },
      _ => requested,
    };
    return JsXPathResult(resultProto, type, value, arena);
  }

  XPath _parse(String text) {
    try {
      return XPath.parse(text);
    } on XPathSyntaxError catch (error) {
      throw JsThrow(
        exceptions.make(
          'SyntaxError',
          "Failed to execute 'evaluate' on 'Document': The string '$text' is not a valid XPath expression. ${error.message}",
        ),
      );
    }
  }

  void install() {
    resultProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    expressionProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    evaluatorProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    final result = vm.defineConstructor(
      'XPathResult',
      resultProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    const types = {
      'ANY_TYPE': 0,
      'NUMBER_TYPE': 1,
      'STRING_TYPE': 2,
      'BOOLEAN_TYPE': 3,
      'UNORDERED_NODE_ITERATOR_TYPE': 4,
      'ORDERED_NODE_ITERATOR_TYPE': 5,
      'UNORDERED_NODE_SNAPSHOT_TYPE': 6,
      'ORDERED_NODE_SNAPSHOT_TYPE': 7,
      'ANY_UNORDERED_NODE_TYPE': 8,
      'FIRST_ORDERED_NODE_TYPE': 9,
    };
    types.forEach((name, value) {
      result.put(name, value);
      resultProto.put(name, value);
    });
    JsXPathResult self(Object? value) {
      if (value is JsXPathResult) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    void mismatch(String what) => vm.throwError(
      'TypeError',
      "Failed to read the '$what' property from 'XPathResult': The result type is not ${switch (what) {
        'numberValue' => 'a number',
        'stringValue' => 'a string',
        'booleanValue' => 'a boolean',
        _ => 'a single node',
      }}.",
    );
    vm.accessor(
      resultProto,
      'resultType',
      (thisValue, _) => self(thisValue).type,
    );
    vm.accessor(resultProto, 'numberValue', (thisValue, _) {
      final r = self(thisValue);
      if (r.type != 1) mismatch('numberValue');
      return XPath.numberOf(r.arena, r.value);
    });
    vm.accessor(resultProto, 'stringValue', (thisValue, _) {
      final r = self(thisValue);
      if (r.type != 2) mismatch('stringValue');
      return XPath.stringOf(r.arena, r.value);
    });
    vm.accessor(resultProto, 'booleanValue', (thisValue, _) {
      final r = self(thisValue);
      if (r.type != 3) mismatch('booleanValue');
      return XPath.booleanOf(r.value);
    });
    vm.accessor(resultProto, 'singleNodeValue', (thisValue, _) {
      final r = self(thisValue);
      if (r.type != 8 && r.type != 9) mismatch('singleNodeValue');
      final nodes = r.nodes;
      return switch (nodes.isEmpty) {
        true => null,
        false => _wrapNode(nodes.first),
      };
    });
    vm.accessor(
      resultProto,
      'snapshotLength',
      (thisValue, _) => self(thisValue).nodes.length,
    );
    vm.accessor(resultProto, 'invalidIteratorState', (_, _) => false);
    vm.method(resultProto, 'snapshotItem', (thisValue, args) {
      final nodes = self(thisValue).nodes;
      final at = vm.toNumber(argAt(args, 0)).toInt();
      if (at < 0 || at >= nodes.length) return null;
      return _wrapNode(nodes[at]);
    }, arity: 1);
    vm.method(resultProto, 'iterateNext', (thisValue, _) {
      final r = self(thisValue);
      final nodes = r.nodes;
      if (r.cursor >= nodes.length) return null;
      return _wrapNode(nodes[r.cursor++]);
    });

    int typeOf(Object? value) => switch (value) {
      final num number => number.toInt(),
      _ => 0,
    };
    vm.method(ctx.documentProto, 'evaluate', (thisValue, args) {
      final expression = _parse(vm.toStringValue(argAt(args, 0)));
      final context = switch (argAt(args, 1)) {
        final value when identical(value, undefined) || value == null => 0,
        final value => ctx.requireNode(value),
      };
      return _evaluate(expression, context, typeOf(argAt(args, 3)));
    }, arity: 2);
    vm.method(
      ctx.documentProto,
      'createExpression',
      (_, args) => _expressionObject(_parse(vm.toStringValue(argAt(args, 0)))),
      arity: 1,
    );
    vm.method(ctx.documentProto, 'createNSResolver', (_, args) {
      final resolver = vm.newObject();
      vm.method(resolver, 'lookupNamespaceURI', (_, _) => null);
      return resolver;
    }, arity: 1);

    vm.defineConstructor(
      'XPathExpression',
      expressionProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.method(expressionProto, 'evaluate', (thisValue, args) {
      final holder = thisValue;
      final expression = switch (holder) {
        final JsObject object => object.lookup('\u0000xpath'),
        _ => null,
      };
      if (expression is! JsXPathBox) {
        vm.throwError('TypeError', 'Illegal invocation');
      }
      final context = switch (argAt(args, 0)) {
        final value when identical(value, undefined) || value == null => 0,
        final value => ctx.requireNode(value),
      };
      return _evaluate(expression.path, context, typeOf(argAt(args, 1)));
    }, arity: 1);

    vm.defineConstructor(
      'XPathEvaluator',
      evaluatorProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'XPathEvaluator': Please use the 'new' operator.",
      ),
      (_, target) => JsObject(vm.prototypeFor(target, evaluatorProto)),
    );
    vm.method(
      evaluatorProto,
      'createExpression',
      (_, args) => _expressionObject(_parse(vm.toStringValue(argAt(args, 0)))),
      arity: 1,
    );
    vm.method(evaluatorProto, 'createNSResolver', (_, _) {
      final resolver = vm.newObject();
      vm.method(resolver, 'lookupNamespaceURI', (_, _) => null);
      return resolver;
    }, arity: 1);
    vm.method(evaluatorProto, 'evaluate', (_, args) {
      final expression = _parse(vm.toStringValue(argAt(args, 0)));
      final context = switch (argAt(args, 1)) {
        final value when identical(value, undefined) || value == null => 0,
        final value => ctx.requireNode(value),
      };
      return _evaluate(expression, context, typeOf(argAt(args, 3)));
    }, arity: 2);
  }

  JsObject _expressionObject(XPath path) {
    final object = JsObject(expressionProto);
    object.put('\u0000xpath', JsXPathBox(path));
    object.nonEnumerable = {'\u0000xpath'};
    return object;
  }
}

/// Carries a parsed expression inside a script object.
final class JsXPathBox {
  const JsXPathBox(this.path);

  final XPath path;
}
