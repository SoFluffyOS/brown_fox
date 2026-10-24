import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/src/vm/function_template.dart';

/// The compiled wrapper of each module unit. A unit compiles once even when
/// the code cache hands it to several interpreters, since compiling marks
/// its syntax tree. A unit read back from a code store comes with its
/// wrapper and no syntax tree.
final Expando<FunctionTemplate> moduleCode = Expando('module code');

/// Compiles the program that sets `globalThis['*module']` to [unit]'s
/// wrapper function.
FunctionTemplate compileModuleWrapper(ModuleUnit unit, String source) {
  const line = 1;
  final program = Program([
    ExprStmt(
      line,
      Assign(
        line,
        '=',
        PatExpr(line, Member(line, Ident(line, 'globalThis'), '*module')),
        FunctionExpr(line, unit.function),
      ),
    ),
  ]);
  return Compiler(source).compileProgram(program);
}
