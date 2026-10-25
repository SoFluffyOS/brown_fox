import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/idb/idb_data.dart';
import 'package:fluffy_js/src/dom/idb/idb_key.dart';
import 'package:fluffy_js/src/dom/idb/idb_objects.dart';
import 'package:fluffy_js/src/dom/idb/idb_runtime.dart';
import 'package:fluffy_js/src/dom/idb/idb_store_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `indexedDB` and the objects it hands out, over databases kept in memory
/// for the life of the page. Requests answer in later tasks through events,
/// as in a browser.
final class IdbApi {
  IdbApi(DomContext ctx, EventTargets targets, DomExceptionApi exceptions)
    : runtime = IdbRuntime(ctx, targets, exceptions);

  final IdbRuntime runtime;

  Interpreter get vm => runtime.vm;
  late final JsObject _openRequestProto;

  void install() {
    final targets = runtime.targets;
    runtime
      ..requestProto = _proto(targets.proto)
      ..databaseProto = _proto(targets.proto)
      ..transactionProto = _proto(targets.proto)
      ..storeProto = _proto(vm.objectProto)
      ..indexProto = _proto(vm.objectProto)
      ..cursorProto = _proto(vm.objectProto)
      ..rangeProto = _proto(vm.objectProto);
    runtime.cursorValueProto = _proto(runtime.cursorProto);
    _openRequestProto = _proto(runtime.requestProto);
    final factoryProto = _proto(vm.objectProto);
    for (final (name, proto) in [
      ('IDBFactory', factoryProto),
      ('IDBRequest', runtime.requestProto),
      ('IDBOpenDBRequest', _openRequestProto),
      ('IDBDatabase', runtime.databaseProto),
      ('IDBTransaction', runtime.transactionProto),
      ('IDBObjectStore', runtime.storeProto),
      ('IDBIndex', runtime.indexProto),
      ('IDBCursor', runtime.cursorProto),
      ('IDBCursorWithValue', runtime.cursorValueProto),
      ('IDBKeyRange', runtime.rangeProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
      proto.put('@@toStringTag', name);
      proto.nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
    }
    vm
      ..fillOnFirstUse([factoryProto], () => _factory(factoryProto))
      ..fillOnFirstUse([runtime.requestProto], _requests)
      ..fillOnFirstUse([runtime.databaseProto], _database)
      ..fillOnFirstUse([runtime.transactionProto], _transaction);
    if (vm.globalObject.lookup('IDBKeyRange') case final JsObject keyRange) {
      vm.fillOnFirstUse([runtime.rangeProto, keyRange], _keyRange);
    }
    IdbStoreApi(runtime).install();
    vm.globalObject.put('indexedDB', JsObject(factoryProto));
  }

  JsObject _proto(JsObject parent) =>
      JsObject(parent)..hidesFromEnumeration = true;

  // ───────────── factory ─────────────

  void _factory(JsObject proto) {
    vm.method(proto, 'open', (_, args) {
      final name = vm.toStringValue(argAt(args, 0));
      final version = _version(argAt(args, 1));
      final request = JsIdbRequest(_openRequestProto);
      runtime.schedule(() => _open(request, name, version));
      return request;
    }, arity: 1);
    vm.method(proto, 'deleteDatabase', (_, args) {
      final name = vm.toStringValue(argAt(args, 0));
      final request = JsIdbRequest(_openRequestProto);
      runtime.schedule(() => _delete(request, name));
      return request;
    }, arity: 1);
    vm.method(proto, 'databases', (_, _) {
      final promise = vm.newPromise();
      vm.resolvePromise(promise, vm.newArray(runtime.describeDatabases()));
      return promise;
    });
    vm.method(proto, 'cmp', (_, args) {
      final first = runtime.requireKey(argAt(args, 0));
      final second = runtime.requireKey(argAt(args, 1));
      return IdbKey.compare(first, second).sign;
    }, arity: 2);
  }

  int? _version(Object? raw) {
    if (identical(raw, undefined)) return null;
    final number = vm.toNumber(raw);
    if (number.isNaN || number < 1 || number > 9007199254740991) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'open' on 'IDBFactory': The version provided must be a positive integer.",
      );
    }
    return number.toInt();
  }

  void _open(JsIdbRequest request, String name, int? version) {
    final handle = runtime.databases.putIfAbsent(
      name,
      () => IdbHandle(IdbDatabaseData(name)),
    );
    final existing = handle.data.version;
    final wanted = version ?? (existing == 0 ? 1 : existing);
    if (wanted < existing) {
      _failOpen(
        request,
        'VersionError',
        'The requested version ($wanted) is less than the existing version ($existing).',
      );
      return;
    }
    final connection = JsIdbDatabase(runtime.databaseProto, handle);
    if (wanted == existing) {
      handle.connections.add(connection);
      request
        ..result = connection
        ..done = true;
      runtime.fire(request, 'success');
      return;
    }
    _upgrade(request, handle, connection, existing, wanted);
  }

