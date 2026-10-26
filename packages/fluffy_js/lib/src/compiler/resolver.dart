import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/append_pattern.dart';

final class _Scope {
  final Map<String, VarInfo> vars = {};

  /// The hidden variable holding the object of a `with` statement whose
  /// body this scope encloses.
  String? withVar;
}

final class _FuncContext {
  _FuncContext(
    this.parent,
    this.info, {
    required this.isArrow,
    required this.isScript,
  });

  final _FuncContext? parent;
  final FunctionInfo info;
  final bool isArrow;
  final bool isScript;
  final List<_Scope> scopes = [];
  final Map<int, int> _captureIndex = {};

  /// For the root context of a function compiled on its first call: how
  /// each outer variable it may use looks from inside, fixed when the parent
  /// was resolved.
  Map<String, Binding>? frozen;

  /// Index in [scopes] of the scope holding parameters and `var`s.
  var functionScope = 0;

  /// For a function declaration: its own name, which exists from the start of
  /// the scope that declares it.
  VarInfo? hoistedVar;

  /// The `switch` case the code being resolved sits in, if any.
  Object? currentCase;

  /// The case of the enclosing function's `switch` this function was made in.
  Object? createdInCase;

  /// Whether the innermost scope is the script's outermost, whose
  /// declarations are global.
  bool get atGlobalScope => isScript && scopes.length == 1;

  VarInfo? find(String name) {
    for (var index = scopes.length - 1; index >= 0; index--) {
      final found = scopes[index].vars[name];
      if (found != null) return found;
    }
    return null;
  }

  VarInfo declare(String name, {bool isConst = false, int scopeIndex = -1}) {
    final scope = switch (scopeIndex < 0) {
      true => scopes.last,
      false => scopes[scopeIndex],
    };
    final existing = scope.vars[name];
    if (existing != null) return existing;
    final variable = VarInfo(name, info.localCount++, isConst: isConst)
      ..declScope = scope;
    scope.vars[name] = variable;
    return variable;
  }

  int addCapture(bool fromParentLocal, int index) {
    final key = switch (fromParentLocal) {
      true => (index << 1) | 1,
      false => index << 1,
    };
    final existing = _captureIndex[key];
    if (existing != null) return existing;
    final created = info.captures.length;
    info.captures.add(key);
    _captureIndex[key] = created;
    return created;
  }
}

/// Resolves every name to a local slot, an upvalue or a global, marks the
/// locals that closures capture, and hoists `var` and function declarations.
final class Resolver {
  late _FuncContext _context;

  /// Whether the code resolved so far has a `with` statement, the only place
  /// a name can resolve through an object at run time.
  var sawWith = false;

  /// Counts the events whose order decides whether a variable can be used
  /// before it is initialized: declarations ending and hoisted functions
  /// being named.
  var _tick = 0;

  /// The `switch` case whose declarations are being declared.
  Object? _declaringCase;

  /// Resolves a script. For a direct `eval`, [outer] names the caller's
  /// variables, which the script reaches as upvalues whose cells the caller
  /// passes in the same order.
  void resolveProgram(Program program, {List<String> outer = const []}) {
    final info = FunctionInfo();
    program.info = info;
    _FuncContext? caller;
    if (outer.isNotEmpty) {
      caller = _FuncContext(
        null,
        FunctionInfo(),
        isArrow: false,
        isScript: false,
      )..scopes.add(_Scope());
      for (final name in outer) {
        // Reads stay flat: the caller's cell may hold a string under
        // construction.
        caller.declare(name).appendsText = true;
      }
    }
    _context = _FuncContext(caller, info, isArrow: false, isScript: true);
    _context.scopes.add(_Scope());
    _hoistVars(program.body);
    _declareBlockNames(program.body, hoistFunctions: true);
    for (final statement in program.body) {
      _statement(statement);
    }
  }

  // ───────────── declarations ─────────────

  void _hoistVars(List<Stmt> body) {
    for (final statement in body) {
      _hoistStatement(statement);
    }
  }

