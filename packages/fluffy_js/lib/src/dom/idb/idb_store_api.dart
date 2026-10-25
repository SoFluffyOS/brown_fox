import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/idb/idb_data.dart';
import 'package:fluffy_js/src/dom/idb/idb_key.dart';
import 'package:fluffy_js/src/dom/idb/idb_objects.dart';
import 'package:fluffy_js/src/dom/idb/idb_runtime.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What a query method reads: an object store or one of its indexes.
final class _Source {
  const _Source(this.store, this.index, this.object);

  final JsIdbObjectStore store;
  final JsIdbIndex? index;
  final JsObject object;

  IdbIndexData? get data => index?.index;
}

/// `IDBObjectStore`, `IDBIndex` and the cursors over them.
final class IdbStoreApi {
  IdbStoreApi(this.runtime);

  final IdbRuntime runtime;

  Interpreter get vm => runtime.vm;

  void install() {
    vm
      ..fillOnFirstUse([runtime.storeProto], _store)
      ..fillOnFirstUse([runtime.indexProto], _index)
      ..fillOnFirstUse([
        runtime.cursorProto,
        runtime.cursorValueProto,
      ], _cursor);
  }

  // ───────────── shared ─────────────

  JsIdbRequest _enqueue(_Source source, Object? Function() run) {
    final transaction = source.store.transaction;
    final request = JsIdbRequest(
      runtime.requestProto,
      source: source.object,
      transaction: transaction,
    );
    transaction.enqueue(request, run);
    return request;
  }

  /// The range a method that needs a key or range was given.
  IdbRange _required(Object? value) {
    final range = runtime.toRange(value);
    if (range != null) return range;
    throw runtime.thrown('DataError', 'The parameter is not a valid key.');
  }

  void _requireWritable(JsIdbTransaction transaction, String method) {
    if (transaction.canWrite) return;
    throw runtime.thrown(
      'ReadOnlyError',
      "Failed to execute '$method' on 'IDBObjectStore': The transaction is read-only.",
    );
  }

  int _limit(Object? value) => switch (value) {
    null => 0,
    final num count when count > 0 => count.toInt(),
    _ => 0,
  };

  Object? _get(_Source source, List<Object?> args, {required bool keyOnly}) {
    final range = _required(argAt(args, 0));
    return _enqueue(source, () {
      final found = runtime.entries(source.store.store, source.data, range);
      if (found.isEmpty) return undefined;
      final record = found.first.record;
      return switch (keyOnly) {
        true => runtime.keyToJs(record.key),
        false => runtime.clone(record.value),
      };
    });
  }

  Object? _getAll(_Source source, List<Object?> args, {required bool keyOnly}) {
    final range = runtime.toRange(argAt(args, 0));
    final limit = _limit(argAt(args, 1));
    return _enqueue(source, () {
      final found = runtime.entries(source.store.store, source.data, range);
      final taken = switch (limit > 0 && limit < found.length) {
        true => found.take(limit),
        false => found,
      };
      return vm.newArray([
        for (final entry in taken)
          switch (keyOnly) {
            true => runtime.keyToJs(entry.record.key),
            false => runtime.clone(entry.record.value),
          },
      ]);
    });
  }

  Object? _count(_Source source, List<Object?> args) {
    final range = runtime.toRange(argAt(args, 0));
    return _enqueue(
      source,
      () => runtime.entries(source.store.store, source.data, range).length,
    );
  }

  // ───────────── object store ─────────────

