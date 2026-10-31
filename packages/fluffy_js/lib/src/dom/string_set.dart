import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A set of strings script reads and edits, as `CustomStateSet` and
/// `ViewTransitionTypeSet` are: the members of a set-like interface.
final class JsStringSet extends JsObject {
  JsStringSet(super.proto, this.names, this.interfaceName, [this.onChange]);

  /// The names in the order they were added.
  final Set<String> names;
  final String interfaceName;

  /// Called after an edit that changed [names].
  final void Function()? onChange;

  @override
  String get className => interfaceName;
}

/// Defines `size`, `has`, `add`, `delete`, `clear`, `values`, `keys`,
/// `entries`, `forEach` and the iterator on [proto]; its objects are
/// [JsStringSet]s.
void installStringSetMembers(Interpreter vm, JsObject proto, String name) {
  JsStringSet self(Object? thisValue) {
    if (thisValue is JsStringSet && thisValue.interfaceName == name) {
      return thisValue;
    }
    vm.throwError('TypeError', 'Illegal invocation');
  }

  vm.accessor(proto, 'size', (thisValue, _) => self(thisValue).names.length);
  vm.method(proto, 'has', (thisValue, args) {
    return self(thisValue).names.contains(vm.toStringValue(argAt(args, 0)));
  }, arity: 1);
  // Chrome's `add` gives back nothing, where set-like interfaces give the set.
  vm.method(proto, 'add', (thisValue, args) {
    final set = self(thisValue);
    if (set.names.add(vm.toStringValue(argAt(args, 0)))) set.onChange?.call();
    return undefined;
  }, arity: 1);
  vm.method(proto, 'delete', (thisValue, args) {
    final set = self(thisValue);
    final removed = set.names.remove(vm.toStringValue(argAt(args, 0)));
    if (removed) set.onChange?.call();
    return removed;
  }, arity: 1);
  vm.method(proto, 'clear', (thisValue, _) {
    final set = self(thisValue);
    if (set.names.isEmpty) return undefined;
    set.names.clear();
    set.onChange?.call();
    return undefined;
  });
  vm.method(proto, 'values', (thisValue, _) {
    return vm.listIterator(self(thisValue).names.toList());
  });
  vm.alias(proto, 'keys', 'values');
  vm.alias(proto, '@@iterator', 'values');
  vm.method(proto, 'entries', (thisValue, _) {
    return vm.listIterator([
      for (final value in self(thisValue).names) vm.newArray([value, value]),
    ]);
  });
  vm.method(proto, 'forEach', (thisValue, args) {
    final set = self(thisValue);
    final callback = argAt(args, 0);
    if (callback is! JsFunction) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'forEach' on '$name': "
            'The callback provided as parameter 1 is not a function.',
      );
    }
    for (final value in set.names.toList()) {
      vm.call3(callback, argAt(args, 1), value, value, set);
    }
    return undefined;
  }, arity: 1);
  proto.nonEnumerable = {...?proto.nonEnumerable, 'keys', '@@iterator'};
}