  void _hoistStatement(Stmt statement) {
    switch (statement) {
      case VarDecl() when statement.kind == VarKind.varKind:
        for (final declarator in statement.declarations) {
          _hoistPattern(declarator.target);
        }
      case If():
        _hoistStatement(statement.consequent);
        final alternate = statement.alternate;
        if (alternate != null) _hoistStatement(alternate);
      case For():
        final init = statement.init;
        if (init != null) _hoistStatement(init);
        _hoistStatement(statement.body);
      case ForIn():
        if (statement.declaration == VarKind.varKind) {
          _hoistPattern(statement.target);
        }
        _hoistStatement(statement.body);
      case While():
        _hoistStatement(statement.body);
      case DoWhile():
        _hoistStatement(statement.body);
      case Try():
        _hoistStatement(statement.block);
        final handler = statement.handler;
        if (handler != null) _hoistStatement(handler);
        final finalizer = statement.finalizer;
        if (finalizer != null) _hoistStatement(finalizer);
      case Switch():
        for (final switchCase in statement.cases) {
          _hoistVars(switchCase.body);
        }
      case Block():
        for (final inner in statement.body) {
          if (inner is FunctionDecl) {
            _declareAnnexBVar(inner.function.name);
            continue;
          }
          _hoistStatement(inner);
        }
      case Labeled():
        _hoistStatement(statement.body);
      case With():
        _hoistStatement(statement.body);
      default:
        break;
    }
  }

  void _hoistPattern(Pattern pattern) {
    switch (pattern) {
      case PatIdent():
        _declareVar(pattern.name);
      case PatDefault():
        _hoistPattern(pattern.target);
      case PatArray():
        for (final element in pattern.elements) {
          if (element != null) _hoistPattern(element);
        }
        final rest = pattern.rest;
        if (rest != null) _hoistPattern(rest);
      case PatObject():
        for (final property in pattern.properties) {
          _hoistPattern(property.value);
        }
        final rest = pattern.rest;
        if (rest != null) _hoistPattern(rest);
      case PatExpr():
        break;
    }
  }

  /// A function declared in a block is also a `var` of the enclosing
  /// function, unless a parameter or lexical name already holds the name.
  void _declareAnnexBVar(String name) {
    if (!_context.isScript) {
      final scope = _context.scopes[_context.functionScope];
      if (scope.vars.containsKey(name)) return;
    }
    _declareVar(name);
  }

  /// The binding a block-level function also assigns, once the block's own
  /// binding exists.
  Binding? _annexBBinding(String name) {
    if (_context.isScript) {
      return switch (_context.info.globalVars.contains(name)) {
        true => Binding(BindingKind.global, -1),
        false => null,
      };
    }
    final variable = _context.scopes[_context.functionScope].vars[name];
    if (variable == null || !_context.info.hoisted.contains(variable)) {
      return null;
    }
    return Binding(BindingKind.local, variable.slot, variable: variable);
  }

  void _declareVar(String name) {
    if (_context.isScript) {
      if (!_context.info.globalVars.contains(name)) {
        _context.info.addGlobalVar(name);
      }
      return;
    }
    final scope = _context.scopes[_context.functionScope];
    if (scope.vars.containsKey(name)) return;
    final variable = _context.declare(name, scopeIndex: _context.functionScope);
    _context.info.addHoisted(variable);
  }

  void _declareBlockNames(List<Stmt> body, {required bool hoistFunctions}) {
    for (final statement in body) {
      switch (statement) {
        case VarDecl() when statement.kind != VarKind.varKind:
          for (final declarator in statement.declarations) {
            _declarePattern(
              declarator.target,
              isConst: statement.kind == VarKind.constKind,
              lexical: true,
            );
          }
        case FunctionDecl():
          final binding = _declareName(
            statement.function.name,
            isConst: false,
            hoistedFunction: true,
          );
          statement.binding = binding;
        case ClassDecl():
          statement.binding = _declareName(
            statement.classNode.name,
            isConst: false,
            lexical: true,
          );
        default:
          break;
      }
    }
  }

  Binding _declareName(
    String name, {
    required bool isConst,
    bool lexical = false,
    bool hoistedFunction = false,
  }) {
    if (_context.atGlobalScope) return Binding(BindingKind.global, -1);
    final variable = _context.declare(name, isConst: isConst);
    if (lexical) {
      variable
        ..isLexical = true
        ..caseOwner = _declaringCase;
    }
    if (hoistedFunction) variable.isHoistedFunction = true;
    return Binding(
      BindingKind.local,
      variable.slot,
      isConst: isConst,
      variable: variable,
    );
  }

