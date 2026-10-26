import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/append_pattern.dart';
import 'package:fluffy_js/src/compiler/function_builder.dart';
import 'package:fluffy_js/src/compiler/lazy_function.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/src/compiler/resolver.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';
import 'package:fluffy_js/src/vm/function_template.dart';

/// Compiles resolved ASTs into [FunctionTemplate]s.
final class Compiler {
  Compiler(this._source);

  final String _source;
  final Resolver _resolver = Resolver();
  late FunctionBuilder _b;

  /// Code of every function being compiled, one after the other.
  final CodeBuffer _code = CodeBuffer.shared..reset();

  /// Compiles [program] as a script function. With [completion] the script
  /// returns the value of its last expression statement, as `eval` does.
  /// [outer] lists the caller's variables a direct `eval` script can use.
  FunctionTemplate compileProgram(
    Program program, {
    bool completion = false,
    List<String> outer = const [],
  }) {
    _resolver.resolveProgram(program, outer: outer);
    final info = program.info;
    if (info == null) throw StateError('unresolved program');
    _b = FunctionBuilder(
      info,
      FunctionKindCode.script,
      'script',
      _code,
      strict: program.isStrict,
    );
    for (final name in info.globalVars) {
      _b.emitMisc1(MiscOp.declareGlobal, _b.constant(name), 0);
    }
    _prologue(info, hoistedBody: program.body, node: null);
    _hoistFunctions(program.body);
    if (completion) _b.completion = _b.newTemp();
    for (final statement in program.body) {
      _statement(statement);
    }
    final kept = _b.completion;
    if (kept == null) {
      _b.emit0(Op.loadUndef, 1);
    } else {
      _b.emit1(Op.loadLocal, kept, 1);
    }
    _b.emitReturn();
    return _finish(
      name: 'script',
      kind: FunctionKindCode.script,
      paramCount: 0,
      restIndex: -1,
      isAsync: false,
      isGenerator: false,
      sourceStart: 0,
      sourceEnd: 0,
    );
  }

  FunctionTemplate _finish({
    required String name,
    required FunctionKindCode kind,
    required int paramCount,
    int? length,
    required int restIndex,
    required bool isAsync,
    required bool isGenerator,
    required int sourceStart,
    required int sourceEnd,
  }) {
    final builder = _b;
    return FunctionTemplate(
      name: name,
      code: builder.takeCode(),
      constants: List.unmodifiable(builder.constants),
      functions: List.unmodifiable(builder.functions),
      paramCount: paramCount,
      length: length,
      localCount: builder.localCount,
      maxStack: builder.maxDepth + 8,
      captures: Int32List.fromList(builder.info.captures),
      kind: kind,
      isAsync: isAsync,
      isGenerator: isGenerator,
      usesArguments: builder.info.usesArguments,
      restIndex: restIndex,
      lines: builder.lineTable(),
      strict: builder.strict,
      sourceBase: _source,
      sourceStart: sourceStart,
      sourceEnd: sourceEnd,
      siteCount: builder.sites,
    );
  }

  // ───────────── functions ─────────────

  int _compileFunction(FunctionNode node, {FunctionKindCode? overrideKind}) {
    final info = node.info;
    if (info == null) throw StateError('unresolved function ${node.name}');
    final kind = overrideKind ?? _kindOf(node);
    final name = switch (node.name.isEmpty) {
      true => node.inferredName,
      false => node.name,
    };
    final FunctionTemplate template;
    if (node.lazy case final lazy?) {
      template = _pendingTemplate(node, lazy, info, kind, name);
    } else {
      final outer = _b;
      template = _emitFunction(node, info, kind, name);
      _b = outer;
    }
    _b.functions.add(template);
    return _b.functions.length - 1;
  }

  /// A template for a function whose body was skipped by the parser; it is
  /// parsed, resolved and compiled when the function is first called.
  FunctionTemplate _pendingTemplate(
    FunctionNode node,
    LazyBody lazy,
    FunctionInfo info,
    FunctionKindCode kind,
    String name,
  ) {
    var paramCount = node.params.length;
    if (node.params.isNotEmpty && isRestParameter(node.params.last)) {
      paramCount--;
    }
    return FunctionTemplate.pending(
      name: name,
      paramCount: paramCount,
      length: node.params.takeWhile((param) => param is! PatDefault).length,
      captures: Int32List.fromList(info.captures),
      kind: kind,
      isAsync: node.isAsync,
      isGenerator: node.isGenerator,
      strict: node.isStrict,
      sourceBase: _source,
      sourceStart: node.sourceStart,
      sourceEnd: node.sourceEnd,
      pending: LazyFunction(node, kind, name),
    );
  }

  /// Compiles the function whose body [node] now holds, for a template that
  /// waited for its first call.
  void compileLazy(
    FunctionNode node,
    FunctionKindCode kind,
    String name,
    FunctionTemplate template,
  ) {
    _resolver.resolveLazy(node);
    final info = node.info;
    if (info == null) throw StateError('unresolved function ${node.name}');
    template.adopt(_emitFunction(node, info, kind, name));
  }

  /// Emits the code of [node] into a fresh builder, which stays current.
  FunctionTemplate _emitFunction(
    FunctionNode node,
    FunctionInfo info,
    FunctionKindCode kind,
    String name,
  ) {
    _b = FunctionBuilder(info, kind, name, _code, strict: node.isStrict);
    var restIndex = -1;
    var paramCount = node.params.length;
    final length = node.params
        .takeWhile((param) => param is! PatDefault)
        .length;
    if (node.params.isNotEmpty && isRestParameter(node.params.last)) {
      paramCount--;
      restIndex = info.paramVars[paramCount].slot;
    }
    _prologue(info, hoistedBody: node.body, node: node);
    final expression = node.expressionBody;
    if (expression != null) {
      _b.markLine(node.line);
      _expression(expression);
      _b.emitReturn();
    } else {
      _enterLexicalScope(node.body);
      _hoistFunctions(node.body);
      for (final statement in node.body) {
        _statement(statement);
      }
      _b.emit0(Op.loadUndef, 1);
      _b.emitReturn();
    }
    return _finish(
      name: name,
      kind: kind,
      paramCount: paramCount,
      length: length,
      restIndex: restIndex,
      isAsync: node.isAsync,
      isGenerator: node.isGenerator,
      sourceStart: node.sourceStart,
      sourceEnd: node.sourceEnd,
    );
  }

  FunctionKindCode _kindOf(FunctionNode node) => switch (node.kind) {
    FunctionKind.normal => FunctionKindCode.normal,
    FunctionKind.arrow => FunctionKindCode.arrow,
    FunctionKind.method => FunctionKindCode.method,
    FunctionKind.getter => FunctionKindCode.getter,
    FunctionKind.setter => FunctionKindCode.setter,
    FunctionKind.constructor => FunctionKindCode.constructor,
  };

  void _prologue(
    FunctionInfo info, {
    required List<Stmt> hoistedBody,
    required FunctionNode? node,
  }) {
    final thisVar = info.thisVar;
    if (thisVar != null) {
      _b.emit1(Op.initThis, thisVar.slot, 0);
      if (thisVar.captured) _b.emit1(Op.wrapCell, thisVar.slot, 0);
    }
    final argumentsVar = info.argumentsVar;
    if (argumentsVar != null) {
      // Code that only reads `arguments.length` and `arguments[i]`, as
      // compiled rest parameters do, reads the call's argument list; the
      // object is made the first time anything else touches it, such as an
      // assignment to an element. A function that hands the object on, as
      // `f.apply(this, arguments)` does, makes it at entry as before.
      final lazy =
          !argumentsVar.captured &&
          !argumentsVar.reassigned &&
          info.argumentsReads == info.argumentsElementReads;
      if (lazy) {
        _b.lazyArguments = argumentsVar;
      } else {
        _b.emit1(Op.initArguments, argumentsVar.slot, 0);
        if (argumentsVar.captured) {
          _b.emit1(Op.wrapCell, argumentsVar.slot, 0);
        }
      }
    }
    final selfVar = info.selfVar;
    if (selfVar != null) {
      _b.emit0(Op.loadCallee, 1);
      _storeVar(selfVar, isInit: true);
    }
    if (node != null) _parameterSetup(node, info);
    for (final variable in info.hoisted) {
      if (!variable.captured) continue;
      _b.emit0(Op.loadUndef, 1);
      _b.emit1(Op.initCell, variable.slot, -1);
    }
  }

  void _parameterSetup(FunctionNode node, FunctionInfo info) {
    for (final variable in info.paramVars) {
      if (variable.captured) _b.emit1(Op.wrapCell, variable.slot, 0);
    }
    for (var index = 0; index < node.params.length; index++) {
      final param = node.params[index];
      final variable = info.paramVars[index];
      if (isRestParameter(param)) {
        _destructureParameter(param as PatDefault, variable, skipDefault: true);
        continue;
      }
      _destructureParameter(param, variable);
    }
  }

  void _destructureParameter(
    Pattern param,
    VarInfo variable, {
    bool skipDefault = false,
  }) {
    var target = param;
    if (param is PatDefault) {
      target = param.target;
      if (!skipDefault) {
        _loadVar(variable);
        final done = _b.jump(Op.jumpIfNotUndefinedKeep, 0);
        _b.emit0(Op.pop, -1);
        _expression(param.defaultValue);
        _b.patchHere(done);
        _storeVar(variable, isInit: false);
      }
    }
    if (target is PatIdent) return;
    _loadVar(variable);
    _assignPattern(target, declare: true);
  }

  void _hoistFunctions(List<Stmt> body) {
    for (final statement in body) {
      if (statement is! FunctionDecl) continue;
      final index = _compileFunction(statement.function);
      _b.emit1(Op.closure, index, 1);
      final binding = statement.binding;
      if (binding != null) {
        _storeBinding(binding, statement.function.name, isInit: true);
      }
    }
  }

  // ───────────── variables ─────────────

  void _loadVar(VarInfo variable) {
    switch ((variable.captured, variable.appendsText)) {
      case (true, true):
        _b.emit2(Op.loadSpecial, SpecialLoad.flatCell, variable.slot, 1);
      case (true, false):
        _b.emit1(Op.loadCell, variable.slot, 1);
      case (false, true):
        _b.emit1(Op.loadLocalFlat, variable.slot, 1);
      case (false, false):
        _b.emit1(Op.loadLocal, variable.slot, 1);
    }
  }

  void _storeVar(VarInfo variable, {required bool isInit}) {
    if (variable.captured) {
      _b.emit1(isInit ? Op.initCell : Op.storeCell, variable.slot, -1);
      return;
    }
    _b.emit1(Op.storeLocal, variable.slot, -1);
  }

