import 'package:fluffy_js/src/builtins/array.dart';
import 'package:fluffy_js/src/builtins/bigint.dart';
import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/core.dart';
import 'package:fluffy_js/src/builtins/date.dart';
import 'package:fluffy_js/src/builtins/intl.dart';
import 'package:fluffy_js/src/builtins/json.dart';
import 'package:fluffy_js/src/builtins/number.dart';
import 'package:fluffy_js/src/builtins/proxy.dart';
import 'package:fluffy_js/src/builtins/regexp.dart';
import 'package:fluffy_js/src/builtins/string.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension Realm on Interpreter {
  /// Installs the standard library: Object, Function, Array, String, Number,
  /// Boolean, Symbol, Math, JSON, Error types, Promise, Map, Set, RegExp,
  /// Date and `console`.
  void installBuiltins() {
    installCore();
    installArray();
    installTypedArrays();
    installProxy();
    installString();
    installNumber();
    installBigInt();
    installJson();
    installRegExp();
    installCollections();
    installPromise();
    installDate();
    installIntl();
    installGenerators();
  }

  /// `next`, `return`, `throw` and the iterator protocol for generator
  /// objects.
  void installGenerators() {
    JsGenerator self(Object? thisValue) {
      if (thisValue is JsGenerator) return thisValue;
      throwError('TypeError', 'next method called on incompatible receiver');
    }

    Object? argument(List<Object?> args) => switch (args.isEmpty) {
      true => undefined,
      false => args.first,
    };

    method(
      generatorProto,
      'next',
      (thisValue, args) => resumeGenerator(self(thisValue), argument(args), 0),
      arity: 1,
    );
    method(
      generatorProto,
      'throw',
      (thisValue, args) => resumeGenerator(self(thisValue), argument(args), 1),
      arity: 1,
    );
    method(
      generatorProto,
      'return',
      (thisValue, args) => resumeGenerator(self(thisValue), argument(args), 2),
      arity: 1,
    );
    method(generatorProto, '@@iterator', (thisValue, _) => thisValue);
  }
}