  void _declarePattern(
    Pattern pattern, {
    required bool isConst,
    bool lexical = false,
  }) {
    switch (pattern) {
      case PatIdent():
        pattern.binding = _declareName(
          pattern.name,
          isConst: isConst,
          lexical: lexical,
        );
      case PatDefault():
        _declarePattern(pattern.target, isConst: isConst, lexical: lexical);
      case PatArray():
        for (final element in pattern.elements) {
          if (element != null) {
            _declarePattern(element, isConst: isConst, lexical: lexical);
          }
        }
        final rest = pattern.rest;
        if (rest != null) {
          _declarePattern(rest, isConst: isConst, lexical: lexical);
        }
      case PatObject():
        for (final property in pattern.properties) {
          _declarePattern(property.value, isConst: isConst, lexical: lexical);
        }
        final rest = pattern.rest;
        if (rest != null) {
          _declarePattern(rest, isConst: isConst, lexical: lexical);
        }
      case PatExpr():
        break;
    }
  }

  /// Notes that the declaration of every name in [pattern] has finished, so
  /// later code in the same function can use it without a check.
  void _markInitialized(Pattern pattern) {
    switch (pattern) {
      case PatIdent():
        final variable = pattern.binding?.variable;
        if (variable != null) _initialize(variable);
      case PatDefault():
        _markInitialized(pattern.target);
      case PatArray():
        for (final element in pattern.elements) {
          if (element != null) _markInitialized(element);
        }
        final rest = pattern.rest;
        if (rest != null) _markInitialized(rest);
      case PatObject():
        for (final property in pattern.properties) {
          _markInitialized(property.value);
        }
        final rest = pattern.rest;
        if (rest != null) _markInitialized(rest);
      case PatExpr():
        break;
    }
  }

  void _initialize(VarInfo variable) {
    if (!variable.isLexical) return;
    variable.initTick = _tick++;
    final waiting = variable.pendingTdz;
    if (waiting == null) return;
    variable.pendingTdz = null;
    for (final (check, function) in waiting) {
      final referencedEarly =
          function.firstRefTick >= 0 &&
          function.firstRefTick < variable.initTick;
      if (!referencedEarly) continue;
      check.needed = true;
      variable.usesTdz = true;
    }
  }

  // ───────────── lookup ─────────────

  Binding _lookupName(String name) =>
      _lookup(_context, name, isSite: true) ?? Binding(BindingKind.global, -1);

  /// The `with` objects between a reference to [name] and its declaration,
  /// innermost first. Names declared inside the `with` body need none.
  List<Binding> _withBindingsFor(String name) {
    if (name.startsWith('*')) return const [];
    List<Binding>? found;
    for (
      _FuncContext? context = _context;
      context != null;
      context = context.parent
    ) {
      for (var index = context.scopes.length - 1; index >= 0; index--) {
        final scope = context.scopes[index];
        if (scope.vars.containsKey(name) && scope.withVar != name) {
          return found ?? const [];
        }
        final hidden = scope.withVar;
        if (hidden != null) {
          (found ??= []).add(_lookupName(hidden));
        }
      }
    }
    return found ?? const [];
  }

  Binding? _lookup(_FuncContext context, String name, {bool isSite = false}) {
    final local = context.find(name);
    if (local != null) {
      if (local.isHoistedFunction && local.firstRefTick < 0) {
        if (!_isInside(local)) local.firstRefTick = _tick++;
      }
      final host = local.importHost;
      if (host != null) {
        // An imported name reads the exporting module's namespace each time,
        // so it follows the exporter's later changes.
        final holder = _lookup(context, host);
        if (holder == null) return null;
        return Binding(
          holder.kind,
          holder.index,
          isConst: true,
          variable: holder.variable,
          importKey: local.importKey,
        );
      }
      return Binding(
        BindingKind.local,
        local.slot,
        isConst: local.isConst,
        variable: local,
        tdz: switch (isSite) {
          true => _sameFunctionCheck(local, context),
          false => null,
        },
      );
    }
    if (name == 'this' && !context.isArrow) {
      return _implicitVar(context, 'this');
    }
    if (name == 'arguments' && !context.isArrow && !context.isScript) {
      return _implicitVar(context, 'arguments');
    }
    final parent = context.parent;
    if (parent == null) return context.frozen?[name];
    final outer = _lookup(parent, name);
    if (outer == null) return null;
    final fromLocal = outer.kind == BindingKind.local;
    if (fromLocal) outer.variable?.captured = true;
    final index = context.addCapture(fromLocal, outer.index);
    final variable = outer.variable;
    return Binding(
      BindingKind.upvalue,
      index,
      isConst: outer.isConst,
      origin: variable ?? outer.origin,
      importKey: outer.importKey,
      tdz: switch (variable) {
        final VarInfo local when fromLocal => _closureCheck(context, local),
        _ => outer.tdz,
      },
    );
  }