  void _loadBinding(Binding binding, String name) {
    if (binding.needsTdzCheck && binding.kind != BindingKind.global) {
      _b.emit2(
        Op.loadSpecial,
        _checkedKind(SpecialLoad.checkedBase, binding, name),
        binding.index,
        1,
      );
      return;
    }
    if (_lazyArgumentsOf(binding) case final variable?) {
      _b.emitMisc1(MiscOp.argumentsObject, variable.slot, 1);
      return;
    }
    switch (binding.kind) {
      case BindingKind.local:
        switch ((binding.isCell, binding.appendsText)) {
          case (true, true):
            _b.emit2(Op.loadSpecial, SpecialLoad.flatCell, binding.index, 1);
          case (true, false):
            _b.emit1(Op.loadCell, binding.index, 1);
          case (false, true):
            _b.emit1(Op.loadLocalFlat, binding.index, 1);
          case (false, false):
            _b.emit1(Op.loadLocal, binding.index, 1);
        }
      case BindingKind.upvalue:
        switch (binding.appendsText) {
          case true:
            _b.emit2(Op.loadSpecial, SpecialLoad.flatUpval, binding.index, 1);
          case false:
            _b.emit1(Op.loadUpval, binding.index, 1);
        }
      case BindingKind.global:
        _b.emit1(Op.loadGlobal, _b.constant(name), 1);
    }
    final key = binding.importKey;
    if (key != null && key != '*') {
      _b.emitSite(Op.getProp, key, 0);
    }
  }

  /// The kind operand of a read or store that checks for an uninitialized
  /// variable: it carries the name and where the variable lives.
  int _checkedKind(int base, Binding binding, String name) {
    final where = switch (binding.kind) {
      BindingKind.upvalue => SpecialLoad.whereUpval,
      _ when binding.isCell => SpecialLoad.whereCell,
      _ => SpecialLoad.whereLocal,
    };
    return base + (_b.constant(name) << 2) + where;
  }

  /// Whether [binding] names a variable whose scope starts it out
  /// uninitialized, so its cell has to be filled, not replaced, on init.
  bool _startsUninitialized(Binding binding) {
    final variable = binding.variable;
    return variable != null && variable.usesTdz && !variable.noTdz;
  }

  /// Pops the top of the stack into [binding].
  void _storeBinding(Binding binding, String name, {required bool isInit}) {
    if (binding.isConst && !isInit) {
      _b.emitMisc1(MiscOp.throwConstAssign, _b.constant(name), 0);
      _b.emit0(Op.pop, -1);
      return;
    }
    if (!isInit &&
        binding.needsTdzCheck &&
        binding.kind != BindingKind.global) {
      _b.emit2(
        Op.storeSpecial,
        _checkedKind(SpecialStore.checkedBase, binding, name),
        binding.index,
        -1,
      );
      return;
    }
    switch (binding.kind) {
      case BindingKind.local:
        if (binding.isCell) {
          final fills = isInit && !_startsUninitialized(binding);
          _b.emit1(fills ? Op.initCell : Op.storeCell, binding.index, -1);
          return;
        }
        _b.emit1(Op.storeLocal, binding.index, -1);
      case BindingKind.upvalue:
        _b.emit1(Op.storeUpval, binding.index, -1);
      case BindingKind.global:
        if (_b.strict && !isInit) {
          _b.emit2(
            Op.storeSpecial,
            SpecialStore.strictGlobal,
            _b.constant(name),
            -1,
          );
          return;
        }
        _b.emit1(
          isInit ? Op.defineGlobal : Op.storeGlobal,
          _b.constant(name),
          -1,
        );
    }
  }

  // ───────────── statements ─────────────

  void _statement(Stmt statement) {
    _b.markLine(statement.line);
    switch (statement) {
      case ExprStmt():
        final kept = _b.completion;
        if (kept == null) {
          _discard(statement.expression);
        } else {
          _expression(statement.expression);
          _b.emit1(Op.storeLocal, kept, -1);
        }
      case VarDecl():
        _varDecl(statement);
      case FunctionDecl():
        final outer = statement.annexBBinding;
        final inner = statement.binding;
        if (outer != null && inner != null) {
          _loadBinding(inner, statement.function.name);
          _storeBinding(outer, statement.function.name, isInit: false);
        }
      case ClassDecl():
        _class(statement.classNode);
        final binding = statement.binding;
        if (binding != null) {
          _storeBinding(binding, statement.classNode.name, isInit: true);
        }
      case Return():
        _return(statement);
      case If():
        _if(statement);
      case For():
        _for(statement, const []);
      case ForIn():
        _forIn(statement, const []);
      case While():
        _while(statement, const []);
      case DoWhile():
        _doWhile(statement, const []);
      case Break():
        _breakContinue(statement.label, isBreak: true);
      case Continue():
        _breakContinue(statement.label, isBreak: false);
      case Throw():
        _expression(statement.argument);
        _b.emit0(Op.throwOp, -1);
      case Try():
        _try(statement);
      case Switch():
        _switch(statement, const []);
      case Block():
        _blockStatement(statement.body);
      case Labeled():
        _labeled(statement);
      case With():
        final holder = statement.binding;
        if (holder == null) throw StateError('with without a variable');
        _expression(statement.object);
        _storeBinding(holder, statement.name, isInit: true);
        _statement(statement.body);
      case Empty():
        break;
    }
  }

  // ───────────── with ─────────────

  /// The expression that stands for [expression] when a name in it must be
  /// looked up in `with` objects first, or `null` when none is involved.
  Expr? _withRewrite(Expr expression) {
    if (!_resolver.sawWith) return null;
    switch (expression) {
      case Ident() when expression.withBindings.isNotEmpty:
        final name = expression.name;
        final line = expression.line;
        return _withChain(
          line,
          expression.withBindings,
          name,
          whenFound: (holder) => Member(line, holder, name),
          otherwise: _plain(expression),
        );
      case Call(callee: final Ident callee) when callee.withBindings.isNotEmpty:
        final line = expression.line;
        return _withChain(
          line,
          callee.withBindings,
          callee.name,
          whenFound: (holder) => Call(
            line,
            Member(line, holder, callee.name),
            expression.arguments,
            optional: expression.optional,
          ),
          otherwise: Call(
            line,
            _plain(callee),
            expression.arguments,
            optional: expression.optional,
          ),
        );
      case Unary(operator: 'typeof', argument: final Ident argument)
          when argument.withBindings.isNotEmpty:
        final line = expression.line;
        return _withChain(
          line,
          argument.withBindings,
          argument.name,
          whenFound: (holder) =>
              Unary(line, 'typeof', Member(line, holder, argument.name)),
          otherwise: Unary(line, 'typeof', _plain(argument)),
        );
      case Update(argument: final Ident argument)
          when argument.withBindings.isNotEmpty:
        final line = expression.line;
        return _withChain(
          line,
          argument.withBindings,
          argument.name,
          whenFound: (holder) => Update(
            line,
            expression.operator,
            expression.prefix,
            Member(line, holder, argument.name),
          ),
          otherwise: Update(
            line,
            expression.operator,
            expression.prefix,
            _plain(argument),
          ),
        );
      case Assign(target: final PatIdent target)
          when target.withBindings.isNotEmpty:
        final line = expression.line;
        return _withChain(
          line,
          target.withBindings,
          target.name,
          whenFound: (holder) => Assign(
            line,
            expression.operator,
            PatExpr(line, Member(line, holder, target.name)),
            expression.value,
          ),
          otherwise: Assign(
            line,
            expression.operator,
            PatIdent(line, target.name)..binding = target.binding,
            expression.value,
          ),
        );
      case Assign(target: final Ident target)
          when target.withBindings.isNotEmpty:
        final line = expression.line;
        return _withChain(
          line,
          target.withBindings,
          target.name,
          whenFound: (holder) => Assign(
            line,
            expression.operator,
            Member(line, holder, target.name),
            expression.value,
          ),
          otherwise: Assign(
            line,
            expression.operator,
            _plain(target),
            expression.value,
          ),
        );
      default:
        return null;
    }
  }

  Ident _plain(Ident ident) =>
      Ident(ident.line, ident.name)..binding = ident.binding;

  /// `"name" in a ? whenFound(a) : "name" in b ? whenFound(b) : otherwise`
  /// over the `with` objects, innermost first.
  Expr _withChain(
    int line,
    List<Binding> bindings,
    String name, {
    required Expr Function(Ident holder) whenFound,
    required Expr otherwise,
  }) {
    var result = otherwise;
    for (final binding in bindings.reversed) {
      final holder = Ident(line, '*with')..binding = binding;
      result = Conditional(
        line,
        Binary(line, 'in', StringLit(line, name), holder),
        whenFound(Ident(line, '*with')..binding = binding),
        result,
      );
    }
    return result;
  }

  /// A closure made before a later `let` or `const` of its block runs (a
  /// hoisted function, or `let f = () => later, later = 1`) captures that
  /// variable's cell early. When a loop runs the block again the variables
  /// need fresh cells, or the closures made this time would capture last
  /// time's.
  void _resetBlockCells(List<Stmt> body) {
    final slots = <int>{};
    void collect(Pattern? pattern) {
      switch (pattern) {
        case PatIdent():
          final variable = pattern.binding?.variable;
          if (pattern.binding?.kind == BindingKind.local &&
              variable != null &&
              variable.captured) {
            slots.add(variable.slot);
          }
        case PatDefault():
          collect(pattern.target);
        case PatArray():
          pattern.elements.forEach(collect);
          collect(pattern.rest);
        case PatObject():
          for (final property in pattern.properties) {
            collect(property.value);
          }
          collect(pattern.rest);
        default:
          break;
      }
    }

    for (final statement in body) {
      switch (statement) {
        case VarDecl() when statement.kind != VarKind.varKind:
          for (final declarator in statement.declarations) {
            collect(declarator.target);
          }
        case ClassDecl():
          final variable = statement.binding?.variable;
          if (statement.binding?.kind == BindingKind.local &&
              variable != null &&
              variable.captured) {
            slots.add(variable.slot);
          }
        default:
          break;
      }
    }
    for (final slot in slots) {
      _b.emit1(Op.resetCell, slot, 0);
    }
  }

