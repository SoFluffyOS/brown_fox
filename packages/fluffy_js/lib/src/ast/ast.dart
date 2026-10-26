import 'package:fluffy_js/src/lexer/name_table.dart';

/// How a name resolves once scopes are analysed.
enum BindingKind { local, upvalue, global }

/// A resolved variable reference, filled in by the resolver.
final class Binding {
  Binding(
    this.kind,
    this.index, {
    this.isConst = false,
    this.variable,
    this.origin,
    this.importKey,
    this.tdz,
  });

  /// Set when the variable may be read or written before its `let`, `const`
  /// or class declaration has run. Null when it cannot.
  final TdzCheck? tdz;

  /// Whether this reference must test for the uninitialized marker.
  bool get needsTdzCheck => tdz?.needed ?? false;

  final BindingKind kind;

  /// For a module import: the exported name read from the namespace this
  /// binding holds, or `*` when the binding is the namespace itself.
  final String? importKey;

  /// Local slot, upvalue index, or `-1` for a global.
  final int index;
  final bool isConst;

  /// The declaration, for locals, so codegen can read whether it is captured.
  final VarInfo? variable;

  /// For an upvalue: the declaration in the enclosing function it reaches.
  final VarInfo? origin;

  bool get isCell => kind == BindingKind.local && (variable?.captured ?? false);

  /// Whether the variable may hold a string being built by `+=`.
  bool get appendsText =>
      importKey == null && ((variable ?? origin)?.appendsText ?? false);
}

sealed class Node {
  Node(this.line);

  final int line;
}

// ───────────────────────────── expressions ─────────────────────────────

sealed class Expr extends Node {
  Expr(super.line);
}

final class BigIntLit extends Expr {
  BigIntLit(super.line, this.value);

  final BigInt value;
}

final class NumberLit extends Expr {
  NumberLit(super.line, this.value);

  final num value;
}

final class StringLit extends Expr {
  StringLit(super.line, this.value);

  final String value;
}

final class BoolLit extends Expr {
  BoolLit(super.line, this.value);

  final bool value;
}

final class NullLit extends Expr {
  NullLit(super.line);
}

final class RegexLit extends Expr {
  RegexLit(super.line, this.pattern, this.flags);

  final String pattern;
  final String flags;
}

final class TemplateLit extends Expr {
  TemplateLit(super.line, this.strings, this.expressions);

  final List<String> strings;
  final List<Expr> expressions;
}

final class TaggedTemplate extends Expr {
  TaggedTemplate(
    super.line,
    this.tag,
    this.strings,
    this.raws,
    this.expressions,
  );

  final Expr tag;
  final List<String> strings;
  final List<String> raws;
  final List<Expr> expressions;
}

final class Ident extends Expr {
  Ident(super.line, this.name);

  final String name;
  Binding? binding;

  /// The `with` objects, innermost first, this name must be looked up in
  /// before its ordinary binding.
  List<Binding> withBindings = const [];
}

final class ThisExpr extends Expr {
  ThisExpr(super.line);

  Binding? binding;
}

/// `new.target`.
final class NewTargetExpr extends Expr {
  NewTargetExpr(super.line);
}

final class SuperExpr extends Expr {
  SuperExpr(super.line);
}

final class ArrayLit extends Expr {
  ArrayLit(super.line, this.elements);

  /// `null` marks a hole.
  final List<Expr?> elements;
}

final class SpreadElement extends Expr {
  SpreadElement(super.line, this.argument);

  final Expr argument;
}

final class ObjectProperty {
  ObjectProperty({
    required this.key,
    required this.value,
    this.computed = false,
    this.shorthand = false,
    this.kind = PropertyKind.init,
    this.spread = false,
  });

  /// A [StringLit] key, or any expression when [computed].
  final Expr key;
  final Expr value;
  final bool computed;
  final bool shorthand;
  final PropertyKind kind;
  final bool spread;
}

enum PropertyKind { init, getter, setter }

final class ObjectLit extends Expr {
  ObjectLit(super.line, this.properties);

  final List<ObjectProperty> properties;
}

final class FunctionExpr extends Expr {
  FunctionExpr(super.line, this.function);

  final FunctionNode function;
}

final class ClassExpr extends Expr {
  ClassExpr(super.line, this.classNode);

  final ClassNode classNode;
}