  /// Whether the code being resolved is inside the function declaration that
  /// [function] names.
  bool _isInside(VarInfo function) {
    for (
      _FuncContext? context = _context;
      context != null;
      context = context.parent
    ) {
      if (identical(context.hoistedVar, function)) return true;
    }
    return false;
  }

  bool _otherCase(VarInfo variable, Object? current) =>
      variable.caseOwner != null && !identical(variable.caseOwner, current);

  /// The check for a reference from the function that declares [variable]:
  /// needed when the reference comes before the declaration ends, or when the
  /// declaration sits in a `switch` case the reference's case can skip.
  TdzCheck? _sameFunctionCheck(VarInfo variable, _FuncContext site) {
    if (!variable.isLexical) return null;
    final early =
        variable.initTick < 0 || _otherCase(variable, site.currentCase);
    if (!early) return null;
    variable.usesTdz = true;
    return TdzCheck(needed: true);
  }

  /// The check for references to [variable] from [closure], a function made
  /// inside the function that declares it. What matters is when the closure
  /// can first run. One made where it is written runs after the declaration
  /// if it is written after it. A hoisted function declaration in the scope
  /// that declares the variable exists from the scope's start, so it can run
  /// early only if something names it before the declaration ends, which is
  /// settled when the declaration is seen.
  TdzCheck? _closureCheck(_FuncContext closure, VarInfo variable) {
    if (!variable.isLexical) return null;
    final hoisted = closure.hoistedVar;
    if (hoisted == null || !identical(variable.declScope, hoisted.declScope)) {
      final early =
          variable.initTick < 0 || _otherCase(variable, closure.createdInCase);
      if (!early) return null;
      variable.usesTdz = true;
      return TdzCheck(needed: true);
    }
    if (variable.initTick >= 0) {
      final early =
          hoisted.firstRefTick >= 0 && hoisted.firstRefTick < variable.initTick;
      if (!early) return null;
      variable.usesTdz = true;
      return TdzCheck(needed: true);
    }
    final check = TdzCheck(needed: false);
    (variable.pendingTdz ??= []).add((check, hoisted));
    return check;
  }

  Binding _implicitVar(_FuncContext context, String name) {
    final scopeIndex = switch (context.scopes.length > 1 &&
        context.info.selfVar != null) {
      true => 1,
      false => 0,
    };
    final variable = context.declare(name, scopeIndex: scopeIndex);
    switch (name) {
      case 'this':
        context.info.thisVar = variable;
      default:
        context.info.argumentsVar = variable;
        context.info.usesArguments = true;
    }
    return Binding(BindingKind.local, variable.slot, variable: variable);
  }

  // ───────────── statements ─────────────

  void _block(List<Stmt> body, {bool hoistFunctions = true}) {
    _context.scopes.add(_Scope());
    _declareBlockNames(body, hoistFunctions: hoistFunctions);
    for (final statement in body) {
      if (statement is FunctionDecl) {
        statement.annexBBinding = _annexBBinding(statement.function.name);
      }
      _statement(statement);
    }
    _context.scopes.removeLast();
  }

