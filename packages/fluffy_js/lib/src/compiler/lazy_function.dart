import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/src/parser/parser.dart';
import 'package:fluffy_js/src/vm/function_template.dart';

/// A function whose body the parser skipped. The first call parses the body
/// from the source, resolves it against the variables the function captured
/// and compiles it.
final class LazyFunction implements PendingCode {
  LazyFunction(this._node, this._kind, this._name);

  final FunctionNode _node;
  final FunctionKindCode _kind;
  final String _name;

  @override
  void compileInto(FunctionTemplate template) {
    final node = _node;
    final lazy = node.lazy;
    if (lazy == null) return;
    node.body = Parser.parseLazyBody(node);
    Compiler(lazy.script.source).compileLazy(node, _kind, _name, template);
  }
}