final class Unary extends Expr {
  Unary(super.line, this.operator, this.argument);

  final String operator;
  final Expr argument;
}

final class Update extends Expr {
  Update(super.line, this.operator, this.prefix, this.argument);

  final String operator;
  final bool prefix;
  final Expr argument;
}

final class Binary extends Expr {
  Binary(super.line, this.operator, this.left, this.right);

  final String operator;
  final Expr left;
  final Expr right;
}

final class Logical extends Expr {
  Logical(super.line, this.operator, this.left, this.right);

  final String operator;
  final Expr left;
  final Expr right;
}

final class Assign extends Expr {
  Assign(super.line, this.operator, this.target, this.value);

  final String operator;

  /// A [Pattern] for `=`, an [Expr] target for compound operators.
  final Object target;
  final Expr value;
}

final class Conditional extends Expr {
  Conditional(super.line, this.test, this.consequent, this.alternate);

  final Expr test;
  final Expr consequent;
  final Expr alternate;
}

final class Call extends Expr {
  Call(super.line, this.callee, this.arguments, {this.optional = false});

  final Expr callee;
  final List<Expr> arguments;
  final bool optional;

  /// For a direct `eval` call: the variables the evaluated code can see.
  EvalScopeExpr? evalScope;
}

/// The hidden last argument of a direct `eval` call: an array holding the
/// variable names, the caller's `this` and the cell of each variable, which
/// the evaluated code reads and writes as upvalues.
final class EvalScopeExpr extends Expr {
  EvalScopeExpr(super.line, this.thisValue, this.names, this.bindings);

  final ThisExpr thisValue;
  final List<String> names;
  final List<Binding> bindings;
}

final class New extends Expr {
  New(super.line, this.callee, this.arguments);

  final Expr callee;
  final List<Expr> arguments;
}

final class Member extends Expr {
  Member(super.line, this.object, this.property, {this.optional = false});

  final Expr object;
  final String property;
  final bool optional;
}

final class Index extends Expr {
  Index(super.line, this.object, this.index, {this.optional = false});

  final Expr object;
  final Expr index;
  final bool optional;
}

final class Sequence extends Expr {
  Sequence(super.line, this.expressions);

  final List<Expr> expressions;
}

final class Await extends Expr {
  Await(super.line, this.argument);

  final Expr argument;
}

/// `yield value` or `yield* iterable` inside a generator.
final class Yield extends Expr {
  Yield(
    super.line,
    this.argument, {
    this.delegate = false,
    this.isAsync = false,
  });

  final Expr? argument;
  final bool delegate;

  /// Whether it sits in an async generator, where `yield*` walks an async
  /// iterator and awaits each step.
  final bool isAsync;
}

/// Marks a rest parameter inside a [PatDefault].
final class RestMarker extends Expr {
  RestMarker(super.line);
}

// ───────────────────────────── patterns ─────────────────────────────

sealed class Pattern extends Node {
  Pattern(super.line);
}

final class PatIdent extends Pattern {
  PatIdent(super.line, this.name);

  final String name;
  Binding? binding;

  /// The `with` objects, innermost first, an assignment goes through.
  List<Binding> withBindings = const [];
}

/// An assignment target that is a member expression.
final class PatExpr extends Pattern {
  PatExpr(super.line, this.expression);

  final Expr expression;
}

final class PatDefault extends Pattern {
  PatDefault(super.line, this.target, this.defaultValue);

  final Pattern target;
  final Expr defaultValue;
}

final class PatArray extends Pattern {
  PatArray(super.line, this.elements, this.rest);

  final List<Pattern?> elements;
  final Pattern? rest;
}

final class PatProperty {
  const PatProperty(this.key, this.computed, this.value);

  final Expr key;
  final bool computed;
  final Pattern value;
}

final class PatObject extends Pattern {
  PatObject(super.line, this.properties, this.rest);

  final List<PatProperty> properties;
  final Pattern? rest;
}

// ───────────────────────────── statements ─────────────────────────────

sealed class Stmt extends Node {
  Stmt(super.line);
}

final class ExprStmt extends Stmt {
  ExprStmt(super.line, this.expression);

  final Expr expression;
}

enum VarKind { varKind, letKind, constKind }

final class Declarator {
  const Declarator(this.target, this.init);

  final Pattern target;
  final Expr? init;
}