  void _statement(Stmt statement) {
    switch (statement) {
      case ExprStmt():
        _expression(statement.expression);
      case VarDecl():
        for (final declarator in statement.declarations) {
          final init = declarator.init;
          if (init != null) {
            final target = declarator.target;
            if (target is PatIdent) _inferName(init, target.name);
            _expression(init);
          }
          _bindDeclarator(declarator.target, statement.kind);
          if (statement.kind != VarKind.varKind) {
            _markInitialized(declarator.target);
          }
        }
      case FunctionDecl():
        _function(statement.function, hoistedVar: statement.binding?.variable);
      case ClassDecl():
        _class(statement.classNode);
        final declared = statement.binding?.variable;
        if (declared != null) _initialize(declared);
      case Return():
        final argument = statement.argument;
        if (argument != null) _expression(argument);
      case If():
        _expression(statement.test);
        _statement(statement.consequent);
        final alternate = statement.alternate;
        if (alternate != null) _statement(alternate);
      case For():
        _context.scopes.add(_Scope());
        final init = statement.init;
        if (init is VarDecl && init.kind != VarKind.varKind) {
          _declareBlockNames([init], hoistFunctions: false);
        }
        if (init != null) _statement(init);
        final test = statement.test;
        if (test != null) _expression(test);
        final update = statement.update;
        if (update != null) _expression(update);
        _statement(statement.body);
        _context.scopes.removeLast();
      case ForIn():
        _expression(statement.object);
        _context.scopes.add(_Scope());
        final declaration = statement.declaration;
        switch (declaration) {
          case null:
            _resolveTarget(statement.target);
          case VarKind.varKind:
            _bindDeclarator(statement.target, declaration);
          default:
            _declarePattern(
              statement.target,
              isConst: declaration == VarKind.constKind,
            );
            _bindDeclarator(statement.target, declaration);
        }
        _statement(statement.body);
        _context.scopes.removeLast();
      case While():
        _expression(statement.test);
        _statement(statement.body);
      case DoWhile():
        _statement(statement.body);
        _expression(statement.test);
      case Throw():
        _expression(statement.argument);
      case Try():
        _statement(statement.block);
        final handler = statement.handler;
        if (handler != null) {
          _context.scopes.add(_Scope());
          final param = statement.catchParam;
          if (param != null) {
            _declarePattern(param, isConst: false);
            _bindDeclarator(param, VarKind.letKind);
          }
          _statement(handler);
          _context.scopes.removeLast();
        }
        final finalizer = statement.finalizer;
        if (finalizer != null) _statement(finalizer);
      case Switch():
        _expression(statement.discriminant);
        _context.scopes.add(_Scope());
        for (final switchCase in statement.cases) {
          _declaringCase = switchCase;
          _declareBlockNames(switchCase.body, hoistFunctions: true);
        }
        _declaringCase = null;
        for (final switchCase in statement.cases) {
          _context.currentCase = switchCase;
          final test = switchCase.test;
          if (test != null) _expression(test);
          for (final inner in switchCase.body) {
            _statement(inner);
          }
        }
        _context.currentCase = null;
        _context.scopes.removeLast();
      case Block():
        _block(statement.body);
      case Labeled():
        _statement(statement.body);
      case With():
        sawWith = true;
        _expression(statement.object);
        _context.scopes.add(_Scope()..withVar = statement.name);
        _context.declare(statement.name);
        statement.binding = _lookupName(statement.name);
        _statement(statement.body);
        _context.scopes.removeLast();
      case Break() || Continue() || Empty():
        break;
    }
  }

  /// Resolves the pattern's names after declaration, and visits defaults and
  /// computed keys.
  void _bindDeclarator(Pattern pattern, VarKind kind) {
    switch (pattern) {
      case PatIdent():
        pattern.binding ??= _lookupName(pattern.name);
      case PatDefault():
        _expression(pattern.defaultValue);
        _bindDeclarator(pattern.target, kind);
      case PatArray():
        for (final element in pattern.elements) {
          if (element != null) _bindDeclarator(element, kind);
        }
        final rest = pattern.rest;
        if (rest != null) _bindDeclarator(rest, kind);
      case PatObject():
        for (final property in pattern.properties) {
          if (property.computed) _expression(property.key);
          _bindDeclarator(property.value, kind);
        }
        final rest = pattern.rest;
        if (rest != null) _bindDeclarator(rest, kind);
      case PatExpr():
        _expression(pattern.expression);
    }
  }

  bool _isDirectEval(Call call) {
    final callee = call.callee;
    if (callee is! Ident || callee.name != 'eval' || call.optional) {
      return false;
    }
    final binding = callee.binding;
    final isGlobal = binding == null || binding.kind == BindingKind.global;
    final hasSpread = call.arguments.any(
      (argument) => argument is SpreadElement,
    );
    return isGlobal && callee.withBindings.isEmpty && !hasSpread;
  }

  /// Makes every variable visible at a direct `eval` call a captured one and
  /// records its binding, so the evaluated code can reach the cells. A
  /// variable the code may append to is read flat everywhere.
  void _exposeScopeToEval(Call call) {
    final seen = <String>{};
    for (
      _FuncContext? context = _context;
      context != null;
      context = context.parent
    ) {
      for (final scope in context.scopes) {
        seen.addAll(scope.vars.keys);
      }
      if (!context.isArrow && !context.isScript) seen.add('arguments');
    }
    seen.remove('this');
    final names = <String>[];
    final bindings = <Binding>[];
    for (final name in seen) {
      if (name.startsWith('*')) continue;
      final binding = _lookupName(name);
      if (binding.kind == BindingKind.global || binding.importKey != null) {
        continue;
      }
      binding.variable?.captured = true;
      (binding.variable ?? binding.origin)?.noTdz = true;
      _markAppendsText(binding);
      names.add(name);
      bindings.add(binding);
    }
    final thisValue = ThisExpr(call.line);
    _expression(thisValue);
    call.evalScope = EvalScopeExpr(call.line, thisValue, names, bindings);
  }

