import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/idb/idb_data.dart';
import 'package:fluffy_js/src/dom/idb/idb_key.dart';
import 'package:fluffy_js/src/dom/idb/idb_objects.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Thrown by an operation that runs when its request is processed, to fail
/// the request with a DOMException of that name.
final class IdbFailure implements Exception {
  const IdbFailure(this.name, this.message);

  final String name;
  final String message;
}

/// The databases of one page and the helpers the IndexedDB objects share:
/// converting keys, reading key paths, firing events and scheduling tasks.
final class IdbRuntime {
  IdbRuntime(this.ctx, this.targets, this.exceptions);

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;

  final Map<String, IdbHandle> databases = {};

  late final JsObject requestProto;
  late final JsObject databaseProto;
  late final JsObject transactionProto;
  late final JsObject storeProto;
  late final JsObject indexProto;
  late final JsObject cursorProto;
  late final JsObject cursorValueProto;
  late final JsObject rangeProto;

  Interpreter get vm => ctx.vm;

  /// Runs [action] as its own task, after the current one.
  void schedule(void Function() action) => ctx.schedule?.call(action, 0);

  // ───────────── errors ─────────────

  JsErrorObject domError(String name, String message) =>
      exceptions.make(name, message);

  /// An error to throw from a method call.
  JsThrow thrown(String name, String message) =>
      JsThrow(domError(name, message));

  // ───────────── keys ─────────────

  /// The key [value] stands for, or `null` when it is not a valid key.
  IdbKey? toKey(Object? value) => switch (value) {
    final num number when number.isNaN => null,
    final num number => IdbNumber(number.toDouble()),
    final JsDate date when date.millis.isNaN => null,
    final JsDate date => IdbDate(date.millis),
    final String text => IdbString(text),
    final JsArray array => _arrayKey(array),
    _ => null,
  };

  IdbKey? _arrayKey(JsArray array) {
    final items = <IdbKey>[];
    for (final item in array.values) {
      final key = toKey(item);
      if (key == null) return null;
      items.add(key);
    }
    return IdbArray(items);
  }

  /// [value] as a key, or a thrown `DataError`.
  IdbKey requireKey(Object? value) {
    final key = toKey(value);
    if (key != null) return key;
    throw thrown(
      'DataError',
      'The parameter is not a valid key.',
    );
  }

  Object? keyToJs(IdbKey key) => switch (key) {
    IdbNumber(:final value) => _number(value),
    IdbString(:final value) => value,
    IdbDate(:final millis) => vm.construct(vm.globalObject.lookup('Date'), [
      _number(millis),
    ]),
    IdbArray(:final items) => vm.newArray([
      for (final item in items) keyToJs(item),
    ]),
  };

  Object _number(double value) {
    final whole = value == value.truncateToDouble() && value.abs() < 9e15;
    return switch (whole) {
      true => value.toInt(),
      false => value,
    };
  }

  /// The range a query argument stands for: a key range, a key, or none.
  IdbRange? toRange(Object? value) {
    if (value == null || identical(value, undefined)) return null;
    if (value is JsIdbKeyRange) return value.range;
    return IdbRange.only(requireKey(value));
  }

  // ───────────── key paths ─────────────

  /// Validates a `keyPath` argument: `null`, a string or an array of strings.
  Object? parseKeyPath(Object? value) {
    switch (value) {
      case null:
        return null;
      case final String path:
        if (!_isKeyPath(path)) throw _badKeyPath(path);
        return path;
      case final JsArray array:
        final paths = <String>[];
        for (final item in array.values) {
          final path = vm.toStringValue(item);
          if (!_isKeyPath(path) || path.isEmpty) throw _badKeyPath(path);
          paths.add(path);
        }
        if (paths.isEmpty) throw _badKeyPath('');
        return paths;
      default:
        if (identical(value, undefined)) return null;
        final path = vm.toStringValue(value);
        if (!_isKeyPath(path)) throw _badKeyPath(path);
        return path;
    }
  }

  JsThrow _badKeyPath(String path) => thrown(
    'SyntaxError',
    "The keyPath argument contains an invalid key path: '$path'.",
  );

  static final RegExp _identifier = RegExp(r'^[A-Za-z_$][\w$]*$');

  bool _isKeyPath(String path) =>
      path.isEmpty || path.split('.').every(_identifier.hasMatch);

  /// The key path as script sees it.
  Object? keyPathToJs(Object? keyPath) => switch (keyPath) {
    final List<String> paths => vm.newArray([...paths]),
    _ => keyPath,
  };

  /// The property of [value] at [path], or [missing].
  Object? valueAtPath(Object? value, String path) {
    if (path.isEmpty) return value;
    var current = value;
    for (final segment in path.split('.')) {
      switch (current) {
        case final String text when segment == 'length':
          current = text.length;
        case final JsArray array when segment == 'length':
          current = array.list.length;
        case final JsObject object:
          final found = object.lookup(segment);
          if (identical(found, missing)) return missing;
          current = switch (found) {
            Accessor() => vm.getProp(object, segment),
            _ => found,
          };
        default:
          return missing;
      }
    }
    return current;
  }