final class VarDecl extends Stmt {
  VarDecl(super.line, this.kind, this.declarations);

  final VarKind kind;
  final List<Declarator> declarations;
}

final class FunctionDecl extends Stmt {
  FunctionDecl(super.line, this.function);

  final FunctionNode function;
  Binding? binding;

  /// The `var` of the same name a function declared in a block also sets
  /// when the declaration is reached (Annex B.3.3), if there is one.
  Binding? annexBBinding;
}

final class ClassDecl extends Stmt {
  ClassDecl(super.line, this.classNode);

  final ClassNode classNode;
  Binding? binding;
}

final class Return extends Stmt {
  Return(super.line, this.argument);

  final Expr? argument;
}

final class If extends Stmt {
  If(super.line, this.test, this.consequent, this.alternate);

  final Expr test;
  final Stmt consequent;
  final Stmt? alternate;
}

final class For extends Stmt {
  For(super.line, this.init, this.test, this.update, this.body);

  /// A [VarDecl], an [ExprStmt] or `null`.
  final Stmt? init;
  final Expr? test;
  final Expr? update;
  final Stmt body;
}

final class ForIn extends Stmt {
  ForIn(
    super.line,
    this.declaration,
    this.target,
    this.object,
    this.body, {
    required this.isOf,
  });

  final VarKind? declaration;
  final Pattern target;
  final Expr object;
  final Stmt body;
  final bool isOf;
}

final class While extends Stmt {
  While(super.line, this.test, this.body);

  final Expr test;
  final Stmt body;
}

final class DoWhile extends Stmt {
  DoWhile(super.line, this.body, this.test);

  final Stmt body;
  final Expr test;
}

final class Break extends Stmt {
  Break(super.line, this.label);

  final String? label;
}

final class Continue extends Stmt {
  Continue(super.line, this.label);

  final String? label;
}

final class Throw extends Stmt {
  Throw(super.line, this.argument);

  final Expr argument;
}

final class Try extends Stmt {
  Try(super.line, this.block, this.catchParam, this.handler, this.finalizer);

  final Block block;
  final Pattern? catchParam;
  final Block? handler;
  final Block? finalizer;
}

final class SwitchCase {
  const SwitchCase(this.test, this.body);

  /// `null` for `default`.
  final Expr? test;
  final List<Stmt> body;
}

final class Switch extends Stmt {
  Switch(super.line, this.discriminant, this.cases);

  final Expr discriminant;
  final List<SwitchCase> cases;
}

final class Block extends Stmt {
  Block(super.line, this.body);

  final List<Stmt> body;
}

/// `with (object) body`: names in [body] resolve against [object] first.
final class With extends Stmt {
  With(super.line, this.object, this.body, this.name);

  final Expr object;
  final Stmt body;

  /// The hidden variable that holds [object] while [body] runs.
  final String name;
  Binding? binding;
}

final class Labeled extends Stmt {
  Labeled(super.line, this.label, this.body);

  final String label;
  final Stmt body;
}

final class Empty extends Stmt {
  Empty(super.line);
}

// ───────────────────────────── functions & classes ─────────────────────────────

enum FunctionKind { normal, arrow, method, getter, setter, constructor }

final class FunctionNode {
  FunctionInfo? info;

  /// The body, when it was skipped at parse time and awaits its first call.
  LazyBody? lazy;

  /// Whether the function came from a declaration statement.
  bool isDeclaration = false;

  FunctionNode({
    required this.name,
    required this.params,
    required this.body,
    required this.kind,
    this.isAsync = false,
    this.isGenerator = false,
    this.expressionBody,
    this.sourceStart = 0,
    this.sourceEnd = 0,
    this.line = 0,
    this.isStrict = false,
  });

  /// Whether the function runs in strict mode: written under a `"use strict"`
  /// directive, inside a class or module, or inside strict code.
  bool isStrict;

  /// For a module's wrapper function: the names its imports declare.
  List<ImportAlias>? importAliases;

  String name;

  /// The name an anonymous function takes from where it is written, as in
  /// `const f = () => {}`. It is not a binding.
  String inferredName = '';
  final List<Pattern> params;

  /// The statements of the body; empty while [lazy] holds the body unparsed.
  List<Stmt> body;
  final FunctionKind kind;
  final bool isAsync;
  final bool isGenerator;