  void _markAppendsText(Binding? binding) {
    final variable = binding?.variable ?? binding?.origin;
    if (variable == null || _sealed.contains(variable)) return;
    variable.appendsText = true;
  }

  void _resolveTarget(Pattern pattern) {
    switch (pattern) {
      case PatIdent():
        final binding = _lookupName(pattern.name);
        binding.variable?.reassigned = true;
        pattern.binding = binding;
        pattern.withBindings = _withBindingsFor(pattern.name);
      case PatDefault():
        _expression(pattern.defaultValue);
        _resolveTarget(pattern.target);
      case PatArray():
        for (final element in pattern.elements) {
          if (element != null) _resolveTarget(element);
        }
        final rest = pattern.rest;
        if (rest != null) _resolveTarget(rest);
      case PatObject():
        for (final property in pattern.properties) {
          if (property.computed) _expression(property.key);
          _resolveTarget(property.value);
        }
        final rest = pattern.rest;
        if (rest != null) _resolveTarget(rest);
      case PatExpr():
        _expression(pattern.expression);
    }
  }

  // ───────────── expressions ─────────────

  void _expression(Expr expression) {
    switch (expression) {
      case NumberLit() ||
          BigIntLit() ||
          StringLit() ||
          BoolLit() ||
          NullLit() ||
          RegexLit() ||
          RestMarker() ||
          NewTargetExpr() ||
          SuperExpr():
        break;
      case TemplateLit():
        expression.expressions.forEach(_expression);
      case TaggedTemplate():
        _expression(expression.tag);
        expression.expressions.forEach(_expression);
      case Ident():
        expression.binding = _lookupName(expression.name);
        expression.withBindings = _withBindingsFor(expression.name);
        if (expression.name == 'arguments') _context.info.argumentsReads++;
      case ThisExpr():
        expression.binding = switch (_context.isArrow) {
          true => _lookupName('this'),
          false => null,
        };
      case ArrayLit():
        for (final element in expression.elements) {
          if (element != null) _expression(element);
        }
      case SpreadElement():
        _expression(expression.argument);
      case ObjectLit():
        for (final property in expression.properties) {
          if (property.computed) _expression(property.key);
          final key = property.key;
          if (!property.computed && !property.spread && key is StringLit) {
            _inferName(
              property.value,
              switch (property.kind) {
                PropertyKind.init => key.value,
                PropertyKind.getter => 'get ${key.value}',
                PropertyKind.setter => 'set ${key.value}',
              },
            );
          }
          _expression(property.value);
        }
      case FunctionExpr():
        _function(expression.function);
      case ClassExpr():
        _class(expression.classNode);
      case Unary():
        _expression(expression.argument);
      case Update():
        _expression(expression.argument);
        if (expression.argument case Ident(:final binding?)) {
          binding.variable?.reassigned = true;
        }
      case Binary():
        _expression(expression.left);
        _expression(expression.right);
      case Logical():
        _expression(expression.left);
        _expression(expression.right);
      case Assign():
        final target = expression.target;
        switch (target) {
          case Pattern():
            _resolveTarget(target);
            if (target is PatIdent && expression.operator == '=') {
              final pieces = selfAppendPieces(
                target,
                expression.value,
                allowCalls: true,
              );
              if (pieces != null && !isNumericExpr(pieces.first)) {
                _markAppendsText(target.binding);
              }
            }
          case Expr():
            _expression(target);
            if (target case Ident(:final binding?)) {
              binding.variable?.reassigned = true;
            }
            if (expression.operator == '+=' &&
                target is Ident &&
                !isNumericExpr(expression.value)) {
              _markAppendsText(target.binding);
            }
        }
        final assigned = expression.target;
        final namesValue = switch (expression.operator) {
          '=' || '||=' || '&&=' || '??=' => true,
          _ => false,
        };
        if (assigned is PatIdent && namesValue) {
          _inferName(expression.value, assigned.name);
        }
        _expression(expression.value);
      case Conditional():
        _expression(expression.test);
        _expression(expression.consequent);
        _expression(expression.alternate);
      case EvalScopeExpr():
        break;
      case Call():
        _expression(expression.callee);
        expression.arguments.forEach(_expression);
        if (_isDirectEval(expression)) _exposeScopeToEval(expression);
      case New():
        _expression(expression.callee);
        expression.arguments.forEach(_expression);
      case Member():
        if (expression case Member(
          object: Ident(name: 'arguments'),
          property: 'length',
        )) {
          _context.info.argumentsElementReads++;
        }
        _expression(expression.object);
      case Index():
        if (expression.object case Ident(name: 'arguments')) {
          _context.info.argumentsElementReads++;
        }
        _expression(expression.object);
        _expression(expression.index);
      case Sequence():
        expression.expressions.forEach(_expression);
      case Await():
        _expression(expression.argument);
      case Yield():
        final argument = expression.argument;
        if (argument != null) _expression(argument);
    }
  }