  void _upgrade(
    JsIdbRequest request,
    IdbHandle handle,
    JsIdbDatabase connection,
    int existing,
    int wanted,
  ) {
    final others = [
      for (final other in handle.connections)
        if (!other.closed) other,
    ];
    for (final other in others) {
      runtime.fire(
        other,
        'versionchange',
        eventClass: 'IDBVersionChangeEvent',
        properties: {'oldVersion': existing, 'newVersion': wanted},
      );
    }
    if (others.any((other) => !other.closed)) {
      runtime.fire(
        request,
        'blocked',
        eventClass: 'IDBVersionChangeEvent',
        properties: {'oldVersion': existing, 'newVersion': wanted},
      );
    }
    handle.connections.add(connection);
    final transaction = JsIdbTransaction(
      runtime.transactionProto,
      runtime,
      connection,
      const {},
      'versionchange',
    );
    request
      ..result = connection
      ..transaction = transaction
      ..done = true;
    transaction.begin();
    handle.data.version = wanted;
    transaction.whenDone.add((committed) {
      request.transaction = null;
      if (committed) {
        runtime.fire(request, 'success');
        return;
      }
      connection.closed = true;
      handle.connections.remove(connection);
      _failOpen(request, 'AbortError', 'The upgrade transaction was aborted.');
    });
    runtime.fire(
      request,
      'upgradeneeded',
      eventClass: 'IDBVersionChangeEvent',
      properties: {'oldVersion': existing, 'newVersion': wanted},
    );
  }

  void _failOpen(JsIdbRequest request, String name, String message) {
    request
      ..result = undefined
      ..error = runtime.domError(name, message)
      ..done = true;
    runtime.fire(request, 'error', bubbles: true, cancelable: true);
  }

  void _delete(JsIdbRequest request, String name) {
    final handle = runtime.databases[name];
    final existing = handle?.data.version ?? 0;
    for (final connection in List.of(handle?.connections ?? const [])) {
      if (connection.closed) continue;
      runtime.fire(
        connection,
        'versionchange',
        eventClass: 'IDBVersionChangeEvent',
        properties: {'oldVersion': existing, 'newVersion': null},
      );
    }
    runtime.databases.remove(name);
    request
      ..result = undefined
      ..done = true;
    runtime.fire(request, 'success');
  }

  // ───────────── requests ─────────────