  /// Starts the `let`, `const` and class variables of a scope as
  /// uninitialized, for those some reference has to check.
  void _enterLexicalScope(List<Stmt> body) {
    void start(Binding? binding) {
      if (binding == null || binding.kind != BindingKind.local) return;
      final variable = binding.variable;
      if (variable == null || !_startsUninitialized(binding)) return;
      _b.emit2(Op.loadSpecial, SpecialLoad.uninitialized, 0, 1);
      _b.emit1(
        switch (variable.captured) {
          true => Op.initCell,
          false => Op.storeLocal,
        },
        variable.slot,
        -1,
      );
    }

    void walk(Pattern? pattern) {
      switch (pattern) {
        case PatIdent():
          start(pattern.binding);
        case PatDefault():
          walk(pattern.target);
        case PatArray():
          pattern.elements.forEach(walk);
          walk(pattern.rest);
        case PatObject():
          for (final property in pattern.properties) {
            walk(property.value);
          }
          walk(pattern.rest);
        default:
          break;
      }
    }

    for (final statement in body) {
      switch (statement) {
        case VarDecl() when statement.kind != VarKind.varKind:
          for (final declarator in statement.declarations) {
            walk(declarator.target);
          }
        case ClassDecl():
          start(statement.binding);
        default:
          break;
      }
    }
  }

  void _blockStatement(List<Stmt> body) {
    _resetBlockCells(body);
    _enterLexicalScope(body);
    _hoistFunctions(body);
    for (final statement in body) {
      _statement(statement);
    }
  }

  void _labeled(Labeled statement) {
    final labels = <String>[statement.label];
    var inner = statement.body;
    while (inner is Labeled) {
      labels.add(inner.label);
      inner = inner.body;
    }
    switch (inner) {
      case For():
        _for(inner, labels);
      case ForIn():
        _forIn(inner, labels);
      case While():
        _while(inner, labels);
      case DoWhile():
        _doWhile(inner, labels);
      case Switch():
        _switch(inner, labels);
      default:
        final loop = LoopScope(labels, _b.tries.length, false)
          ..isLabeledBlock = true;
        _b.loops.add(loop);
        _statement(inner);
        _b.loops.removeLast();
        for (final jump in loop.breakJumps) {
          _b.patchHere(jump);
        }
    }
  }

  void _varDecl(VarDecl statement) {
    for (final declarator in statement.declarations) {
      final init = declarator.init;
      final isVar = statement.kind == VarKind.varKind;
      final target = declarator.target;
      if (init == null && isVar) continue;
      if (init == null) {
        _b.emit0(Op.loadUndef, 1);
      } else {
        _expression(init);
      }
      _assignPattern(target, declare: !isVar);
    }
  }

  void _return(Return statement) {
    final argument = statement.argument;
    if (argument == null) {
      _b.emit0(Op.loadUndef, 1);
    } else {
      _expression(argument);
    }
    final hasFinalizer = _b.tries.any(
      (entry) => entry.finalizer != null || entry.hasHandler,
    );
    final closesIterator = _b.loops.any((loop) => loop.closesIterator);
    if (!hasFinalizer && !closesIterator) {
      _b.emitReturn();
      return;
    }
    final temp = _b.newTemp();
    _b.emit1(Op.storeLocal, temp, -1);
    _leaveInnerLoops(null);
    _b.emit1(Op.loadLocal, temp, 1);
    _b.emitReturn();
  }

  /// Leaves every try block above [depth], running finalizers on the way out.
  void _unwindTries(int depth, {int? from}) {
    final saved = List<TryScope>.of(_b.tries);
    for (var index = (from ?? saved.length) - 1; index >= depth; index--) {
      final entry = saved[index];
      if (entry.hasHandler) _b.emit0(Op.tryEnd, 0);
      _b.tries.length = index;
      final finalizer = entry.finalizer;
      if (finalizer != null) _blockStatement(finalizer.body);
    }
    _b.tries
      ..clear()
      ..addAll(saved);
  }

  void _if(If statement) {
    final elseJumps = _branch(statement.test, whenTrue: false);
    _statement(statement.consequent);
    final alternate = statement.alternate;
    if (alternate == null) {
      elseJumps.forEach(_b.patchHere);
      return;
    }
    final endJump = _b.jump(Op.jump, 0);
    elseJumps.forEach(_b.patchHere);
    _statement(alternate);
    _b.patchHere(endJump);
  }

  /// Emits [test] so that it jumps when its truth is [whenTrue] and falls
  /// through otherwise, and returns the jumps for the caller to point. `!`,
  /// `&&` and `||` are branches themselves, so a condition never builds the
  /// boolean it only tests.
  List<int> _branch(Expr test, {required bool whenTrue}) {
    switch (test) {
      case Unary(operator: '!', :final argument):
        return _branch(argument, whenTrue: !whenTrue);
      case Logical(operator: '&&' || '||', :final left, :final right):
        final isAnd = test.operator == '&&';
        // The whole is decided by `left` alone when it is false for `&&`
        // and true for `||`; the jumps that stand for that go straight to
        // the target when the caller wants that outcome, and past `right`
        // otherwise.
        final decidedTarget = whenTrue != isAnd;
        if (decidedTarget) {
          return [
            ..._branch(left, whenTrue: whenTrue),
            ..._branch(right, whenTrue: whenTrue),
          ];
        }
        final skips = _branch(left, whenTrue: !whenTrue);
        final jumps = _branch(right, whenTrue: whenTrue);
        skips.forEach(_b.patchHere);
        return jumps;
      default:
        _expression(test);
        return [
          _b.jump(
            switch (whenTrue) {
              true => Op.jumpIfTrue,
              false => Op.jumpIfFalse,
            },
            -1,
          ),
        ];
    }
  }

  LoopScope _enterLoop(List<String> labels, {bool isLoop = true}) {
    final loop = LoopScope(labels, _b.tries.length, isLoop);
    _b.loops.add(loop);
    return loop;
  }

  /// A loop tests its condition at the bottom, so each pass ends in one
  /// conditional jump back; entering it jumps to that test first.
  void _while(While statement, List<String> labels) {
    final loop = _enterLoop(labels);
    final endless = switch (statement.test) {
      BoolLit(value: true) => true,
      _ => false,
    };
    final toTest = switch (endless) {
      true => null,
      false => _b.jump(Op.jump, 0),
    };
    final body = _b.label();
    _statement(statement.body);
    for (final jump in loop.continueJumps) {
      _b.patchHere(jump);
    }
    if (toTest == null) {
      _b.emit1(Op.jumpBack, body, 0);
    } else {
      _b.patchHere(toTest);
      for (final jump in _branch(statement.test, whenTrue: true)) {
        _b.putAt(jump, body);
      }
    }
    _exitLoop(loop);
  }

  void _doWhile(DoWhile statement, List<String> labels) {
    final loop = _enterLoop(labels);
    final start = _b.label();
    _statement(statement.body);
    for (final jump in loop.continueJumps) {
      _b.patchHere(jump);
    }
    for (final jump in _branch(statement.test, whenTrue: true)) {
      _b.putAt(jump, start);
    }
    _exitLoop(loop);
  }

  void _for(For statement, List<String> labels) {
    final init = statement.init;
    final perIteration = <VarInfo>[];
    if (init != null) {
      _statement(init);
      if (init is VarDecl && init.kind != VarKind.varKind) {
        for (final declarator in init.declarations) {
          _collectCapturedLets(declarator.target, perIteration);
        }
      }
    }
    final loop = _enterLoop(labels);
    final test = switch (statement.test) {
      BoolLit(value: true) => null,
      final other => other,
    };
    final toTest = switch (test) {
      null => null,
      _ => _b.jump(Op.jump, 0),
    };
    final body = _b.label();
    _statement(statement.body);
    for (final jump in loop.continueJumps) {
      _b.patchHere(jump);
    }
    for (final variable in perIteration) {
      _b.emit1(Op.freshCell, variable.slot, 0);
    }
    final update = statement.update;
    if (update != null) _discard(update);
    if (test != null && toTest != null) {
      _b.patchHere(toTest);
      for (final jump in _branch(test, whenTrue: true)) {
        _b.putAt(jump, body);
      }
    } else {
      _b.emit1(Op.jumpBack, body, 0);
    }
    _exitLoop(loop);
  }

  void _collectCapturedLets(Pattern pattern, List<VarInfo> out) {
    switch (pattern) {
      case PatIdent():
        final variable = pattern.binding?.variable;
        if (variable != null && variable.captured) out.add(variable);
      case PatDefault():
        _collectCapturedLets(pattern.target, out);
      case PatArray():
        for (final element in pattern.elements) {
          if (element != null) _collectCapturedLets(element, out);
        }
        final rest = pattern.rest;
        if (rest != null) _collectCapturedLets(rest, out);
      case PatObject():
        for (final property in pattern.properties) {
          _collectCapturedLets(property.value, out);
        }
        final rest = pattern.rest;
        if (rest != null) _collectCapturedLets(rest, out);
      case PatExpr():
        break;
    }
  }

  void _exitLoop(LoopScope loop) {
    _b.loops.removeLast();
    for (final jump in loop.breakJumps) {
      _b.patchHere(jump);
    }
  }

  void _forIn(ForIn statement, List<String> labels) {
    _expression(statement.object);
    _b.emit0(statement.isOf ? Op.forOfInit : Op.forInInit, 0);
    final loop = _enterLoop(labels);
    loop.keptValues = 1;
    loop.closesIterator = statement.isOf;
    final start = _b.label();
    final exit = _b.jump(statement.isOf ? Op.forOfNext : Op.forInNext, 1);
    final isVar = statement.declaration == VarKind.varKind;
    final declare = statement.declaration != null && !isVar;
    _assignPattern(statement.target, declare: declare);
    _statement(statement.body);
    for (final jump in loop.continueJumps) {
      _b.putAt(jump, start);
    }
    _b.emit1(Op.jumpBack, start, 0);
    _b.patchHere(exit);
    _b.depth -= 1;
    _b.loops.removeLast();
    if (statement.isOf && loop.breakJumps.isNotEmpty) {
      // Leaving a for-of early asks the iterator to clean up.
      final over = _b.jump(Op.jump, 0);
      for (final jump in loop.breakJumps) {
        _b.patchHere(jump);
      }
      _b.emit0(Op.iterClose, 0);
      _b.patchHere(over);
    } else {
      for (final jump in loop.breakJumps) {
        _b.patchHere(jump);
      }
    }
    _b.emit0(Op.pop, -1);
  }