  // ───────────── functions & classes ─────────────

  void _function(FunctionNode node, {VarInfo? hoistedVar}) {
    if (node.lazy case final lazy?) {
      _lazyFunction(node, lazy, hoistedVar);
      return;
    }
    final info = FunctionInfo();
    node.info = info;
    final context =
        _FuncContext(
            _context,
            info,
            isArrow: node.isArrow,
            isScript: false,
          )
          ..hoistedVar = hoistedVar
          ..createdInCase = _context.currentCase;
    final previous = _context;
    _context = context;
    _functionBody(node, info, context);
    _context = previous;
  }

  /// Works out which outer variables a function whose body was skipped may
  /// use, so the enclosing function keeps them in cells and the closure can
  /// capture them. A name the body mentions counts, whether or not a local
  /// declaration inside it hides the outer one: that costs a cell at worst.
  void _lazyFunction(FunctionNode node, LazyBody lazy, VarInfo? hoistedVar) {
    final info = FunctionInfo();
    node.info = info;
    final context =
        _FuncContext(
            _context,
            info,
            isArrow: node.isArrow,
            isScript: false,
          )
          ..hoistedVar = hoistedVar
          ..createdInCase = _context.currentCase;
    final names = <String>[];
    final bindings = <Binding>[];
    void capture(String name) {
      final binding = _lookup(context, name);
      if (binding == null || binding.kind != BindingKind.upvalue) return;
      names.add(name);
      bindings.add(binding);
    }

    for (final name in lazy.names ?? const <String>[]) {
      switch (name) {
        case 'this' || 'arguments':
          if (node.isArrow) capture(name);
        case 'import':
          capture('*dynamicImport');
          capture('*meta');
          capture('*import');
        default:
          capture(name);
      }
    }
    // The enclosing code is compiled before this body ever runs, so a
    // variable it may append to has to be marked now.
    for (final target in lazy.appendTargets ?? const <String>[]) {
      final index = names.indexOf(target);
      if (index >= 0) _markAppendsText(bindings[index]);
    }
    lazy
      ..names = null
      ..appendTargets = null
      ..captureNames = names
      ..captureBindings = bindings;
  }

  /// Resolves a function that was skipped at parse time, once its body has
  /// been parsed. Outer names come from the bindings fixed earlier.
  void resolveLazy(FunctionNode node) {
    final lazy = node.lazy;
    final info = node.info;
    if (lazy == null || info == null) {
      throw StateError('function ${node.name} was not skipped');
    }
    final frozen = <String, Binding>{};
    for (var index = 0; index < lazy.captureNames.length; index++) {
      final binding = lazy.captureBindings[index];
      frozen[lazy.captureNames[index]] = binding;
      final origin = binding.variable ?? binding.origin;
      if (origin != null) _sealed.add(origin);
    }
    final context = _FuncContext(
      null,
      info,
      isArrow: node.isArrow,
      isScript: false,
    )..frozen = frozen;
    _context = context;
    _functionBody(node, info, context);
  }

  /// Variables of enclosing functions, whose code is already compiled, so a
  /// later function cannot change how they are read.
  final Set<VarInfo> _sealed = Set.identity();

  void _functionBody(
    FunctionNode node,
    FunctionInfo info,
    _FuncContext context,
  ) {
    final isExpressionWithName =
        node.name.isNotEmpty &&
        node.kind == FunctionKind.normal &&
        !node.isDeclaration;
    context.scopes.add(_Scope());
    if (isExpressionWithName) {
      context.scopes.add(_Scope());
      context.functionScope = 1;
    }
    for (final param in node.params) {
      _declareParam(param, info);
    }
    if (isExpressionWithName) {
      info.selfVar = context.declare(node.name, scopeIndex: 0);
    }
    for (final param in node.params) {
      final target = switch (param) {
        PatDefault() => param.target,
        _ => param,
      };
      if (target is! PatIdent) _declarePattern(target, isConst: false);
    }
    for (final param in node.params) {
      _bindParamDefaults(param);
    }
    for (final alias in node.importAliases ?? const <ImportAlias>[]) {
      final variable = context.declare(alias.local, isConst: true);
      variable
        ..importHost = alias.host
        ..importKey = alias.key;
    }
    _hoistVars(node.body);
    _declareBlockNames(node.body, hoistFunctions: true);
    for (final statement in node.body) {
      _statement(statement);
    }
    final expression = node.expressionBody;
    if (expression != null) _expression(expression);
  }

