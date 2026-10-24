import 'package:fluffy_js/src/ast/ast.dart';

/// Whether [value] is plainly a number, so `target += value` stays a numeric
/// add and never builds a string.
bool isNumericExpr(Expr value) => switch (value) {
  NumberLit() || Update() => true,
  Unary(operator: '-' || '+' || '~') => true,
  Binary(operator: '-' || '*' || '/' || '%' || '**') => true,
  Binary(operator: '&' || '|' || '^' || '<<' || '>>' || '>>>') => true,
  _ => false,
};

/// The pieces `target = target + a + b` appends, `[a, b]`, or `null` when
/// [value] is not that shape.
///
/// Later pieces run after the first append has already changed a rope the
/// target holds, so they must not be able to read the target: they may not
/// mention it, and may call functions only when [allowCalls] says no call can
/// reach the target (a local no closure captures).
List<Expr>? selfAppendPieces(
  Pattern target,
  Expr value, {
  required bool allowCalls,
}) {
  final pieces = <Expr>[];
  var cursor = value;
  while (cursor is Binary && cursor.operator == '+') {
    pieces.add(cursor.right);
    cursor = cursor.left;
  }
  if (pieces.isEmpty || !_sameTarget(target, cursor)) return null;
  final ordered = pieces.reversed.toList();
  final key = _targetKey(target);
  for (var index = 1; index < ordered.length; index++) {
    if (!_isStable(ordered[index], key, allowCalls)) return null;
  }
  return ordered;
}

bool _sameTarget(Pattern target, Expr leaf) => switch ((target, leaf)) {
  (
    PatIdent(name: final name, withBindings: final inner),
    Ident(name: final other, withBindings: final outer),
  ) =>
    name == other && inner.isEmpty && outer.isEmpty,
  (PatExpr(:final expression), _) => _sameReference(expression, leaf),
  _ => false,
};

/// Whether [first] and [second] read the same storage and reading it twice
/// has no side effect.
bool _sameReference(Expr first, Expr second) => switch ((first, second)) {
  (
    Ident(name: final name, withBindings: final inner),
    Ident(name: final other, withBindings: final outer),
  ) =>
    name == other && inner.isEmpty && outer.isEmpty,
  (ThisExpr(), ThisExpr()) => true,
  (StringLit(value: final text), StringLit(value: final other)) =>
    text == other,
  (NumberLit(value: final number), NumberLit(value: final other)) =>
    number == other,
  (
    Member(object: final object, property: final name, optional: false),
    Member(object: final otherObject, property: final other, optional: false),
  ) =>
    name == other && _sameReference(object, otherObject),
  (
    Index(object: final object, index: final index, optional: false),
    Index(object: final otherObject, index: final other, optional: false),
  ) =>
    _sameReference(object, otherObject) && _sameReference(index, other),
  _ => false,
};

/// The name later pieces must not read: the variable, the property, or `null`
/// for a computed key, which no later piece may index at all.
String? _targetKey(Pattern target) => switch (target) {
  PatIdent(:final name) => name,
  PatExpr(expression: Member(:final property)) => property,
  _ => null,
};

/// Whether [piece] can run before `target += piece` reads the target: it
/// does not mention [key] and, unless [allowCalls], calls nothing that could
/// change the target.
bool isStablePiece(Expr piece, String key, {required bool allowCalls}) =>
    _isStable(piece, key, allowCalls);

bool _isStable(Expr piece, String? key, bool allowCalls) {
  bool stable(Expr inner) => _isStable(inner, key, allowCalls);
  return switch (piece) {
    NumberLit() ||
    StringLit() ||
    BoolLit() ||
    NullLit() ||
    BigIntLit() ||
    ThisExpr() => true,
    Ident(:final name) => name != key,
    Member(:final object, :final property) => property != key && stable(object),
    Index(:final object, :final index) =>
      key != null && stable(object) && stable(index),
    Binary(:final left, :final right) => stable(left) && stable(right),
    Logical(:final left, :final right) => stable(left) && stable(right),
    Unary(:final operator, :final argument) =>
      operator != 'delete' && stable(argument),
    Conditional(:final test, :final consequent, :final alternate) =>
      stable(test) && stable(consequent) && stable(alternate),
    TemplateLit(:final expressions) => expressions.every(stable),
    Call(:final callee, :final arguments) =>
      allowCalls && stable(callee) && arguments.every(stable),
    _ => false,
  };
}