  /// Runs the finalizers and drops the iterators of every loop between here
  /// and [target], so the jump lands with the stack the target expects.
  void _leaveInnerLoops(LoopScope? target) {
    final depthBefore = _b.depth;
    var unwound = _b.tries.length;
    for (var index = _b.loops.length - 1; index >= 0; index--) {
      final loop = _b.loops[index];
      if (identical(loop, target)) break;
      _unwindTries(loop.tryDepth, from: unwound);
      unwound = loop.tryDepth;
      if (loop.keptValues == 0) continue;
      if (loop.closesIterator) _b.emit0(Op.iterClose, 0);
      _b.emit0(Op.pop, -1);
    }
    _unwindTries(target?.tryDepth ?? 0, from: unwound);
    _b.depth = depthBefore;
  }

  void _breakContinue(String? label, {required bool isBreak}) {
    LoopScope? target;
    for (var index = _b.loops.length - 1; index >= 0; index--) {
      final loop = _b.loops[index];
      final matches = switch (label) {
        final name? => loop.labels.contains(name),
        null => switch (isBreak) {
          true => !loop.isLabeledBlock,
          false => loop.isLoop,
        },
      };
      if (!matches) continue;
      if (!isBreak && !loop.isLoop) continue;
      target = loop;
      break;
    }
    if (target == null) {
      throw JsSyntaxError(
        'Illegal ${isBreak ? 'break' : 'continue'} statement',
        0,
      );
    }
    _leaveInnerLoops(target);
    final jump = _b.jump(Op.jump, 0);
    switch (isBreak) {
      case true:
        target.breakJumps.add(jump);
      case false:
        target.continueJumps.add(jump);
    }
  }

  void _try(Try statement) {
    final finalizer = statement.finalizer;
    final handler = statement.handler;
    int? finalizerJump;
    if (finalizer != null) {
      finalizerJump = _b.jump(Op.tryBeginFinally, 0);
      _b.tries.add(TryScope(hasHandler: true, finalizer: finalizer));
    }
    if (handler != null) {
      final catchJump = _b.jump(Op.tryBegin, 0);
      _b.tries.add(TryScope(hasHandler: true));
      final depthBefore = _b.depth;
      _statement(statement.block);
      _b.emit0(Op.tryEnd, 0);
      _b.tries.removeLast();
      final afterCatch = _b.jump(Op.jump, 0);
      _b.patchHere(catchJump);
      _b.depth = depthBefore + 1;
      final param = statement.catchParam;
      if (param == null) {
        _b.emit0(Op.pop, -1);
      } else {
        _assignPattern(param, declare: true);
      }
      _statement(handler);
      _b.patchHere(afterCatch);
    } else {
      _statement(statement.block);
    }
    if (finalizer == null) return;
    _b.emit0(Op.tryEnd, 0);
    _b.tries.removeLast();
    _statement(finalizer);
    final end = _b.jump(Op.jump, 0);
    final fin = finalizerJump;
    if (fin != null) _b.patchHere(fin);
    _b.depth += 1;
    final temp = _b.newTemp();
    _b.emit1(Op.storeLocal, temp, -1);
    _statement(finalizer);
    _b.emit1(Op.loadLocal, temp, 1);
    _b.emit0(Op.throwOp, -1);
    _b.patchHere(end);
  }

  void _switch(Switch statement, List<String> labels) {
    _expression(statement.discriminant);
    final keys = _literalCases(statement.cases);
    if (keys != null) {
      _switchByTable(statement, labels, keys);
      return;
    }
    final temp = _b.newTemp();
    _b.emit1(Op.storeLocal, temp, -1);
    final loop = _enterLoop(labels, isLoop: false);
    // Every case shares the switch's scope, and a jump can land in any one.
    for (final switchCase in statement.cases) {
      _resetBlockCells(switchCase.body);
      _enterLexicalScope(switchCase.body);
    }
    // Functions declared in any case exist from the start of the block.
    for (final switchCase in statement.cases) {
      _hoistFunctions(switchCase.body);
    }
    final caseJumps = <int>[];
    int? defaultIndex;
    for (var index = 0; index < statement.cases.length; index++) {
      final switchCase = statement.cases[index];
      final test = switchCase.test;
      if (test == null) {
        defaultIndex = index;
        caseJumps.add(-1);
        continue;
      }
      _b.emit1(Op.loadLocal, temp, 1);
      _expression(test);
      _b.emit0(Op.seq, -1);
      caseJumps.add(_b.jump(Op.jumpIfTrue, -1));
    }
    final fallthrough = _b.jump(Op.jump, 0);
    final bodyStarts = <int>[];
    for (final switchCase in statement.cases) {
      bodyStarts.add(_b.label());
      for (final inner in switchCase.body) {
        _statement(inner);
      }
    }
    for (var index = 0; index < caseJumps.length; index++) {
      if (caseJumps[index] >= 0) {
        _b.putAt(caseJumps[index], bodyStarts[index]);
      }
    }
    switch (defaultIndex) {
      case final int found:
        _b.putAt(fallthrough, bodyStarts[found]);
      case null:
        _b.patchHere(fallthrough);
    }
    _b.loops.removeLast();
    for (final jump in loop.breakJumps) {
      _b.patchHere(jump);
    }
  }

  /// The case values of a `switch` whose cases are all integer literals or
  /// all string literals, at least three of them, or `null`. Integer cases
  /// must lie close enough together to index a table.
  static List<Object>? _literalCases(List<SwitchCase> cases) {
    final keys = <Object>[];
    var ints = 0;
    for (final switchCase in cases) {
      final test = switchCase.test;
      if (test == null) continue;
      final Object? key = switch (test) {
        NumberLit(value: final int value) when value.abs() < 1 << 30 => value,
        Unary(operator: '-', argument: NumberLit(value: final int value))
            when value > 0 && value < 1 << 30 =>
          -value,
        StringLit(value: final value) => value,
        _ => null,
      };
      if (key == null) return null;
      if (key is int) ints++;
      keys.add(key);
    }
    if (keys.length < 3) return null;
    if (ints == 0) return keys;
    if (ints != keys.length) return null;
    var low = keys.first as int;
    var high = low;
    for (final key in keys) {
      final value = key as int;
      if (value < low) low = value;
      if (value > high) high = value;
    }
    final isDense = high - low < keys.length * 4 + 8 && high - low < 1024;
    if (!isDense) return null;
    return keys;
  }

  /// A `switch` of literal cases: one [Op.switchJump] finds the case, then
  /// the bodies follow as usual. The first case of equal ones wins, as a
  /// test of each in turn would have it.
  void _switchByTable(
    Switch statement,
    List<String> labels,
    List<Object> keys,
  ) {
    final byInts = keys.first is int;
    var low = 0;
    var width = keys.length;
    final distinct = <Object>[];
    if (byInts) {
      low = keys.first as int;
      var high = low;
      for (final key in keys.cast<int>()) {
        if (key < low) low = key;
        if (key > high) high = key;
      }
      width = high - low + 1;
    } else {
      for (final key in keys) {
        if (!distinct.contains(key)) distinct.add(key);
      }
      width = distinct.length;
    }
    final loop = _enterLoop(labels, isLoop: false);
    // Every case shares the switch's scope, and a jump can land in any one.
    for (final switchCase in statement.cases) {
      _resetBlockCells(switchCase.body);
      _enterLexicalScope(switchCase.body);
    }
    // Functions declared in any case exist from the start of the block.
    for (final switchCase in statement.cases) {
      _hoistFunctions(switchCase.body);
    }
    final defaultAt = _b.switchJump(
      switch (byInts) {
        true => SwitchKind.ints,
        false => SwitchKind.strings,
      },
      width,
      switch (byInts) {
        true => low,
        false => _b.constant(List<String>.of(distinct.cast<String>())),
      },
    );
    final bodyStarts = <int>[];
    for (final switchCase in statement.cases) {
      bodyStarts.add(_b.label());
      for (final inner in switchCase.body) {
        _statement(inner);
      }
    }
    final end = _b.label();
    var fallback = end;
    final targets = List<int>.filled(width, -1);
    var keyIndex = 0;
    for (var index = 0; index < statement.cases.length; index++) {
      if (statement.cases[index].test == null) {
        fallback = bodyStarts[index];
        continue;
      }
      final key = keys[keyIndex++];
      final slot = switch (key) {
        final int value => value - low,
        _ => distinct.indexOf(key),
      };
      if (targets[slot] < 0) targets[slot] = bodyStarts[index];
    }
    _b.putAt(defaultAt, fallback);
    for (var slot = 0; slot < width; slot++) {
      final target = targets[slot];
      _b.putAt(
        defaultAt + 1 + slot,
        switch (target < 0) {
          true => fallback,
          false => target,
        },
      );
    }
    _b.loops.removeLast();
    for (final jump in loop.breakJumps) {
      _b.patchHere(jump);
    }
  }

  // ───────────── patterns ─────────────

  /// Consumes the value on top of the stack, binding or assigning it.
  void _assignPattern(Pattern pattern, {required bool declare}) {
    switch (pattern) {
      case PatIdent():
        final binding = pattern.binding;
        if (binding == null) {
          _b.emit0(Op.pop, -1);
          return;
        }
        _storeBinding(binding, pattern.name, isInit: declare);
      case PatExpr():
        _assignToExpression(pattern.expression);
      case PatDefault():
        final done = _b.jump(Op.jumpIfNotUndefinedKeep, 0);
        _b.emit0(Op.pop, -1);
        _expression(pattern.defaultValue);
        _b.patchHere(done);
        _assignPattern(pattern.target, declare: declare);
      case PatArray():
        // Without a rest element only as many values as there are targets are
        // taken, so a pattern can read the start of an endless iterator.
        _b.emitMisc1(
          MiscOp.iterToArray,
          switch (pattern.rest == null) {
            true => pattern.elements.length,
            false => -1,
          },
          0,
        );
        for (var index = 0; index < pattern.elements.length; index++) {
          final element = pattern.elements[index];
          if (element == null) continue;
          _b.emit0(Op.dup, 1);
          _b.emit1(Op.loadInt, index, 1);
          _b.emit0(Op.getElem, -1);
          _assignPattern(element, declare: declare);
        }
        final rest = pattern.rest;
        if (rest != null) {
          _b.emit0(Op.dup, 1);
          _b.emitMisc1(MiscOp.arraySliceFrom, pattern.elements.length, 0);
          _assignPattern(rest, declare: declare);
        }
        _b.emit0(Op.pop, -1);
      case PatObject():
        for (final property in pattern.properties) {
          _b.emit0(Op.dup, 1);
          _loadPropertyOf(property.key, property.computed);
          _assignPattern(property.value, declare: declare);
        }
        final rest = pattern.rest;
        if (rest != null) {
          _b.emit0(Op.dup, 1);
          _b.emit1(Op.newArray, 0, 1);
          for (final property in pattern.properties) {
            _propertyKey(property.key, property.computed);
            _b.emit0(Op.arrayPush, -1);
          }
          _b.emitMisc0(MiscOp.objectRest, -1);
          _assignPattern(rest, declare: declare);
        }
        _b.emit0(Op.pop, -1);
    }
  }