  void _declareParam(Pattern param, FunctionInfo info) {
    final target = switch (param) {
      PatDefault() => param.target,
      _ => param,
    };
    if (target is PatIdent) {
      final variable = _context.declare(
        target.name,
        scopeIndex: _context.functionScope,
      );
      target.binding = Binding(
        BindingKind.local,
        variable.slot,
        variable: variable,
      );
      info.addParam(variable);
      return;
    }
    final scratch = _context.declare(
      '\u0000param${info.paramVars.length}',
      scopeIndex: _context.functionScope,
    );
    info.addParam(scratch);
  }

  void _bindParamDefaults(Pattern param) {
    switch (param) {
      case PatDefault():
        if (param.defaultValue is! RestMarker) {
          final target = param.target;
          if (target is PatIdent) _inferName(param.defaultValue, target.name);
          _expression(param.defaultValue);
        }
        _bindDeclarator(param.target, VarKind.letKind);
      default:
        _bindDeclarator(param, VarKind.letKind);
    }
  }

  void _class(ClassNode node) {
    _ensureConstructor(node);
    final superClass = node.superClass;
    if (superClass != null) _expression(superClass);
    _context.scopes.add(_Scope());
    if (node.name.isNotEmpty && !_context.atGlobalScope) {
      node.selfVar = _context.declare(node.name);
    }
    for (final member in node.members) {
      if (member.computed) _expression(member.key);
      final function = member.function;
      if (function != null) {
        // The class constructor is the class, so it carries the class name.
        if (member.kind == MemberKind.constructor && node.name.isNotEmpty) {
          function.name = node.name;
        }
        if (member.kind == MemberKind.constructor && node.name.isEmpty) {
          function.inferredName = node.inferredName;
        }
        if (member.kind == MemberKind.constructor) {
          // `toString` of a class shows the whole class, not its constructor.
          function.sourceStart = node.sourceStart;
          function.sourceEnd = node.sourceEnd;
        }
        _function(function);
      }
      final value = member.value;
      if (value != null) {
        final key = member.key;
        if (!member.computed && key is StringLit) _inferName(value, key.value);
        _fieldInitializer(value);
      }
    }
    _context.scopes.removeLast();
  }

  /// Gives an anonymous function or class the [name] of the binding or
  /// property it is assigned to.
  void _inferName(Expr value, String name) {
    switch (value) {
      case FunctionExpr(:final function) when function.name.isEmpty:
        function.inferredName = name;
      case ClassExpr(:final classNode) when classNode.name.isEmpty:
        classNode.inferredName = name;
      default:
        break;
    }
  }

  /// Adds the implicit constructor a class without one has.
  void _ensureConstructor(ClassNode node) {
    final has = node.members.any(
      (member) => member.kind == MemberKind.constructor,
    );
    if (has) return;
    final line = node.line;
    final derived = node.superClass != null;
    final params = <Pattern>[];
    final body = <Stmt>[];
    if (derived) {
      params.add(PatDefault(line, PatIdent(line, 'args'), RestMarker(line)));
      body.add(
        ExprStmt(
          line,
          Call(line, SuperExpr(line), [
            SpreadElement(line, Ident(line, 'args')),
          ]),
        ),
      );
    }
    final function = FunctionNode(
      name: node.name,
      params: params,
      body: body,
      kind: FunctionKind.constructor,
      line: line,
      isStrict: true,
    );
    node.members.insert(
      0,
      ClassMember(
        key: StringLit(line, 'constructor'),
        computed: false,
        isStatic: false,
        kind: MemberKind.constructor,
        function: function,
      ),
    );
  }

  void _fieldInitializer(Expr value) {
    final info = FunctionInfo();
    final context = _FuncContext(
      _context,
      info,
      isArrow: false,
      isScript: false,
    );
    final previous = _context;
    _context = context;
    context.scopes.add(_Scope());
    _expression(value);
    fieldInfos[value] = info;
    _context = previous;
  }

  /// Info for class field initializer expressions, which compile as methods.
  final Map<Expr, FunctionInfo> fieldInfos = {};
}
