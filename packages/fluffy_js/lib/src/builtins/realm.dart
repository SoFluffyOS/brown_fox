import 'package:fluffy_js/src/builtins/array.dart';
import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/core.dart';
import 'package:fluffy_js/src/builtins/date.dart';
import 'package:fluffy_js/src/builtins/json.dart';
import 'package:fluffy_js/src/builtins/number.dart';
import 'package:fluffy_js/src/builtins/regexp.dart';
import 'package:fluffy_js/src/builtins/string.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';

extension Realm on Interpreter {
  /// Installs the standard library: Object, Function, Array, String, Number,
  /// Boolean, Symbol, Math, JSON, Error types, Promise, Map, Set, RegExp,
  /// Date and `console`.
  void installBuiltins() {
    installCore();
    installArray();
    installString();
    installNumber();
    installJson();
    installRegExp();
    installCollections();
    installPromise();
    installDate();
  }
}