  JsIdbObjectStore _self(Object? value) {
    if (value is JsIdbObjectStore) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  _Source _ofStore(Object? value) {
    final store = _self(value);
    return _Source(store, null, store);
  }

  void _store() {
    final proto = runtime.storeProto;
    vm.accessor(proto, 'name', (thisValue, _) => _self(thisValue).store.name);
    vm.accessor(
      proto,
      'keyPath',
      (thisValue, _) => runtime.keyPathToJs(_self(thisValue).store.keyPath),
    );
    vm.accessor(
      proto,
      'autoIncrement',
      (thisValue, _) => _self(thisValue).store.autoIncrement,
    );
    vm.accessor(
      proto,
      'transaction',
      (thisValue, _) => _self(thisValue).transaction,
    );
    vm.accessor(proto, 'indexNames', (thisValue, _) {
      final names = _self(thisValue).store.indexes.keys.toList()..sort();
      return runtime.stringList(names);
    });
    vm.method(
      proto,
      'add',
      (thisValue, args) => _write(_self(thisValue), args, overwrite: false),
      arity: 1,
    );
    vm.method(
      proto,
      'put',
      (thisValue, args) => _write(_self(thisValue), args, overwrite: true),
      arity: 1,
    );
    vm.method(
      proto,
      'get',
      (thisValue, args) => _get(_ofStore(thisValue), args, keyOnly: false),
      arity: 1,
    );
    vm.method(
      proto,
      'getKey',
      (thisValue, args) => _get(_ofStore(thisValue), args, keyOnly: true),
      arity: 1,
    );
    vm.method(
      proto,
      'getAll',
      (thisValue, args) => _getAll(_ofStore(thisValue), args, keyOnly: false),
    );
    vm.method(
      proto,
      'getAllKeys',
      (thisValue, args) => _getAll(_ofStore(thisValue), args, keyOnly: true),
    );
    vm.method(
      proto,
      'count',
      (thisValue, args) => _count(_ofStore(thisValue), args),
    );
    vm.method(proto, 'delete', (thisValue, args) {
      final self = _self(thisValue);
      _requireWritable(self.transaction, 'delete');
      final range = _required(argAt(args, 0));
      return _enqueue(_ofStore(self), () {
        self.transaction.willWrite(self.store);
        self.store.remove(range);
        return undefined;
      });
    }, arity: 1);
    vm.method(proto, 'clear', (thisValue, _) {
      final self = _self(thisValue);
      _requireWritable(self.transaction, 'clear');
      return _enqueue(_ofStore(self), () {
        self.transaction.willWrite(self.store);
        self.store.remove(null);
        return undefined;
      });
    });
    vm.method(
      proto,
      'openCursor',
      (thisValue, args) =>
          _openCursor(_ofStore(thisValue), args, keyOnly: false),
    );
    vm.method(
      proto,
      'openKeyCursor',
      (thisValue, args) =>
          _openCursor(_ofStore(thisValue), args, keyOnly: true),
    );
    vm.method(proto, 'createIndex', _createIndex, arity: 2);
    vm.method(proto, 'deleteIndex', (thisValue, args) {
      final self = _self(thisValue);
      _requireUpgrade(self, 'deleteIndex');
      final name = vm.toStringValue(argAt(args, 0));
      if (!self.store.indexes.containsKey(name)) {
        throw runtime.thrown(
          'NotFoundError',
          "Failed to execute 'deleteIndex' on 'IDBObjectStore': The specified index was not found.",
        );
      }
      self.transaction.willWrite(self.store);
      self.store.indexes.remove(name);
      return undefined;
    }, arity: 1);
    vm.method(proto, 'index', (thisValue, args) {
      final self = _self(thisValue);
      final name = vm.toStringValue(argAt(args, 0));
      final index = self.store.indexes[name];
      if (index == null) {
        throw runtime.thrown(
          'NotFoundError',
          "Failed to execute 'index' on 'IDBObjectStore': The specified index was not found.",
        );
      }
      return JsIdbIndex(runtime.indexProto, index, self);
    }, arity: 1);
  }

  void _requireUpgrade(JsIdbObjectStore store, String method) {
    final transaction = store.transaction;
    if (transaction.isUpgrade && !transaction.finished) return;
    throw runtime.thrown(
      'InvalidStateError',
      "Failed to execute '$method' on 'IDBObjectStore': The database is not running a version change transaction.",
    );
  }

  Object? _createIndex(Object? thisValue, List<Object?> args) {
    final self = _self(thisValue);
    _requireUpgrade(self, 'createIndex');
    final name = vm.toStringValue(argAt(args, 0));
    final keyPath = runtime.parseKeyPath(argAt(args, 1));
    if (keyPath == null) {
      throw runtime.thrown(
        'SyntaxError',
        "Failed to execute 'createIndex' on 'IDBObjectStore': The keyPath argument is not a valid key path.",
      );
    }
    final options = argAt(args, 2);
    bool flag(String option) => switch (options) {
      final JsObject object => vm.toBoolean(vm.getProp(object, option)),
      _ => false,
    };
    final multiEntry = flag('multiEntry');
    if (multiEntry && keyPath is List<String>) {
      throw runtime.thrown(
        'InvalidAccessError',
        "Failed to execute 'createIndex' on 'IDBObjectStore': The keyPath argument was an array and the multiEntry option is true.",
      );
    }
    if (self.store.indexes.containsKey(name)) {
      throw runtime.thrown(
        'ConstraintError',
        "Failed to execute 'createIndex' on 'IDBObjectStore': An index with the specified name already exists.",
      );
    }
    final index = IdbIndexData(
      name,
      keyPath,
      unique: flag('unique'),
      multiEntry: multiEntry,
    );
    self.transaction.willWrite(self.store);
    self.store.indexes[name] = index;
    return JsIdbIndex(runtime.indexProto, index, self);
  }

  // ───────────── writing ─────────────

  Object? _write(
    JsIdbObjectStore self,
    List<Object?> args, {
    required bool overwrite,
  }) {
    final method = switch (overwrite) {
      true => 'put',
      false => 'add',
    };
    _requireWritable(self.transaction, method);
    final store = self.store;
    final keyArgument = argAt(args, 1);
    final hasKey = !identical(keyArgument, undefined);
    final path = store.keyPath;
    if (path != null && hasKey) {
      throw runtime.thrown(
        'DataError',
        "Failed to execute '$method' on 'IDBObjectStore': The object store uses in-line keys and the key parameter was provided.",
      );
    }
    if (path == null && !hasKey && !store.autoIncrement) {
      throw runtime.thrown(
        'DataError',
        "Failed to execute '$method' on 'IDBObjectStore': The object store uses out-of-line keys and has no key generator and the key parameter was not provided.",
      );
    }
    final explicit = switch (hasKey) {
      true => runtime.requireKey(keyArgument),
      false => null,
    };
    final value = runtime.clone(argAt(args, 0));
    if (path != null && runtime.keyFromPath(value, path) == null) {
      final canGenerate = store.autoIncrement && path is String;
      if (!canGenerate || value is! JsObject) {
        throw runtime.thrown(
          'DataError',
          "Failed to execute '$method' on 'IDBObjectStore': Evaluating the object store's key path did not yield a value.",
        );
      }
    }
    return _enqueue(
      _ofStore(self),
      () => _apply(self, value, explicit, overwrite: overwrite),
    );
  }

  /// Stores [value] when its request is processed and returns its key.
  Object? _apply(
    JsIdbObjectStore self,
    Object? value,
    IdbKey? explicit, {
    required bool overwrite,
  }) {
    final store = self.store;
    final path = store.keyPath;
    var key =
        explicit ?? (path == null ? null : runtime.keyFromPath(value, path));
    if (key == null) {
      key = IdbNumber(store.nextKey.toDouble());
      if (path is String) runtime.injectKey(value, path, key);
    }
    if (key is IdbNumber && store.autoIncrement && key.value >= store.nextKey) {
      store.nextKey = key.value.floor() + 1;
    }
    if (!overwrite && store.recordFor(key) != null) {
      throw const IdbFailure(
        'ConstraintError',
        'Unable to add key to the object store: a record with that key already exists.',
      );
    }
    _checkUnique(store, key, value);
    self.transaction.willWrite(store);
    store.store(IdbRecord(key, value));
    return runtime.keyToJs(key);
  }

  void _checkUnique(IdbStoreData store, IdbKey key, Object? value) {
    for (final index in store.indexes.values) {
      if (!index.unique) continue;
      final added = runtime.indexKeys(index, value);
      if (added.isEmpty) continue;
      for (final record in store.records) {
        if (IdbKey.compare(record.key, key) == 0) continue;
        final held = runtime.indexKeys(index, record.value);
        final clash = held.any(
          (known) => added.any((fresh) => IdbKey.compare(known, fresh) == 0),
        );
        if (clash) {
          throw IdbFailure(
            'ConstraintError',
            "Unable to add key to index '${index.name}': at least one key does not satisfy the uniqueness requirements.",
          );
        }
      }
    }
  }

  // ───────────── index ─────────────

  JsIdbIndex _selfIndex(Object? value) {
    if (value is JsIdbIndex) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  _Source _ofIndex(Object? value) {
    final index = _selfIndex(value);
    return _Source(index.owner, index, index);
  }

  void _index() {
    final proto = runtime.indexProto;
    vm.accessor(
      proto,
      'name',
      (thisValue, _) => _selfIndex(thisValue).index.name,
    );
    vm.accessor(
      proto,
      'keyPath',
      (thisValue, _) =>
          runtime.keyPathToJs(_selfIndex(thisValue).index.keyPath),
    );
    vm.accessor(
      proto,
      'unique',
      (thisValue, _) => _selfIndex(thisValue).index.unique,
    );
    vm.accessor(
      proto,
      'multiEntry',
      (thisValue, _) => _selfIndex(thisValue).index.multiEntry,
    );
    vm.accessor(
      proto,
      'objectStore',
      (thisValue, _) => _selfIndex(thisValue).owner,
    );
    vm.method(
      proto,
      'get',
      (thisValue, args) => _get(_ofIndex(thisValue), args, keyOnly: false),
      arity: 1,
    );
    vm.method(
      proto,
      'getKey',
      (thisValue, args) => _get(_ofIndex(thisValue), args, keyOnly: true),
      arity: 1,
    );
    vm.method(
      proto,
      'getAll',
      (thisValue, args) => _getAll(_ofIndex(thisValue), args, keyOnly: false),
    );
    vm.method(
      proto,
      'getAllKeys',
      (thisValue, args) => _getAll(_ofIndex(thisValue), args, keyOnly: true),
    );
    vm.method(
      proto,
      'count',
      (thisValue, args) => _count(_ofIndex(thisValue), args),
    );
    vm.method(
      proto,
      'openCursor',
      (thisValue, args) =>
          _openCursor(_ofIndex(thisValue), args, keyOnly: false),
    );
    vm.method(
      proto,
      'openKeyCursor',
      (thisValue, args) =>
          _openCursor(_ofIndex(thisValue), args, keyOnly: true),
    );
  }

  // ───────────── cursors ─────────────

  JsIdbCursor _selfCursor(Object? value) {
    if (value is JsIdbCursor) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  Object? _openCursor(
    _Source source,
    List<Object?> args, {
    required bool keyOnly,
  }) {
    final range = runtime.toRange(argAt(args, 0));
    final direction = switch (argAt(args, 1)) {
      final String text => text,
      _ => 'next',
    };
    const known = {'next', 'nextunique', 'prev', 'prevunique'};
    if (!known.contains(direction)) {
      vm.throwError(
        'TypeError',
        "The provided value '$direction' is not a valid enum value of type IDBCursorDirection.",
      );
    }
    final transaction = source.store.transaction;
    final request = JsIdbRequest(
      runtime.requestProto,
      source: source.object,
      transaction: transaction,
    );
    transaction.enqueue(request, () {
      final cursor = JsIdbCursor(
        switch (keyOnly) {
          true => runtime.cursorProto,
          false => runtime.cursorValueProto,
        },
        source.store,
        source.index,
        request,
        _ordered(
          runtime.entries(source.store.store, source.data, range),
          direction,
        ),
        direction,
        keyOnly: keyOnly,
      );
      return _step(cursor, 1);
    });
    return request;
  }

  /// [found] in the order [direction] walks it, one entry per key for the
  /// `unique` directions.
  List<IdbEntry> _ordered(List<IdbEntry> found, String direction) {
    final reverse = direction.startsWith('prev');
    final ordered = switch (reverse) {
      true => found.reversed.toList(),
      false => found,
    };
    if (!direction.endsWith('unique')) return ordered;
    final unique = <IdbEntry>[];
    for (final entry in ordered) {
      final repeats =
          unique.isNotEmpty && IdbKey.compare(unique.last.key, entry.key) == 0;
      if (!repeats) {
        unique.add(entry);
        continue;
      }
      // Walking backwards, the first of a key's entries to report is the one
      // with the lowest primary key, which comes last in reverse order.
      if (reverse) unique[unique.length - 1] = entry;
    }
    return unique;
  }

  /// Moves [cursor] on by [steps] entries, or to the first entry at or past
  /// [toKey] (and [toPrimary]). Returns the cursor, or `null` at the end.
  Object? _step(
    JsIdbCursor cursor,
    int steps, {
    IdbKey? toKey,
    IdbKey? toPrimary,
  }) {
    final store = cursor.owner.store;
    final forward = !cursor.direction.startsWith('prev');
    var remaining = steps;
    var position = cursor.position;
    while (remaining > 0) {
      position++;
      if (position >= cursor.entries.length) break;
      final entry = cursor.entries[position];
      if (store.recordFor(entry.record.key) == null) continue;
      final reached = switch (toKey) {
        null => true,
        final key => _reached(entry, key, toPrimary, forward),
      };
      if (reached) remaining--;
    }
    if (position >= cursor.entries.length) {
      cursor
        ..position = cursor.entries.length
        ..valueSnapshot = null;
      return null;
    }
    cursor.position = position;
    final fresh = store.recordFor(cursor.entries[position].record.key);
    cursor.valueSnapshot = switch ((cursor.keyOnly, fresh)) {
      (false, final IdbRecord record) => runtime.clone(record.value),
      _ => undefined,
    };
    return cursor;
  }

  bool _reached(IdbEntry entry, IdbKey key, IdbKey? primary, bool forward) {
    final order = IdbKey.compare(entry.key, key);
    final past = switch (forward) {
      true => order > 0,
      false => order < 0,
    };
    if (past) return true;
    if (order != 0) return false;
    if (primary == null) return true;
    final byPrimary = IdbKey.compare(entry.record.key, primary);
    return switch (forward) {
      true => byPrimary >= 0,
      false => byPrimary <= 0,
    };
  }

  void _requireHeld(JsIdbCursor cursor, String method) {
    if (cursor.current != null && cursor.request.done) return;
    throw runtime.thrown(
      'InvalidStateError',
      "Failed to execute '$method' on 'IDBCursor': The cursor is being iterated or has iterated past its end.",
    );
  }

  void _cursor() {
    final proto = runtime.cursorProto;
    vm.accessor(proto, 'source', (thisValue, _) {
      final cursor = _selfCursor(thisValue);
      return cursor.index ?? cursor.owner;
    });
    vm.accessor(
      proto,
      'direction',
      (thisValue, _) => _selfCursor(thisValue).direction,
    );
    vm.accessor(
      proto,
      'request',
      (thisValue, _) => _selfCursor(thisValue).request,
    );
    vm.accessor(proto, 'key', (thisValue, _) {
      final entry = _selfCursor(thisValue).current;
      if (entry == null) return undefined;
      return runtime.keyToJs(entry.key);
    });
    vm.accessor(proto, 'primaryKey', (thisValue, _) {
      final entry = _selfCursor(thisValue).current;
      if (entry == null) return undefined;
      return runtime.keyToJs(entry.record.key);
    });
    vm.accessor(runtime.cursorValueProto, 'value', (thisValue, _) {
      return _selfCursor(thisValue).valueSnapshot ?? undefined;
    });
    vm.method(proto, 'continue', (thisValue, args) {
      final cursor = _selfCursor(thisValue);
      _requireHeld(cursor, 'continue');
      final target = switch (argAt(args, 0)) {
        final value when identical(value, undefined) => null,
        final value => runtime.requireKey(value),
      };
      cursor.owner.transaction.enqueue(
        cursor.request,
        () => _step(cursor, 1, toKey: target),
      );
      return undefined;
    });
    vm.method(proto, 'continuePrimaryKey', (thisValue, args) {
      final cursor = _selfCursor(thisValue);
      _requireHeld(cursor, 'continuePrimaryKey');
      final key = runtime.requireKey(argAt(args, 0));
      final primary = runtime.requireKey(argAt(args, 1));
      cursor.owner.transaction.enqueue(
        cursor.request,
        () => _step(cursor, 1, toKey: key, toPrimary: primary),
      );
      return undefined;
    }, arity: 2);
    vm.method(proto, 'advance', (thisValue, args) {
      final cursor = _selfCursor(thisValue);
      final count = vm.toNumber(argAt(args, 0));
      if (count.isNaN || count < 1) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'advance' on 'IDBCursor': A count argument with value 0 (or less) was supplied.",
        );
      }
      _requireHeld(cursor, 'advance');
      cursor.owner.transaction.enqueue(
        cursor.request,
        () => _step(cursor, count.toInt()),
      );
      return undefined;
    }, arity: 1);
    vm.method(proto, 'update', (thisValue, args) {
      final cursor = _selfCursor(thisValue);
      _requireWritable(cursor.owner.transaction, 'update');
      _requireHeld(cursor, 'update');
      if (cursor.keyOnly) {
        throw runtime.thrown(
          'InvalidStateError',
          "Failed to execute 'update' on 'IDBCursor': The cursor is a key cursor.",
        );
      }
      final primary = cursor.current?.record.key;
      final value = runtime.clone(argAt(args, 0));
      final path = cursor.owner.store.keyPath;
      if (path != null && primary != null) {
        final inside = runtime.keyFromPath(value, path);
        if (inside == null || IdbKey.compare(inside, primary) != 0) {
          throw runtime.thrown(
            'DataError',
            "Failed to execute 'update' on 'IDBCursor': The effective object store key path value does not match the cursor's primary key.",
          );
        }
      }
      final request = JsIdbRequest(
        runtime.requestProto,
        source: cursor,
        transaction: cursor.owner.transaction,
      );
      cursor.owner.transaction.enqueue(request, () {
        final store = cursor.owner.store;
        cursor.owner.transaction.willWrite(store);
        if (primary != null) store.store(IdbRecord(primary, value));
        return switch (primary) {
          final IdbKey key => runtime.keyToJs(key),
          null => undefined,
        };
      });
      return request;
    }, arity: 1);
    vm.method(proto, 'delete', (thisValue, _) {
      final cursor = _selfCursor(thisValue);
      _requireWritable(cursor.owner.transaction, 'delete');
      _requireHeld(cursor, 'delete');
      final primary = cursor.current?.record.key;
      final request = JsIdbRequest(
        runtime.requestProto,
        source: cursor,
        transaction: cursor.owner.transaction,
      );
      cursor.owner.transaction.enqueue(request, () {
        final store = cursor.owner.store;
        cursor.owner.transaction.willWrite(store);
        if (primary != null) store.remove(IdbRange.only(primary));
        return undefined;
      });
      return request;
    });
  }
}