  JsIdbRequest _request(Object? value) {
    if (value is JsIdbRequest) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _requests() {
    final proto = runtime.requestProto;
    vm.accessor(proto, 'result', (thisValue, _) {
      final request = _request(thisValue);
      if (!request.done) {
        throw runtime.thrown(
          'InvalidStateError',
          "Failed to read the 'result' property from 'IDBRequest': The request has not finished.",
        );
      }
      return request.result;
    });
    vm.accessor(proto, 'error', (thisValue, _) {
      final request = _request(thisValue);
      if (!request.done) {
        throw runtime.thrown(
          'InvalidStateError',
          "Failed to read the 'error' property from 'IDBRequest': The request has not finished.",
        );
      }
      return request.error;
    });
    vm.accessor(proto, 'source', (thisValue, _) => _request(thisValue).source);
    vm.accessor(
      proto,
      'transaction',
      (thisValue, _) => _request(thisValue).transaction,
    );
    vm.accessor(proto, 'readyState', (thisValue, _) {
      return switch (_request(thisValue).done) {
        true => 'done',
        false => 'pending',
      };
    });
  }

  // ───────────── database ─────────────

  JsIdbDatabase _db(Object? value) {
    if (value is JsIdbDatabase) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  JsIdbTransaction _upgradeTransaction(JsIdbDatabase db, String method) {
    for (final transaction in db.handle.transactions) {
      if (transaction.isUpgrade &&
          !transaction.finished &&
          identical(transaction.database, db)) {
        return transaction;
      }
    }
    throw runtime.thrown(
      'InvalidStateError',
      "Failed to execute '$method' on 'IDBDatabase': The database is not running a version change transaction.",
    );
  }

  void _database() {
    final proto = runtime.databaseProto;
    vm.accessor(
      proto,
      'name',
      (thisValue, _) => _db(thisValue).handle.data.name,
    );
    vm.accessor(
      proto,
      'version',
      (thisValue, _) => _db(thisValue).handle.data.version,
    );
    vm.accessor(proto, 'objectStoreNames', (thisValue, _) {
      final names = _db(thisValue).handle.data.stores.keys.toList()..sort();
      return runtime.stringList(names);
    });
    vm.method(proto, 'close', (thisValue, _) {
      final db = _db(thisValue);
      db.closed = true;
      db.handle.connections.remove(db);
      return undefined;
    });
    vm.method(proto, 'createObjectStore', (thisValue, args) {
      final db = _db(thisValue);
      final transaction = _upgradeTransaction(db, 'createObjectStore');
      final name = vm.toStringValue(argAt(args, 0));
      final options = argAt(args, 1);
      final keyPath = switch (options) {
        final JsObject object => runtime.parseKeyPath(
          vm.getProp(object, 'keyPath'),
        ),
        _ => null,
      };
      final autoIncrement = switch (options) {
        final JsObject object => vm.toBoolean(
          vm.getProp(object, 'autoIncrement'),
        ),
        _ => false,
      };
      if (db.handle.data.stores.containsKey(name)) {
        throw runtime.thrown(
          'ConstraintError',
          "Failed to execute 'createObjectStore' on 'IDBDatabase': An object store with the specified name already exists.",
        );
      }
      if (autoIncrement && (keyPath == '' || keyPath is List<String>)) {
        throw runtime.thrown(
          'InvalidAccessError',
          "Failed to execute 'createObjectStore' on 'IDBDatabase': The autoIncrement option was set but the keyPath option was empty or an array.",
        );
      }
      final store = IdbStoreData(
        name,
        keyPath: keyPath,
        autoIncrement: autoIncrement,
      );
      db.handle.data.stores[name] = store;
      return runtime.storeFor(transaction, store);
    }, arity: 1);
    vm.method(proto, 'deleteObjectStore', (thisValue, args) {
      final db = _db(thisValue);
      final transaction = _upgradeTransaction(db, 'deleteObjectStore');
      final name = vm.toStringValue(argAt(args, 0));
      final store = db.handle.data.stores[name];
      if (store == null) {
        throw runtime.thrown(
          'NotFoundError',
          "Failed to execute 'deleteObjectStore' on 'IDBDatabase': The specified object store was not found.",
        );
      }
      transaction.willWrite(store);
      db.handle.data.stores.remove(name);
      transaction.storeObjects.remove(name);
      return undefined;
    }, arity: 1);
    vm.method(proto, 'transaction', (thisValue, args) {
      final db = _db(thisValue);
      return _newTransaction(db, argAt(args, 0), argAt(args, 1));
    }, arity: 1);
  }

  JsIdbTransaction _newTransaction(
    JsIdbDatabase db,
    Object? stores,
    Object? modeArgument,
  ) {
    if (db.closed) {
      throw runtime.thrown(
        'InvalidStateError',
        "Failed to execute 'transaction' on 'IDBDatabase': The database connection is closing.",
      );
    }
    final names = switch (stores) {
      final JsArray array => [
        for (final item in array.values) vm.toStringValue(item),
      ],
      _ => [vm.toStringValue(stores)],
    };
    if (names.isEmpty) {
      throw runtime.thrown(
        'InvalidAccessError',
        "Failed to execute 'transaction' on 'IDBDatabase': The storeNames parameter is empty.",
      );
    }
    final mode = switch (modeArgument) {
      final String text => text,
      _ => 'readonly',
    };
    if (mode != 'readonly' && mode != 'readwrite') {
      vm.throwError(
        'TypeError',
        "Failed to execute 'transaction' on 'IDBDatabase': The mode provided ('$mode') is not one of 'readonly' or 'readwrite'.",
      );
    }
    for (final name in names) {
      if (db.handle.data.stores.containsKey(name)) continue;
      throw runtime.thrown(
        'NotFoundError',
        "Failed to execute 'transaction' on 'IDBDatabase': One of the specified object stores was not found.",
      );
    }
    final upgrading = db.handle.transactions.any(
      (transaction) =>
          transaction.isUpgrade &&
          !transaction.finished &&
          identical(transaction.database, db),
    );
    if (upgrading) {
      throw runtime.thrown(
        'InvalidStateError',
        "Failed to execute 'transaction' on 'IDBDatabase': A version change transaction is running.",
      );
    }
    return JsIdbTransaction(
      runtime.transactionProto,
      runtime,
      db,
      names.toSet(),
      mode,
    )..begin();
  }

  // ───────────── transaction ─────────────

  JsIdbTransaction _tx(Object? value) {
    if (value is JsIdbTransaction) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _transaction() {
    final proto = runtime.transactionProto;
    vm.accessor(proto, 'db', (thisValue, _) => _tx(thisValue).database);
    vm.accessor(proto, 'mode', (thisValue, _) => _tx(thisValue).mode);
    vm.accessor(proto, 'error', (thisValue, _) => _tx(thisValue).error);
    vm.accessor(proto, 'durability', (_, _) => 'default');
    vm.accessor(proto, 'objectStoreNames', (thisValue, _) {
      final transaction = _tx(thisValue);
      final names = switch (transaction.isUpgrade) {
        true => transaction.handle.data.stores.keys.toList(),
        false => transaction.scope.toList(),
      }..sort();
      return runtime.stringList(names);
    });
    vm.method(proto, 'objectStore', (thisValue, args) {
      final transaction = _tx(thisValue);
      final name = vm.toStringValue(argAt(args, 0));
      if (transaction.finished) {
        throw runtime.thrown(
          'InvalidStateError',
          "Failed to execute 'objectStore' on 'IDBTransaction': The transaction has finished.",
        );
      }
      final store = transaction.handle.data.stores[name];
      final inScope = transaction.isUpgrade || transaction.scope.contains(name);
      if (store == null || !inScope) {
        throw runtime.thrown(
          'NotFoundError',
          "Failed to execute 'objectStore' on 'IDBTransaction': The specified object store was not found.",
        );
      }
      return runtime.storeFor(transaction, store);
    }, arity: 1);
    vm.method(proto, 'abort', (thisValue, _) {
      final transaction = _tx(thisValue);
      if (transaction.finished) {
        throw runtime.thrown(
          'InvalidStateError',
          "Failed to execute 'abort' on 'IDBTransaction': The transaction has finished.",
        );
      }
      transaction.abortWith(null);
      return undefined;
    });
    vm.method(proto, 'commit', (thisValue, _) {
      final transaction = _tx(thisValue);
      if (transaction.finished) {
        throw runtime.thrown(
          'InvalidStateError',
          "Failed to execute 'commit' on 'IDBTransaction': The transaction has finished.",
        );
      }
      return undefined;
    });
  }

  // ───────────── key range ─────────────

  void _keyRange() {
    final proto = runtime.rangeProto;
    JsIdbKeyRange range(IdbRange value) =>
        JsIdbKeyRange(runtime.rangeProto, value);
    final constructor = vm.globalObject.lookup('IDBKeyRange');
    if (constructor is! JsObject) return;
    vm.method(
      constructor,
      'only',
      (_, args) => range(IdbRange.only(runtime.requireKey(argAt(args, 0)))),
      arity: 1,
    );
    vm.method(
      constructor,
      'lowerBound',
      (_, args) => range(
        IdbRange(
          lower: runtime.requireKey(argAt(args, 0)),
          lowerOpen: vm.toBoolean(argAt(args, 1)),
        ),
      ),
      arity: 1,
    );
    vm.method(
      constructor,
      'upperBound',
      (_, args) => range(
        IdbRange(
          upper: runtime.requireKey(argAt(args, 0)),
          upperOpen: vm.toBoolean(argAt(args, 1)),
        ),
      ),
      arity: 1,
    );
    vm.method(constructor, 'bound', (_, args) {
      final lower = runtime.requireKey(argAt(args, 0));
      final upper = runtime.requireKey(argAt(args, 1));
      final lowerOpen = vm.toBoolean(argAt(args, 2));
      final upperOpen = vm.toBoolean(argAt(args, 3));
      final order = IdbKey.compare(lower, upper);
      if (order > 0 || (order == 0 && (lowerOpen || upperOpen))) {
        throw runtime.thrown(
          'DataError',
          "Failed to execute 'bound' on 'IDBKeyRange': The lower key is greater than the upper key.",
        );
      }
      return range(
        IdbRange(
          lower: lower,
          upper: upper,
          lowerOpen: lowerOpen,
          upperOpen: upperOpen,
        ),
      );
    }, arity: 2);
    JsIdbKeyRange self(Object? value) {
      if (value is JsIdbKeyRange) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    Object? bound(IdbKey? key) => switch (key) {
      final IdbKey found => runtime.keyToJs(found),
      null => undefined,
    };
    vm.accessor(
      proto,
      'lower',
      (thisValue, _) => bound(self(thisValue).range.lower),
    );
    vm.accessor(
      proto,
      'upper',
      (thisValue, _) => bound(self(thisValue).range.upper),
    );
    vm.accessor(
      proto,
      'lowerOpen',
      (thisValue, _) => self(thisValue).range.lowerOpen,
    );
    vm.accessor(
      proto,
      'upperOpen',
      (thisValue, _) => self(thisValue).range.upperOpen,
    );
    vm.method(
      proto,
      'includes',
      (thisValue, args) =>
          self(thisValue).range.includes(runtime.requireKey(argAt(args, 0))),
      arity: 1,
    );
  }
}