  /// The key [value] has at [keyPath], or `null` when it has none.
  IdbKey? keyFromPath(Object? value, Object keyPath) {
    if (keyPath is List<String>) {
      final items = <IdbKey>[];
      for (final path in keyPath) {
        final found = valueAtPath(value, path);
        final key = identical(found, missing) ? null : toKey(found);
        if (key == null) return null;
        items.add(key);
      }
      return IdbArray(items);
    }
    final found = valueAtPath(value, keyPath as String);
    if (identical(found, missing)) return null;
    return toKey(found);
  }

  /// Sets the property of [value] at [path] to [key], creating objects on the
  /// way. Returns whether it could.
  bool injectKey(Object? value, String path, IdbKey key) {
    if (value is! JsObject) return false;
    final segments = path.split('.');
    var holder = value;
    for (final segment in segments.take(segments.length - 1)) {
      final next = holder.lookup(segment);
      if (next is JsObject) {
        holder = next;
        continue;
      }
      if (!identical(next, missing)) return false;
      final created = vm.newObject();
      holder.put(segment, created);
      holder = created;
    }
    holder.put(segments.last, keyToJs(key));
    return true;
  }

  /// The keys an index holds for [value]: none, one, or one per distinct
  /// element of an array for a multi-entry index.
  List<IdbKey> indexKeys(IdbIndexData index, Object? value) {
    final path = index.keyPath;
    if (path is String && index.multiEntry) {
      final found = valueAtPath(value, path);
      if (found is JsArray) {
        final keys = <IdbKey>[];
        for (final item in found.values) {
          final key = toKey(item);
          if (key == null) continue;
          if (keys.any((known) => IdbKey.compare(known, key) == 0)) continue;
          keys.add(key);
        }
        return keys;
      }
    }
    final key = keyFromPath(value, path);
    if (key == null) return const [];
    return [key];
  }

  /// The entries of [index] (or of the store when `null`) inside [range],
  /// sorted by key and then primary key.
  List<IdbEntry> entries(
    IdbStoreData store,
    IdbIndexData? index,
    IdbRange? range,
  ) {
    if (index == null) {
      return [
        for (final record in store.inRange(range)) IdbEntry(record.key, record),
      ];
    }
    final found = <IdbEntry>[
      for (final record in store.records)
        for (final key in indexKeys(index, record.value))
          if (range == null || range.includes(key)) IdbEntry(key, record),
    ];
    found.sort((a, b) {
      final byKey = IdbKey.compare(a.key, b.key);
      if (byKey != 0) return byKey;
      return IdbKey.compare(a.record.key, b.record.key);
    });
    return found;
  }

  /// A deep copy of [value], as the structured clone algorithm makes.
  Object? clone(Object? value) {
    final function = vm.globalObject.lookup('structuredClone');
    if (function is! JsFunction) return value;
    return vm.callFunction(function, undefined, [value]);
  }

  // ───────────── events ─────────────

  /// Fires [name] at [target] and then at each of [path] while the event
  /// still bubbles. The event keeps [target] as its target throughout.
  bool fire(
    JsEventTarget target,
    String name, {
    bool bubbles = false,
    bool cancelable = false,
    String eventClass = 'Event',
    Map<String, Object?> properties = const {},
    List<JsEventTarget> path = const [],
  }) {
    final event = targets.make(
      name,
      eventClass: eventClass,
      bubbles: bubbles,
      cancelable: cancelable,
      properties: properties,
    );
    targets.dispatch(target, event);
    if (bubbles) {
      for (final next in path) {
        if (event.propagationStopped) break;
        targets.dispatch(next, event, origin: target);
      }
    }
    return !event.defaultPrevented;
  }

  /// The script object of [store] inside [transaction], the same one each time.
  JsIdbObjectStore storeFor(JsIdbTransaction transaction, IdbStoreData store) {
    final known = transaction.storeObjects[store.name];
    if (known is JsIdbObjectStore && identical(known.store, store)) {
      return known;
    }
    final made = JsIdbObjectStore(storeProto, store, transaction);
    transaction.storeObjects[store.name] = made;
    return made;
  }

  /// The `{name, version}` records `indexedDB.databases()` lists.
  List<Object?> describeDatabases() => [
    for (final handle in databases.values)
      if (handle.data.version > 0)
        vm.newObject()
          ..put('name', handle.data.name)
          ..put('version', handle.data.version),
  ];

  /// A `DOMStringList`-like array of [names].
  JsArray stringList(Iterable<String> names) {
    final list = vm.newArray([...names]);
    vm.method(list, 'contains', (_, args) {
      return names.contains(vm.toStringValue(argAt(args, 0)));
    }, arity: 1);
    vm.method(list, 'item', (_, args) {
      final index = vm.toInteger(argAt(args, 0));
      final all = names.toList();
      if (index < 0 || index >= all.length) return null;
      return all[index];
    }, arity: 1);
    list.nonEnumerable = {'contains', 'item'};
    return list;
  }
}
