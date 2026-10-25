import 'package:fluffy_js/src/builtins/array.dart';
import 'package:fluffy_js/src/builtins/atomics.dart';
import 'package:fluffy_js/src/builtins/bigint.dart';
import 'package:fluffy_js/src/builtins/collections.dart';
import 'package:fluffy_js/src/builtins/core.dart';
import 'package:fluffy_js/src/builtins/date.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/inspect.dart';
import 'package:fluffy_js/src/builtins/intl.dart';
import 'package:fluffy_js/src/builtins/json.dart';
import 'package:fluffy_js/src/builtins/modern.dart';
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
  void installBuiltins() => PendingFill.whileSetting(_installAll);

  void _installAll() {
    installCore();
    installArray();
    installTypedArrays();
    installAtomics();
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
    installModern();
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
    generatorProto.put('@@toStringTag', 'Generator');

    JsAsyncGenerator asyncSelf(Object? thisValue) {
      if (thisValue is JsAsyncGenerator) return thisValue;
      throwError('TypeError', 'next method called on incompatible receiver');
    }

    for (final (name, mode) in const [
      ('next', 0),
      ('throw', 1),
      ('return', 2),
    ]) {
      method(
        asyncGeneratorProto,
        name,
        (thisValue, args) => asyncGeneratorEnqueue(
          asyncSelf(thisValue),
          mode,
          argument(args),
        ),
        arity: 1,
      );
    }
    method(asyncGeneratorProto, '@@asyncIterator', (thisValue, _) => thisValue);

    JsObject stepResult(Object? value, bool done) => newObject()
      ..put('value', value)
      ..put('done', done);

    // `yield*` asks this for the iterator it delegates to.
    method(globalObject, '*syncIterator', (_, args) {
      final source = argument(args);
      if (isNullish(source)) {
        throwError('TypeError', 'undefined is not iterable');
      }
      final syncMethod = getProp(source, '@@iterator');
      if (syncMethod is! JsFunction) {
        throwError(
          'TypeError',
          '${inspect(source, top: false)} is not iterable',
        );
      }
      return callFunction(syncMethod, source, const []);
    });

    // `for await` asks this for an async iterator of whatever it loops over.
    method(globalObject, '*asyncIterator', (_, args) {
      final source = argument(args);
      final asyncMethod = getProp(source, '@@asyncIterator');
      if (asyncMethod is JsFunction) {
        return callFunction(asyncMethod, source, const []);
      }
      final syncMethod = getProp(source, '@@iterator');
      if (syncMethod is! JsFunction) {
        throwError(
          'TypeError',
          '${inspect(source, top: false)} is not async iterable',
        );
      }
      final inner = callFunction(syncMethod, source, const []);
      final wrapper = newObject();
      method(wrapper, 'next', (_, nextArgs) {
        final next = getProp(inner, 'next');
        final step = callFunction(next, inner, nextArgs);
        final finished = toBoolean(getProp(step, 'done'));
        final promise = newPromise();
        promiseThen(
          promiseResolveValue(getProp(step, 'value')),
          makeNative('', (_, values) {
            resolvePromise(
              promise,
              stepResult(argument(values), finished),
            );
            return undefined;
          }),
          makeNative('', (_, reasons) {
            rejectPromise(promise, argument(reasons));
            return undefined;
          }),
        );
        return promise;
      });
      method(wrapper, 'return', (_, returnArgs) {
        final close = getProp(inner, 'return');
        if (close is JsFunction) callFunction(close, inner, returnArgs);
        return promiseResolveValue(
          stepResult(argument(returnArgs), true),
        );
      });
      return wrapper;
    });
    globalObject.nonEnumerable = {
      ...?globalObject.nonEnumerable,
      '*asyncIterator',
      '*syncIterator',
    };
    asyncGeneratorProto.put('@@toStringTag', 'AsyncGenerator');
  }
}