  /// The expression of a concise arrow body.
  final Expr? expressionBody;
  int sourceStart;
  int sourceEnd;
  final int line;

  bool get isArrow => kind == FunctionKind.arrow;
}

/// The text and names a function parsed later needs.
final class LazyScript {
  LazyScript(this.source, this.names);

  final String source;
  final NameTable names;
}

/// A function body the parser skipped. [start] is the offset of its opening
/// brace and [line] the line it is on, which is where a later parse begins.
final class LazyBody {
  LazyBody(
    this.script,
    this.start,
    this.line,
    this.names,
    this.appendTargets,
    this.threshold,
    this.strict,
  );

  /// Whether the code around the function is strict, which it inherits.
  final bool strict;

  final LazyScript script;
  final int start;
  final int line;

  /// The size below which functions inside this body are parsed at once.
  final int threshold;

  /// The identifiers the body and the parameters mention, until the resolver
  /// has turned them into captures.
  List<String>? names;

  /// Names the body seems to build strings in with `+=`, which the enclosing
  /// function must then read flat.
  List<String>? appendTargets;

  /// The outer variables the body may use, with the binding each has from
  /// the function's point of view.
  List<String> captureNames = const [];
  List<Binding> captureBindings = const [];
}

enum MemberKind { method, getter, setter, field, constructor, staticBlock }

final class ClassMember {
  const ClassMember({
    required this.key,
    required this.computed,
    required this.isStatic,
    required this.kind,
    this.function,
    this.value,
  });

  final Expr key;
  final bool computed;
  final bool isStatic;
  final MemberKind kind;
  final FunctionNode? function;

  /// A field's initializer.
  final Expr? value;
}

final class ClassNode {
  ClassNode({
    required this.name,
    required this.superClass,
    required this.members,
    this.line = 0,
    this.sourceStart = 0,
    this.sourceEnd = 0,
  });

  /// Where the class text sits in the source, for `toString`.
  final int sourceStart;
  final int sourceEnd;

  /// The inner binding of a named class expression, for the class body.
  VarInfo? selfVar;

  String name;

  /// The name an anonymous class expression takes from where it is written.
  String inferredName = '';
  final Expr? superClass;
  final List<ClassMember> members;
  final int line;
}

/// A whole script.
final class Program {
  Program(this.body, {this.isStrict = false});

  final List<Stmt> body;

  /// Whether the script starts with a `"use strict"` directive.
  final bool isStrict;
  FunctionInfo? info;
}

/// Whether [pattern] is a rest parameter produced by the parser.
bool isRestParameter(Pattern pattern) =>
    pattern is PatDefault && pattern.defaultValue is RestMarker;

/// Whether one reference to a `let`, `const` or class variable has to check
/// that the variable is initialized. A hoisted function reaching a variable
/// declared in its own scope is decided only once the variable's declaration
/// has been seen, so the flag can change until resolution ends.
final class TdzCheck {
  TdzCheck({required this.needed});

  bool needed;
}

/// A declared variable, shared by every reference to it.
final class VarInfo {
  VarInfo(this.name, this.slot, {bool isConst = false})
    : _flags = switch (isConst) {
        true => _constFlag,
        false => 0,
      };

  static const int _constFlag = 1;
  static const int _capturedFlag = 2;
  static const int _appendsTextFlag = 4;
  static const int _lexicalFlag = 8;
  static const int _hoistedFunctionFlag = 16;
  static const int _usesTdzFlag = 32;
  static const int _noTdzFlag = 64;
  static const int _reassignedFlag = 128;

  final String name;
  final int slot;
  int _flags;

  bool _has(int flag) => _flags & flag != 0;

  void _set(int flag, bool on) {
    _flags = switch (on) {
      true => _flags | flag,
      false => _flags & ~flag,
    };
  }

  bool get isConst => _has(_constFlag);

  /// For an imported name: the hidden variable holding the exporting module's
  /// namespace and the key to read from it.
  String? importHost;
  String? importKey;

  /// Whether an inner function captures it, so it lives in a cell.
  bool get captured => _has(_capturedFlag);
  set captured(bool value) => _set(_capturedFlag, value);

  /// Whether a `+=` appends to it, so it may hold a string under
  /// construction and reads must flatten it.
  bool get appendsText => _has(_appendsTextFlag);
  set appendsText(bool value) => _set(_appendsTextFlag, value);