  /// With an object on the stack, replaces it by its property.
  void _loadPropertyOf(Expr key, bool computed) {
    if (!computed && key is StringLit) {
      _b.emitSite(Op.getProp, key.value, 0);
      return;
    }
    _expression(key);
    _b.emit0(Op.getElem, -1);
  }

  void _propertyKey(Expr key, bool computed) {
    if (!computed && key is StringLit) {
      _b.emit1(Op.loadConst, _b.constant(key.value), 1);
      return;
    }
    _expression(key);
  }

  /// Stores the value on top of the stack into a member expression target.
  void _assignToExpression(Expr target) {
    switch (target) {
      case Member():
        _expression(target.object);
        _b.emit0(Op.swap, 0);
        _b.emitSite(Op.setProp, target.property, -1);
        _b.emit0(Op.pop, -1);
      case Index():
        _expression(target.object);
        _expression(target.index);
        _b.emit0(Op.rot3, 0);
        _b.emitSetElem();
        _b.emit0(Op.pop, -1);
      default:
        throw JsSyntaxError('Invalid assignment target', target.line);
    }
  }

  // ───────────── expressions ─────────────

  /// Compiles [expression] and drops its value.
  void _discard(Expr expression) {
    final dynamic = _withRewrite(expression);
    if (dynamic != null) {
      _expression(dynamic);
      _b.emit0(Op.pop, -1);
      return;
    }
    switch (expression) {
      case Assign():
        _assign(expression, keepValue: false);
      case Update():
        _update(expression, keepValue: false);
      case Logical(operator: '&&' || '||', :final left, :final right):
        final skips = _branch(left, whenTrue: expression.operator == '||');
        _discard(right);
        skips.forEach(_b.patchHere);
      case Sequence():
        for (final inner in expression.expressions) {
          _discard(inner);
        }
      default:
        _expression(expression);
        _b.emit0(Op.pop, -1);
    }
  }

  void _expression(Expr expression) {
    final dynamic = _withRewrite(expression);
    if (dynamic != null) {
      _expression(dynamic);
      return;
    }
    switch (expression) {
      case NumberLit():
        _number(expression.value);
      case BigIntLit():
        _b.emit1(Op.loadConst, _b.constant(expression.value), 1);
      case StringLit():
        _b.emit1(Op.loadConst, _b.constant(expression.value), 1);
      case BoolLit():
        _b.emit0(expression.value ? Op.loadTrue : Op.loadFalse, 1);
      case NullLit():
        _b.emit0(Op.loadNull, 1);
      case RegexLit():
        _b.emitMisc1(
          MiscOp.regex,
          _b.constant([expression.pattern, expression.flags]),
          1,
        );
      case TemplateLit():
        _template(expression);
      case TaggedTemplate():
        _taggedTemplate(expression);
      case Ident():
        _identifier(expression);
      case ThisExpr():
        final binding = expression.binding;
        if (binding == null) {
          _b.emit0(Op.loadThis, 1);
        } else {
          _loadBinding(binding, 'this');
        }
      case NewTargetExpr():
        _b.emitMisc0(MiscOp.newTarget, 1);
      case SuperExpr():
        throw JsSyntaxError("'super' keyword unexpected here", expression.line);
      case ArrayLit():
        _arrayLiteral(expression);
      case SpreadElement():
        throw JsSyntaxError('Unexpected spread', expression.line);
      case ObjectLit():
        _objectLiteral(expression);
      case FunctionExpr():
        final index = _compileFunction(expression.function);
        _b.emit1(Op.closure, index, 1);
      case ClassExpr():
        _class(expression.classNode);
      case Unary():
        _unary(expression);
      case Update():
        _update(expression, keepValue: true);
      case Binary():
        _expression(expression.left);
        _expression(expression.right);
        _b.emit0(_binaryOp(expression.operator), -1);
      case Logical():
        _logical(expression);
      case Assign():
        _assign(expression, keepValue: true);
      case Conditional():
        final elseJumps = _branch(expression.test, whenTrue: false);
        final base = _b.depth;
        _expression(expression.consequent);
        final end = _b.jump(Op.jump, 0);
        _b.depth = base;
        elseJumps.forEach(_b.patchHere);
        _expression(expression.alternate);
        _b.patchHere(end);
      case Call() || Member() || Index():
        _chain(expression);
      case New():
        _new(expression);
      case Sequence():
        for (var index = 0; index < expression.expressions.length; index++) {
          final last = index == expression.expressions.length - 1;
          switch (last) {
            case true:
              _expression(expression.expressions[index]);
            case false:
              _discard(expression.expressions[index]);
          }
        }
      case Await():
        _expression(expression.argument);
        _b.emit0(Op.await, 0);
      case Yield():
        _yield(expression);
      case EvalScopeExpr():
        _evalScope(expression);
      case RestMarker():
        break;
    }
  }

  void _yield(Yield expression) {
    final argument = expression.argument;
    if (!expression.delegate) {
      switch (argument) {
        case final value?:
          _expression(value);
        case null:
          _b.emit0(Op.loadUndef, 1);
      }
      _b.emit0(Op.yieldValue, 0);
      return;
    }
    if (expression.isAsync) {
      _asyncDelegate(argument);
      return;
    }
    // yield* steps the inner iterator, hands each sent value to its `next`
    // and evaluates to the value the inner iterator returns.
    final base = _b.depth;
    final iterator = _b.newTemp();
    final sent = _b.newTemp();
    _b.emit1(Op.loadGlobal, _b.constant('*syncIterator'), 1);
    _b.emit0(Op.loadUndef, 1);
    switch (argument) {
      case final operand?:
        _expression(operand);
      case null:
        _b.emit0(Op.loadUndef, 1);
    }
    _b.emit2(Op.call, 3, _b.constant('*syncIterator'), -2);
    _b.emit1(Op.storeLocal, iterator, -1);
    _b.emit0(Op.loadUndef, 1);
    _b.emit1(Op.storeLocal, sent, -1);
    final start = _b.label();
    _b.emit1(Op.loadLocal, iterator, 1);
    _b.emitSite(Op.getMethod, 'next', 1);
    _b.emit1(Op.loadLocal, sent, 1);
    _b.emit2(Op.call, 3, _b.constant('next'), -2);
    _b.emit0(Op.dup, 1);
    _b.emitSite(Op.getProp, 'done', 0);
    final exit = _b.jump(Op.jumpIfTrue, -1);
    _b.emitSite(Op.getProp, 'value', 0);
    _b.emit0(Op.yieldValue, 0);
    _b.emit1(Op.storeLocal, sent, -1);
    _b.emit1(Op.jumpBack, start, 0);
    _b.patchHere(exit);
    _b.emitSite(Op.getProp, 'value', 0);
    _b.depth = base + 1;
  }

  /// `yield*` in an async generator: steps the async iterator of the operand,
  /// awaiting each result, yields its values and evaluates to the value it
  /// returns.
  void _asyncDelegate(Expr? argument) {
    final base = _b.depth;
    _b.emit1(Op.loadGlobal, _b.constant('*asyncIterator'), 1);
    _b.emit0(Op.loadUndef, 1);
    switch (argument) {
      case final operand?:
        _expression(operand);
      case null:
        _b.emit0(Op.loadUndef, 1);
    }
    _b.emit2(Op.call, 3, _b.constant('*asyncIterator'), -2);
    final start = _b.label();
    _b.emit0(Op.dup, 1);
    _b.emitSite(Op.getMethod, 'next', 1);
    _b.emit2(Op.call, 1, _b.constant('next'), -1);
    _b.emit0(Op.await, 0);
    _b.emit0(Op.dup, 1);
    _b.emitSite(Op.getProp, 'done', 0);
    final exit = _b.jump(Op.jumpIfTrue, -1);
    _b.emitSite(Op.getProp, 'value', 0);
    _b.emit0(Op.yieldValue, 0);
    _b.emit0(Op.pop, -1);
    _b.emit1(Op.jumpBack, start, 0);
    _b.patchHere(exit);
    _b.emitSite(Op.getProp, 'value', 0);
    _b.emit0(Op.swap, 0);
    _b.emit0(Op.pop, -1);
    _b.depth = base + 1;
  }

  void _number(num value) {
    if (value is int && value >= -0x40000000 && value <= 0x3FFFFFFF) {
      _b.emit1(Op.loadInt, value, 1);
      return;
    }
    _b.emit1(Op.loadConst, _b.constant(value), 1);
  }

  void _identifier(Ident expression) {
    final binding = expression.binding;
    if (expression.name == 'undefined' &&
        (binding == null || binding.kind == BindingKind.global)) {
      _b.emit0(Op.loadUndef, 1);
      return;
    }
    if (binding == null) {
      _b.emit1(Op.loadGlobal, _b.constant(expression.name), 1);
      return;
    }
    _loadBinding(binding, expression.name);
  }

  void _template(TemplateLit expression) {
    _b.emit1(Op.loadConst, _b.constant(expression.strings.first), 1);
    for (var index = 0; index < expression.expressions.length; index++) {
      _expression(expression.expressions[index]);
      _b.emit0(Op.toStr, 0);
      _b.emit0(Op.add, -1);
      final text = expression.strings[index + 1];
      if (text.isEmpty) continue;
      _b.emit1(Op.loadConst, _b.constant(text), 1);
      _b.emit0(Op.add, -1);
    }
  }

  void _taggedTemplate(TaggedTemplate expression) {
    _callee(expression.tag);
    _b.emitMisc1(
      MiscOp.templateObject,
      _b.constant([expression.strings, expression.raws]),
      1,
    );
    for (final inner in expression.expressions) {
      _expression(inner);
    }
    _b.emit2(
      Op.call,
      ((expression.expressions.length + 1) << 1) | 1,
      _b.constant('tag'),
      -(expression.expressions.length + 2),
    );
  }

