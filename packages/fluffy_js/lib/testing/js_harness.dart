import 'package:fluffy_js/fluffy_js.dart';

/// A ready interpreter with the standard library and a console buffer.
final class JsHarness {
  JsHarness() {
    Interpreter.checkFrames = true;
    vm
      ..installBuiltins()
      ..onConsole = (level, text) => logs.add(text);
  }

  final Interpreter vm = Interpreter();
  final List<String> logs = [];

  /// Runs [source] and returns the value of the global `result`.
  Object? run(String source) {
    vm.runScript(source);
    vm.runMicrotasks();
    final value = vm.globalObject.lookup('result');
    if (identical(value, missing)) return undefined;
    return value;
  }

  /// Runs [source] and returns [vm.inspect] of `result`.
  String show(String source) => vm.inspect(run(source), top: false);
}