  /// Whether it is declared by `let`, `const` or `class` inside a function,
  /// so it is uninitialized until its declaration runs.
  bool get isLexical => _has(_lexicalFlag);
  set isLexical(bool value) => _set(_lexicalFlag, value);

  /// Whether it is the name of a function declaration, which exists from the
  /// start of its scope.
  bool get isHoistedFunction => _has(_hoistedFunctionFlag);
  set isHoistedFunction(bool value) => _set(_hoistedFunctionFlag, value);

  /// Whether some reference checks it, so the scope has to start it out
  /// uninitialized.
  bool get usesTdz => _has(_usesTdzFlag);
  set usesTdz(bool value) => _set(_usesTdzFlag, value);

  /// Whether a direct `eval` can reach it, which cannot test for the marker.
  bool get noTdz => _has(_noTdzFlag);
  set noTdz(bool value) => _set(_noTdzFlag, value);

  /// Whether code assigns to it after its declaration, as sloppy code may
  /// assign to `arguments`.
  bool get reassigned => _has(_reassignedFlag);
  set reassigned(bool value) => _set(_reassignedFlag, value);

  /// When resolution passed the end of its declaration, or `-1` before that.
  int initTick = -1;

  /// When resolution first met a reference to it, for a hoisted function.
  int firstRefTick = -1;

  /// The scope that declares it, to tell a hoisted function in that scope
  /// from a function in a nested one.
  Object? declScope;

  /// The `case` of a `switch` that declares it, whose other cases can run
  /// without the declaration.
  Object? caseOwner;

  /// References from hoisted functions to wait on until its declaration is
  /// seen: the check and the function it belongs to.
  List<(TdzCheck, VarInfo)>? pendingTdz;
}

/// Per-function facts the resolver collects for the compiler.
final class FunctionInfo {
  /// Upvalues in capture order, each `(index << 1) | fromParentLocal`: the
  /// index into the creating frame's locals when the bit is set, else into
  /// the creating closure's upvalues.
  final List<int> captures = [];
  var localCount = 0;
  var usesArguments = false;

  /// References to `arguments` in the function, and how many of them are
  /// the object of `.length` or of an element access: when every one is,
  /// the object can wait until code needs it.
  var argumentsReads = 0;
  var argumentsElementReads = 0;
  VarInfo? thisVar;
  VarInfo? argumentsVar;
  VarInfo? selfVar;

  List<VarInfo>? _paramVars;
  List<VarInfo>? _hoisted;
  List<String>? _globalVars;

  /// Slots of parameters, in order.
  List<VarInfo> get paramVars => _paramVars ?? const [];

  void addParam(VarInfo variable) => (_paramVars ??= []).add(variable);

  /// `var` and function-scope variables needing a cell at entry.
  List<VarInfo> get hoisted => _hoisted ?? const [];

  void addHoisted(VarInfo variable) => (_hoisted ??= []).add(variable);

  /// Names of top-level `var` declarations in a script, which are globals.
  List<String> get globalVars => _globalVars ?? const [];

  void addGlobalVar(String name) => (_globalVars ??= []).add(name);
}

/// One name an `import` declaration brings in. [host] is the hidden variable
/// that holds the module's namespace; [key] is the export read from it, or
/// `*` for `import * as name`.
final class ImportAlias {
  const ImportAlias(this.local, this.host, this.key);

  final String local;
  final String host;
  final String key;
}

/// An `export ... from` that forwards names of another module.
final class ReExport {
  const ReExport(this.exported, this.imported, this.request);

  /// The name this module exports, or `*` for `export * from`.
  final String exported;

  /// The name read from the other module, or `*` for its whole namespace.
  final String imported;

  /// The specifier as written.
  final String request;
}

/// A parsed ES module: a wrapper function plus what the loader needs.
final class ModuleUnit {
  ModuleUnit(this.function, this.requests, this.reExports, this.isAsync);

  /// Takes `*export`, `*import`, `*dynamicImport` and `*meta`; as a generator
  /// it runs its exports setup on the first `next` and its body on the second.
  final FunctionNode function;

  /// Specifiers of every module this one imports from, once each, in order.
  final List<String> requests;
  final List<ReExport> reExports;

  /// Whether the body uses top-level `await`, which makes it an async
  /// function without a link step.
  final bool isAsync;
}