  void _arrayLiteral(ArrayLit expression) {
    final hasSpread = expression.elements.any(
      (element) => element is SpreadElement,
    );
    if (!hasSpread) {
      var hasHoles = false;
      for (final element in expression.elements) {
        if (element == null) {
          hasHoles = true;
          _b.emitMisc0(MiscOp.loadHole, 1);
        } else {
          _expression(element);
        }
      }
      _b.emit1(
        Op.newArray,
        expression.elements.length,
        1 - expression.elements.length,
      );
      if (hasHoles) _b.emitMisc0(MiscOp.markHoles, 0);
      return;
    }
    _b.emit1(Op.newArray, 0, 1);
    for (final element in expression.elements) {
      switch (element) {
        case null:
          _b.emitMisc0(MiscOp.loadHole, 1);
          _b.emit0(Op.arrayPush, -1);
          _b.emitMisc0(MiscOp.markHoles, 0);
        case SpreadElement():
          _expression(element.argument);
          _b.emit0(Op.arraySpread, -1);
        default:
          _expression(element);
          _b.emit0(Op.arrayPush, -1);
      }
    }
  }

  void _objectLiteral(ObjectLit expression) {
    _b.emit0(Op.newObject, 1);
    for (final property in expression.properties) {
      if (property.spread) {
        _expression(property.value);
        _b.emitMisc0(MiscOp.objectSpread, -1);
        continue;
      }
      final isAccessor = property.kind != PropertyKind.init;
      final kind = switch (property.kind) {
        PropertyKind.getter => 1,
        _ => 2,
      };
      if (property.computed) {
        _expression(property.key);
        _expression(property.value);
        if (isAccessor) {
          _b.emitMisc1(MiscOp.initAccessorElem, kind, -2);
        } else {
          _b.emit0(Op.initElem, -2);
        }
        continue;
      }
      final key = (property.key as StringLit).value;
      _expression(property.value);
      // `__proto__: value` in a literal sets the prototype and makes no
      // property of its own.
      if (key == '__proto__' && !isAccessor && !property.shorthand) {
        _b.emitMisc0(MiscOp.setProto, -1);
        continue;
      }
      if (isAccessor) {
        _b.emitMisc2(MiscOp.initAccessor, _b.constant(key), kind, -1);
      } else {
        _b.emitSite(Op.initProp, key, -1);
      }
    }
  }

  static bool _isLiteral(Expr expression) =>
      expression is NumberLit ||
      expression is StringLit ||
      expression is BoolLit ||
      expression is NullLit;

  void _unary(Unary expression) {
    final operand = expression.argument;
    switch (expression.operator) {
      case 'typeof':
        if (operand is Ident &&
            (operand.binding == null ||
                operand.binding?.kind == BindingKind.global)) {
          _b.emitMisc1(MiscOp.typeofGlobal, _b.constant(operand.name), 1);
          return;
        }
        _expression(operand);
        _b.emit0(Op.typeOf, 0);
      case 'delete':
        switch (operand) {
          case Member():
            _expression(operand.object);
            _b.emitMisc1(MiscOp.deleteProp, _b.constant(operand.property), 0);
          case Index():
            _expression(operand.object);
            _expression(operand.index);
            _b.emitMisc0(MiscOp.deleteElem, -1);
          default:
            _expression(operand);
            _b.emit0(Op.pop, -1);
            _b.emit0(Op.loadTrue, 1);
        }
      case 'void':
        // Minified code spells `undefined` as `void 0`.
        if (_isLiteral(operand)) {
          _b.emit0(Op.loadUndef, 1);
          return;
        }
        _expression(operand);
        _b.emit0(Op.voidOp, 0);
      case '!':
        // ... and `true` and `false` as `!0` and `!1`.
        if (operand case NumberLit(:final value)) {
          final isFalsy = value == 0 || value.isNaN;
          _b.emit0(switch (isFalsy) {
            true => Op.loadTrue,
            false => Op.loadFalse,
          }, 1);
          return;
        }
        _expression(operand);
        _b.emit0(Op.not, 0);
      case '-':
        if (operand is NumberLit) {
          final value = operand.value;
          _number(switch (value == 0) {
            true => -0.0,
            false => -value,
          });
          return;
        }
        _expression(operand);
        _b.emit0(Op.neg, 0);
      case '+':
        _expression(operand);
        _b.emit0(Op.pos, 0);
      case '~':
        _expression(operand);
        _b.emit0(Op.bitNot, 0);
    }
  }

  int _binaryOp(String operator) => switch (operator) {
    '+' => Op.add,
    '-' => Op.sub,
    '*' => Op.mul,
    '/' => Op.div,
    '%' => Op.mod,
    '**' => Op.exp,
    '==' => Op.eq,
    '!=' => Op.ne,
    '===' => Op.seq,
    '!==' => Op.sne,
    '<' => Op.lt,
    '<=' => Op.le,
    '>' => Op.gt,
    '>=' => Op.ge,
    '&' => Op.bitAnd,
    '|' => Op.bitOr,
    '^' => Op.bitXor,
    '<<' => Op.shl,
    '>>' => Op.shr,
    '>>>' => Op.ushr,
    'in' => Op.inOp,
    'instanceof' => Op.instanceOf,
    _ => throw JsSyntaxError('Unknown operator $operator', 0),
  };

  void _logical(Logical expression) {
    _expression(expression.left);
    final op = switch (expression.operator) {
      '&&' => Op.jumpIfFalseKeep,
      '||' => Op.jumpIfTrueKeep,
      _ => Op.jumpIfNotNullishKeep,
    };
    final end = _b.jump(op, -1);
    _expression(expression.right);
    _b.patchHere(end);
  }

  // ───────────── assignment ─────────────

  void _assign(Assign expression, {required bool keepValue}) {
    final target = expression.target;
    final operator = expression.operator;
    if (operator == '=') {
      _simpleAssign(target as Pattern, expression.value, keepValue: keepValue);
      return;
    }
    final isLogical =
        operator == '&&=' || operator == '||=' || operator == '??=';
    switch (target) {
      case Ident():
        _compoundIdent(target, expression, isLogical, keepValue);
      case Member():
        _compoundMember(target, expression, isLogical, keepValue);
      case Index():
        _compoundIndex(target, expression, isLogical, keepValue);
      default:
        throw JsSyntaxError('Invalid assignment target', expression.line);
    }
  }

  void _simpleAssign(Pattern target, Expr value, {required bool keepValue}) {
    if (!keepValue && _appendsSelf(target, value)) return;
    switch (target) {
      case PatIdent():
        _expression(value);
        if (keepValue) _b.emit0(Op.dup, 1);
        final binding = target.binding;
        if (binding == null) {
          _b.emit1(Op.storeGlobal, _b.constant(target.name), -1);
          return;
        }
        _storeBinding(binding, target.name, isInit: false);
      case PatExpr():
        final expression = target.expression;
        switch (expression) {
          case Member() when expression.object is SuperExpr:
            _expression(value);
            if (keepValue) _b.emit0(Op.dup, 1);
            _b.emit2(
              Op.storeSpecial,
              SpecialStore.superProp,
              _b.constant(expression.property),
              -1,
            );
            return;
          case Member():
            _expression(expression.object);
            _expression(value);
            _b.emitSite(Op.setProp, expression.property, -1);
          case Index():
            _expression(expression.object);
            _expression(expression.index);
            _expression(value);
            _b.emitSetElem();
          default:
            throw JsSyntaxError('Invalid assignment target', target.line);
        }
        if (!keepValue) _b.emit0(Op.pop, -1);
      default:
        _expression(value);
        if (keepValue) _b.emit0(Op.dup, 1);
        _assignPattern(target, declare: false);
    }
  }

  void _compoundIdent(
    Ident target,
    Assign expression,
    bool isLogical,
    bool keepValue,
  ) {
    final binding = target.binding;
    void load() {
      switch (binding) {
        case null:
          _b.emit1(Op.loadGlobal, _b.constant(target.name), 1);
        case final bound:
          _loadBinding(bound, target.name);
      }
    }

    void store() {
      switch (binding) {
        case null:
          _b.emit1(Op.storeGlobal, _b.constant(target.name), -1);
        case final bound:
          _storeBinding(bound, target.name, isInit: false);
      }
    }

    if (!keepValue && _appendsInPlace(target, expression)) {
      _appendInPlace(target.name, binding, [expression.value]);
      return;
    }
    load();
    if (isLogical) {
      final skip = _b.jump(_logicalJump(expression.operator), -1);
      _expression(expression.value);
      if (keepValue) {
        _b.emit0(Op.dup, 1);
        store();
        _b.patchHere(skip);
        return;
      }
      store();
      final done = _b.jump(Op.jump, 0);
      _b.depth += 1;
      _b.patchHere(skip);
      _b.emit0(Op.pop, -1);
      _b.patchHere(done);
      return;
    }
    _expression(expression.value);
    _b.emit0(
      _binaryOp(
        expression.operator.substring(0, expression.operator.length - 1),
      ),
      -1,
    );
    if (keepValue) _b.emit0(Op.dup, 1);
    store();
  }

  /// Whether `name += value` can append to a rope: the result is unused and
  /// the right side is not plainly a number, so numeric accumulators keep the
  /// plain add.
  bool _appendsInPlace(Ident target, Assign expression) {
    if (expression.operator != '+=' || target.withBindings.isNotEmpty) {
      return false;
    }
    final binding = target.binding;
    if (binding != null && (binding.isConst || binding.importKey != null)) {
      return false;
    }
    return _mayHoldRope(binding) && !isNumericExpr(expression.value);
  }

  /// Whether readers of the variable behind [binding] flatten ropes. An
  /// outer variable of a function compiled on its first call was not marked
  /// when the code that reads it was compiled, so appending to it must not
  /// leave a rope behind.
  bool _mayHoldRope(Binding? binding) =>
      binding == null ||
      (!binding.needsTdzCheck &&
          (binding.kind != BindingKind.upvalue || binding.appendsText));

  /// `target = target + a + b` as appends to a rope, when the result is
  /// unused. Returns whether it emitted them.
  bool _appendsSelf(Pattern target, Expr value) {
    final binding = switch (target) {
      PatIdent() => target.binding,
      _ => null,
    };
    final isPlainLocal =
        binding != null && binding.kind == BindingKind.local && !binding.isCell;
    if (binding != null && (binding.isConst || binding.importKey != null)) {
      return false;
    }
    if (!_mayHoldRope(binding)) return false;
    final pieces = selfAppendPieces(target, value, allowCalls: isPlainLocal);
    if (pieces == null || isNumericExpr(pieces.first)) return false;
    switch (target) {
      case PatIdent():
        _appendInPlace(target.name, binding, pieces);
      case PatExpr(expression: final Member member):
        _appendToMember(member, pieces);
      case PatExpr(expression: final Index index):
        _appendToIndex(index, pieces);
      default:
        return false;
    }
    return true;
  }

  /// `name += value` that keeps a long string in a rope. The length read with
  /// the old value lets the add notice appends that `value` itself made.
  void _appendInPlace(String name, Binding? binding, List<Expr> pieces) {
    final variable = switch (binding) {
      Binding(kind: BindingKind.local, isCell: true) => AppendTarget.cell,
      Binding(kind: BindingKind.local) => AppendTarget.local,
      Binding(kind: BindingKind.upvalue) => AppendTarget.upvalue,
      _ => -1,
    };
    final isUntouchedByPiece =
        pieces.length == 1 &&
        isStablePiece(
          pieces.first,
          name,
          allowCalls: variable == AppendTarget.local,
        );
    if (binding != null && variable >= 0 && isUntouchedByPiece) {
      _expression(pieces.first);
      _b.emit2(Op.appendVar, variable, binding.index, -1);
      return;
    }
    switch (binding) {
      case null || Binding(kind: BindingKind.global):
        _b.emit2(Op.loadSpecial, SpecialLoad.ropeGlobal, _b.constant(name), 2);
      case Binding(kind: BindingKind.local, isCell: true):
        _b.emit2(Op.loadSpecial, SpecialLoad.ropeCell, binding.index, 2);
      case Binding(kind: BindingKind.local):
        _b.emit2(Op.loadSpecial, SpecialLoad.ropeLocal, binding.index, 2);
      case Binding(kind: BindingKind.upvalue):
        _b.emit2(Op.loadSpecial, SpecialLoad.ropeUpval, binding.index, 2);
    }
    _appendPieces(pieces);
    switch (binding) {
      case null:
        _b.emit1(Op.storeGlobal, _b.constant(name), -1);
      case final bound:
        _storeBinding(bound, name, isInit: false);
    }
  }

  /// Adds each of [pieces] to the held value on the stack. A piece after the
  /// first reads the length again, since the previous add may have grown the
  /// rope in place.
  void _appendPieces(List<Expr> pieces) {
    for (var index = 0; index < pieces.length; index++) {
      if (index > 0) _b.emit2(Op.loadSpecial, SpecialLoad.ropeLength, 0, 1);
      _expression(pieces[index]);
      _b.emit0(Op.ropeAdd, -2);
    }
  }

  /// `object.name += value`, with the result unused.
  void _appendToMember(Member target, List<Expr> pieces) {
    _expression(target.object);
    _b.emit0(Op.dup, 1);
    final name = _b.constant(target.property);
    _b.emit2(Op.loadSpecial, SpecialLoad.ropeProp, name, 1);
    _appendPieces(pieces);
    _b.emit2(Op.storeSpecial, SpecialStore.prop, name, -2);
  }

  /// `object[key] += value`, with the result unused.
  void _appendToIndex(Index target, List<Expr> pieces) {
    _expression(target.object);
    _expression(target.index);
    _b.emit0(Op.dup2, 2);
    _b.emit2(Op.loadSpecial, SpecialLoad.ropeElem, 0, 0);
    _appendPieces(pieces);
    _b.emit2(Op.storeSpecial, SpecialStore.elem, 0, -3);
  }

  /// Whether `object.name += value` or `object[key] += value` can append to
  /// a rope the object keeps.
  bool _appendsToProperty(Assign expression) =>
      expression.operator == '+=' && !isNumericExpr(expression.value);

  int _logicalJump(String operator) => switch (operator) {
    '&&=' => Op.jumpIfFalseKeep,
    '||=' => Op.jumpIfTrueKeep,
    _ => Op.jumpIfNotNullishKeep,
  };

  void _compoundMember(
    Member target,
    Assign expression,
    bool isLogical,
    bool keepValue,
  ) {
    if (!keepValue && _appendsToProperty(expression)) {
      _appendToMember(target, [expression.value]);
      return;
    }
    _expression(target.object);
    _b.emit0(Op.dup, 1);
    _b.emitSite(Op.getProp, target.property, 0);
    if (isLogical) {
      final end = _b.jump(_logicalJump(expression.operator), -1);
      _expression(expression.value);
      _b.emitSite(Op.setProp, target.property, -1);
      final done = _b.jump(Op.jump, 0);
      _b.depth += 1;
      _b.patchHere(end);
      _b.emit0(Op.swap, 0);
      _b.emit0(Op.pop, -1);
      _b.patchHere(done);
      if (!keepValue) _b.emit0(Op.pop, -1);
      return;
    }
    _expression(expression.value);
    _b.emit0(
      _binaryOp(
        expression.operator.substring(0, expression.operator.length - 1),
      ),
      -1,
    );
    _b.emitSite(Op.setProp, target.property, -1);
    if (!keepValue) _b.emit0(Op.pop, -1);
  }

  void _compoundIndex(
    Index target,
    Assign expression,
    bool isLogical,
    bool keepValue,
  ) {
    if (!keepValue && _appendsToProperty(expression)) {
      _appendToIndex(target, [expression.value]);
      return;
    }
    _expression(target.object);
    _expression(target.index);
    _b.emit0(Op.dup2, 2);
    _b.emit0(Op.getElem, -1);
    if (isLogical) {
      final end = _b.jump(_logicalJump(expression.operator), -1);
      _expression(expression.value);
      _b.emitSetElem();
      final done = _b.jump(Op.jump, 0);
      _b.depth += 2;
      _b.patchHere(end);
      _b.emit0(Op.swap, 0);
      _b.emit0(Op.pop, -1);
      _b.emit0(Op.swap, 0);
      _b.emit0(Op.pop, -1);
      _b.patchHere(done);
      if (!keepValue) _b.emit0(Op.pop, -1);
      return;
    }
    _expression(expression.value);
    _b.emit0(
      _binaryOp(
        expression.operator.substring(0, expression.operator.length - 1),
      ),
      -1,
    );
    _b.emitSetElem();
    if (!keepValue) _b.emit0(Op.pop, -1);
  }

  void _update(Update expression, {required bool keepValue}) {
    final target = expression.argument;
    final delta = switch (expression.operator) {
      '++' => Op.add,
      _ => Op.sub,
    };
    switch (target) {
      case Ident():
        final binding = target.binding;
        if (binding != null && !keepValue && _isPlainLocal(binding)) {
          _b.emit2(
            Op.incLocal,
            binding.index,
            switch (delta == Op.add) {
              true => 1,
              false => -1,
            },
            0,
          );
          return;
        }
        if (binding == null) {
          _b.emit1(Op.loadGlobal, _b.constant(target.name), 1);
        } else {
          _loadBinding(binding, target.name);
        }
        if (keepValue) _b.emit0(Op.toNumeric, 0);
        if (keepValue && !expression.prefix) _b.emit0(Op.dup, 1);
        _b.emit0(delta == Op.add ? Op.inc : Op.dec, 0);
        if (keepValue && expression.prefix) _b.emit0(Op.dup, 1);
        if (binding == null) {
          _b.emit1(Op.storeGlobal, _b.constant(target.name), -1);
        } else {
          _storeBinding(binding, target.name, isInit: false);
        }
      case Member():
        _expression(target.object);
        _b.emit0(Op.dup, 1);
        _b.emitSite(Op.getProp, target.property, 0);
        _updateRest(
          delta,
          expression,
          keepValue,
          () => _b.emitSite(Op.setProp, target.property, -1),
        );
      case Index():
        _expression(target.object);
        _expression(target.index);
        _b.emit0(Op.dup2, 2);
        _b.emit0(Op.getElem, -1);
        _updateRest(
          delta,
          expression,
          keepValue,
          () => _b.emitSetElem(),
        );
      default:
        throw JsSyntaxError('Invalid update target', expression.line);
    }
  }

  /// Whether [binding] is a local that lives in its stack slot, which
  /// bytecode can read and write without any check.
  bool _isPlainLocal(Binding binding) =>
      binding.kind == BindingKind.local &&
      !binding.isCell &&
      !binding.appendsText &&
      !binding.needsTdzCheck &&
      !binding.isConst &&
      binding.importKey == null;

  void _updateRest(
    int delta,
    Update expression,
    bool keepValue,
    void Function() store,
  ) {
    if (keepValue) _b.emit0(Op.toNumeric, 0);
    if (keepValue && !expression.prefix) {
      final temp = _b.newTemp();
      _b.emit0(Op.dup, 1);
      _b.emit1(Op.storeLocal, temp, -1);
      _b.emit0(delta == Op.add ? Op.inc : Op.dec, 0);
      store();
      _b.emit0(Op.pop, -1);
      _b.emit1(Op.loadLocal, temp, 1);
      return;
    }
    _b.emit0(delta == Op.add ? Op.inc : Op.dec, 0);
    store();
    if (!keepValue) _b.emit0(Op.pop, -1);
  }

  // ───────────── calls and member chains ─────────────

  bool _hasOptional(Expr expression) {
    var cursor = expression;
    while (true) {
      switch (cursor) {
        case Member():
          if (cursor.optional) return true;
          cursor = cursor.object;
        case Index():
          if (cursor.optional) return true;
          cursor = cursor.object;
        case Call():
          if (cursor.optional) return true;
          cursor = cursor.callee;
        default:
          return false;
      }
    }
  }

  void _chain(Expr expression) {
    if (!_hasOptional(expression)) {
      _chainNode(expression, null);
      return;
    }
    final base = _b.depth;
    final stubs = <(int, int)>[];
    _chainNode(expression, (jump, depth) => stubs.add((jump, depth - base)));
    final resultDepth = _b.depth;
    final endJumps = <int>[_b.jump(Op.jump, 0)];
    for (final (jump, extra) in stubs) {
      _b.patchHere(jump);
      _b.depth = base + extra;
      for (var index = 0; index < extra; index++) {
        _b.emit0(Op.pop, -1);
      }
      _b.emit0(Op.loadUndef, 1);
      endJumps.add(_b.jump(Op.jump, 0));
    }
    for (final jump in endJumps) {
      _b.patchHere(jump);
    }
    _b.depth = resultDepth;
  }

  /// The function's lazy `arguments` when [binding] names it.
  VarInfo? _lazyArgumentsOf(Binding? binding) {
    final lazy = _b.lazyArguments;
    if (lazy == null || binding == null) return null;
    final named =
        binding.kind == BindingKind.local && identical(binding.variable, lazy);
    if (!named) return null;
    return lazy;
  }

  /// The lazy `arguments` that [object] reads, as `arguments.length` and
  /// `arguments[i]` do.
  VarInfo? _lazyArgumentsRead(Expr object) => switch (object) {
    Ident(name: 'arguments', :final binding) => _lazyArgumentsOf(binding),
    _ => null,
  };

  /// Compiles `arguments.length` or `arguments[i]` of a lazy `arguments`,
  /// and tells whether [expression] was one.
  bool _lazyArgumentsAccess(Expr expression) {
    switch (expression) {
      case Member(property: 'length', optional: false, :final object):
        if (_lazyArgumentsRead(object) case final variable?) {
          _b.emitMisc1(MiscOp.argumentsLength, variable.slot, 1);
          return true;
        }
      case Index(optional: false, :final object, :final index):
        if (_lazyArgumentsRead(object) case final variable?) {
          _expression(index);
          _b.emitMisc1(MiscOp.argumentsAt, variable.slot, 0);
          return true;
        }
      default:
        break;
    }
    return false;
  }

  void _chainNode(Expr expression, void Function(int, int)? onNullish) {
    if (_lazyArgumentsAccess(expression)) return;
    switch (expression) {
      case Member():
        if (expression.object is SuperExpr) {
          _b.emitMisc1(MiscOp.superGet, _b.constant(expression.property), 1);
          return;
        }
        _chainObject(expression.object, onNullish);
        if (expression.optional) _nullishCheck(onNullish);
        _b.emitSite(Op.getProp, expression.property, 0);
      case Index():
        _chainObject(expression.object, onNullish);
        if (expression.optional) _nullishCheck(onNullish);
        _expression(expression.index);
        _b.emit0(Op.getElem, -1);
      case Call():
        _callChain(expression, onNullish);
      default:
        _expression(expression);
    }
  }

  void _chainObject(Expr object, void Function(int, int)? onNullish) {
    switch (object) {
      case Member() || Index() || Call():
        _chainNode(object, onNullish);
      default:
        _expression(object);
    }
  }

  void _nullishCheck(void Function(int, int)? onNullish) {
    _b.emit0(Op.dup, 1);
    final jump = _b.jump(Op.jumpIfNullish, -1);
    onNullish?.call(jump, _b.depth);
  }

  /// Pushes `[fn, this]` for a callee expression, or just `[fn]` when the
  /// call has no receiver and [withThis] is false. Tells which it pushed.
  bool _callee(
    Expr callee, [
    void Function(int, int)? onNullish,
    bool withThis = true,
  ]) {
    switch (callee) {
      case Member():
        if (callee.object is SuperExpr) {
          _b.emitMisc1(MiscOp.superGetMethod, _b.constant(callee.property), 2);
          return true;
        }
        _chainObject(callee.object, onNullish);
        if (callee.optional) _nullishCheck(onNullish);
        _b.emitSite(Op.getMethod, callee.property, 1);
        return true;
      case Index():
        _chainObject(callee.object, onNullish);
        if (callee.optional) _nullishCheck(onNullish);
        _expression(callee.index);
        _b.emit0(Op.getMethodElem, 0);
        return true;
      default:
        _chainObject(callee, onNullish);
        if (!withThis) return false;
        _b.emit0(Op.loadUndef, 1);
        return true;
    }
  }

  void _callChain(Call expression, void Function(int, int)? onNullish) {
    final callee = expression.callee;
    if (callee is SuperExpr) {
      _superCall(expression);
      return;
    }
    _b.markLine(expression.line);
    final needsThis =
        expression.optional ||
        expression.evalScope != null ||
        expression.arguments.any((argument) => argument is SpreadElement);
    final hasThis = _callee(callee, onNullish, needsThis);
    if (expression.optional) {
      _b.emit0(Op.swap, 0);
      _nullishCheck(onNullish);
      _b.emit0(Op.swap, 0);
    }
    final scope = expression.evalScope;
    _arguments(
      switch (scope) {
        null => expression.arguments,
        _ => [...expression.arguments, scope],
      },
      spreadOp: Op.callSpread,
      plainOp: Op.call,
      nameIndex: _b.constant(_describe(callee)),
      hasThis: hasThis,
    );
  }

  /// Builds `[names, this, cell...]` for a direct `eval`. The names are a
  /// Dart list scripts cannot forge, which tells `eval` the call is direct.
  void _evalScope(EvalScopeExpr scope) {
    _b.emit1(Op.loadConst, _b.constant(scope.names), 1);
    _expression(scope.thisValue);
    for (final binding in scope.bindings) {
      final kind = switch (binding.kind) {
        BindingKind.upvalue => SpecialLoad.cellUpval,
        _ => SpecialLoad.cellLocal,
      };
      _b.emit2(Op.loadSpecial, kind, binding.index, 1);
    }
    final count = scope.bindings.length + 2;
    _b.emit1(Op.newArray, count, 1 - count);
  }

  String _describe(Expr expression) => switch (expression) {
    Ident() => expression.name,
    ThisExpr() => 'this',
    Member() => '${_describe(expression.object)}.${expression.property}',
    Index() => '${_describe(expression.object)}[...]',
    Call() => '${_describe(expression.callee)}(...)',
    _ => 'expression',
  };

  void _arguments(
    List<Expr> arguments, {
    required int spreadOp,
    required int plainOp,
    required int nameIndex,
    bool hasThis = true,
  }) {
    final implicit = switch (hasThis) {
      true => 2,
      false => 1,
    };
    final hasSpread = arguments.any((argument) => argument is SpreadElement);
    if (!hasSpread) {
      for (final argument in arguments) {
        _expression(argument);
      }
      _b.emit2(
        plainOp,
        (arguments.length << 1) | (implicit - 1),
        nameIndex,
        -(arguments.length + implicit) + 1,
      );
      return;
    }
    _b.emit1(Op.newArray, 0, 1);
    for (final argument in arguments) {
      if (argument is SpreadElement) {
        _expression(argument.argument);
        _b.emit0(Op.arraySpread, -1);
      } else {
        _expression(argument);
        _b.emit0(Op.arrayPush, -1);
      }
    }
    _b.emit1(spreadOp, nameIndex, -(implicit + 1) + 1);
  }

  void _superCall(Call expression) {
    final hasSpread = expression.arguments.any(
      (argument) => argument is SpreadElement,
    );
    if (!hasSpread) {
      for (final argument in expression.arguments) {
        _expression(argument);
      }
      _b.emitMisc1(
        MiscOp.superCall,
        expression.arguments.length,
        1 - expression.arguments.length,
      );
      return;
    }
    _b.emit1(Op.newArray, 0, 1);
    for (final argument in expression.arguments) {
      if (argument is SpreadElement) {
        _expression(argument.argument);
        _b.emit0(Op.arraySpread, -1);
      } else {
        _expression(argument);
        _b.emit0(Op.arrayPush, -1);
      }
    }
    _b.emitMisc0(MiscOp.superCallSpread, 0);
  }

  void _new(New expression) {
    _expression(expression.callee);
    final hasSpread = expression.arguments.any(
      (argument) => argument is SpreadElement,
    );
    if (!hasSpread) {
      for (final argument in expression.arguments) {
        _expression(argument);
      }
      _b.emit1(
        Op.newOp,
        expression.arguments.length,
        -expression.arguments.length,
      );
      return;
    }
    _b.emit1(Op.newArray, 0, 1);
    for (final argument in expression.arguments) {
      if (argument is SpreadElement) {
        _expression(argument.argument);
        _b.emit0(Op.arraySpread, -1);
      } else {
        _expression(argument);
        _b.emit0(Op.arrayPush, -1);
      }
    }
    _b.emitMisc0(MiscOp.newSpread, -1);
  }

  // ───────────── classes ─────────────

  void _class(ClassNode node) {
    final superClass = node.superClass;
    ClassMember? constructor;
    for (final member in node.members) {
      if (member.kind == MemberKind.constructor) constructor = member;
    }
    final constructorNode = constructor?.function;
    if (constructorNode == null) throw StateError('class without constructor');
    if (superClass != null) _expression(superClass);
    final constructorIndex = _compileFunction(
      constructorNode,
      overrideKind: FunctionKindCode.constructor,
    );
    _b.emitMisc2(
      MiscOp.classCreate,
      constructorIndex,
      switch (superClass != null) {
        true => 1,
        false => 0,
      },
      switch (superClass != null) {
        true => 0,
        false => 1,
      },
    );
    final selfVar = node.selfVar;
    if (selfVar != null) {
      _b.emit0(Op.dup, 1);
      _storeVar(selfVar, isInit: true);
    }
    for (final member in node.members) {
      switch (member.kind) {
        case MemberKind.constructor:
          continue;
        case MemberKind.field:
          _classField(member);
        default:
          _classMethod(member);
      }
    }
  }

  void _classMethod(ClassMember member) {
    final function = member.function;
    if (function == null) return;
    var flags = 0;
    if (member.isStatic) flags |= MethodFlags.isStatic;
    if (member.kind == MemberKind.getter) flags |= MethodFlags.getter;
    if (member.kind == MemberKind.setter) flags |= MethodFlags.setter;
    if (member.kind == MemberKind.staticBlock) {
      flags |= MethodFlags.staticBlock | MethodFlags.isStatic;
    }
    final index = _compileFunction(function);
    if (member.computed) {
      _expression(member.key);
      _b.emit1(Op.closure, index, 1);
      _b.emitMisc1(MiscOp.defineMethodElem, flags, -2);
      return;
    }
    _b.emit1(Op.closure, index, 1);
    _b.emitMisc2(
      MiscOp.defineMethod,
      _b.constant((member.key as StringLit).value),
      flags,
      -1,
    );
  }

  void _classField(ClassMember member) {
    final computed = member.computed;
    final key = switch (member.key) {
      StringLit(:final value) when !computed => value,
      _ => '',
    };
    final flags = switch (member.isStatic) {
      true => MethodFlags.isStatic | MethodFlags.field,
      false => MethodFlags.field,
    };
    if (computed) _expression(member.key);
    void define() {
      switch (computed) {
        case true:
          _b.emitMisc1(MiscOp.defineMethodElem, flags, -2);
        case false:
          _b.emitMisc2(MiscOp.defineMethod, _b.constant(key), flags, -1);
      }
    }

    final value = member.value;
    if (value == null) {
      _b.emit0(Op.loadUndef, 1);
      define();
      return;
    }
    final info = _resolver.fieldInfos[value];
    if (info == null) throw StateError('field info missing');
    final node = FunctionNode(
      name: key,
      params: const [],
      body: const [],
      kind: FunctionKind.method,
      expressionBody: value,
      line: value.line,
      isStrict: true,
    )..info = info;
    final index = _compileFunction(node);
    _b.emit1(Op.closure, index, 1);
    define();
  }
}
