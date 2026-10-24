import 'dart:collection';

import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/idb/idb_data.dart';
import 'package:fluffy_js/src/dom/idb/idb_key.dart';
import 'package:fluffy_js/src/dom/idb/idb_runtime.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A database with the connections and transactions that are live on it.
final class IdbHandle {
  IdbHandle(this.data);

  final IdbDatabaseData data;
  final List<JsIdbDatabase> connections = [];
  final List<JsIdbTransaction> transactions = [];

  /// Whether every earlier transaction that overlaps [candidate] is done.
  bool canStart(JsIdbTransaction candidate) {
    for (final earlier in transactions) {
      if (identical(earlier, candidate)) return true;
      if (earlier.overlaps(candidate)) return false;
    }
    return true;
  }

  /// Starts the waiting transactions that can run now.
  void release() {
    for (final waiting in List.of(transactions)) {
      if (waiting.isWaiting && canStart(waiting)) waiting.start();
    }
  }
}

/// A connection to a database: what `indexedDB.open` hands to script.
final class JsIdbDatabase extends JsEventTarget {
  JsIdbDatabase(super.proto, this.handle);

  final IdbHandle handle;
  var closed = false;

  @override
  String get className => 'IDBDatabase';
}

/// An `IDBRequest`, or an `IDBOpenDBRequest` for `open` and `deleteDatabase`.
final class JsIdbRequest extends JsEventTarget {
  JsIdbRequest(super.proto, {this.source, this.transaction});

  Object? source;
  JsIdbTransaction? transaction;
  Object? result;
  JsErrorObject? error;
  var done = false;

  @override
  String get className => 'IDBRequest';
}

final class _Pending {
  const _Pending(this.request, this.run);

  final JsIdbRequest request;
  final Object? Function() run;
}

/// A transaction: its requests run one at a time, in order, each in its own
/// task, so callbacks can queue more before it commits.
final class JsIdbTransaction extends JsEventTarget {
  JsIdbTransaction(
    super.proto,
    this.runtime,
    this.database,
    this.scope,
    this.mode,
  );

  final IdbRuntime runtime;
  final JsIdbDatabase database;

  /// Names of the stores it may use; ignored for `versionchange`.
  final Set<String> scope;
  final String mode;

  JsErrorObject? error;
  var finished = false;
  var isWaiting = true;
  var _scheduled = false;
  final Queue<_Pending> _queue = Queue<_Pending>();
  final Map<String, IdbStoreSnapshot> _saved = {};
  final Map<String, JsObject> storeObjects = {};
  Map<String, IdbStoreData>? _savedStores;
  int _savedVersion = 0;

  /// Runs once the transaction ends; `true` when it committed.
  final List<void Function(bool committed)> whenDone = [];

  IdbHandle get handle => database.handle;

  @override
  String get className => 'IDBTransaction';

  bool get isUpgrade => mode == 'versionchange';

  bool get canWrite => mode != 'readonly';

  bool overlaps(JsIdbTransaction other) {
    if (isUpgrade || other.isUpgrade) return true;
    if (!canWrite && !other.canWrite) return false;
    return scope.any(other.scope.contains);
  }

  /// Registers the transaction with its database and starts it when nothing
  /// it conflicts with is running.
  void begin() {
    if (isUpgrade) {
      _savedStores = Map.of(handle.data.stores);
      _savedVersion = handle.data.version;
    }
    handle.transactions.add(this);
    if (handle.canStart(this)) start();
  }

  void start() {
    isWaiting = false;
    _kick();
  }

  /// Keeps the first state of [store] so an abort can put it back.
  void willWrite(IdbStoreData store) {
    _saved.putIfAbsent(store.name, store.snapshot);
  }

  /// Queues [run] to answer [request]. Throws when the transaction is over.
  void enqueue(JsIdbRequest request, Object? Function() run) {
    if (finished) {
      throw runtime.thrown(
        'TransactionInactiveError',
        'The transaction has finished.',
      );
    }
    request
      ..done = false
      ..result = null
      ..error = null;
    _queue.add(_Pending(request, run));
    _kick();
  }

  void _kick() {
    if (isWaiting || _scheduled || finished) return;
    _scheduled = true;
    runtime.schedule(_pump);
  }

  void _pump() {
    _scheduled = false;
    if (finished) return;
    if (_queue.isEmpty) {
      _commit();
      return;
    }
    _process(_queue.removeFirst());
    _kick();
  }

  void _process(_Pending pending) {
    final request = pending.request;
    try {
      request.result = pending.run();
    } on IdbFailure catch (failure) {
      request
        ..result = undefined
        ..error = runtime.domError(failure.name, failure.message)
        ..done = true;
      final proceeds = runtime.fire(
        request,
        'error',
        bubbles: true,
        cancelable: true,
        path: [this, database],
      );
      if (proceeds && !finished) abortWith(request.error);
      return;
    }
    request.done = true;
    runtime.fire(request, 'success');
  }

  void _commit() {
    finished = true;
    runtime.fire(this, 'complete');
    _release(committed: true);
  }

  /// Ends the transaction without committing, putting every store back.
  void abortWith(JsErrorObject? cause) {
    if (finished) return;
    finished = true;
    error = cause;
    final stores = _savedStores ?? handle.data.stores;
    for (final saved in _saved.entries) {
      stores[saved.key]?.restore(saved.value);
    }
    if (_savedStores != null) {
      handle.data
        ..stores = stores
        ..version = _savedVersion;
    }
    final pending = List.of(_queue);
    _queue.clear();
    for (final entry in pending) {
      entry.request
        ..done = true
        ..result = undefined
        ..error = runtime.domError(
          'AbortError',
          'The transaction was aborted.',
        );
      runtime.fire(
        entry.request,
        'error',
        bubbles: true,
        cancelable: true,
        path: [this, database],
      );
    }
    runtime.schedule(() {
      runtime.fire(this, 'abort', bubbles: true, path: [database]);
      _release(committed: false);
    });
  }

  void _release({required bool committed}) {
    handle.transactions.remove(this);
    for (final callback in List.of(whenDone)) {
      callback(committed);
    }
    handle.release();
  }
}

/// `IDBObjectStore`.
final class JsIdbObjectStore extends JsObject {
  JsIdbObjectStore(super.proto, this.store, this.transaction);

  final IdbStoreData store;
  final JsIdbTransaction transaction;

  @override
  String get className => 'IDBObjectStore';
}

/// `IDBIndex`.
final class JsIdbIndex extends JsObject {
  JsIdbIndex(super.proto, this.index, this.owner);

  final IdbIndexData index;
  final JsIdbObjectStore owner;

  @override
  String get className => 'IDBIndex';
}

/// `IDBKeyRange`.
final class JsIdbKeyRange extends JsObject {
  JsIdbKeyRange(super.proto, this.range);

  final IdbRange range;

  @override
  String get className => 'IDBKeyRange';
}

/// `IDBCursor` and `IDBCursorWithValue`: a position in a list of entries
/// taken when the cursor opened.
final class JsIdbCursor extends JsObject {
  JsIdbCursor(
    super.proto,
    this.owner,
    this.index,
    this.request,
    this.entries,
    this.direction, {
    required this.keyOnly,
  });

  final JsIdbObjectStore owner;
  final JsIdbIndex? index;
  final JsIdbRequest request;
  final List<IdbEntry> entries;
  final String direction;
  final bool keyOnly;
  var position = -1;
  Object? valueSnapshot;

  IdbEntry? get current => switch (position >= 0 && position < entries.length) {
    true => entries[position],
    false => null,
  };

  @override
  String get className => switch (keyOnly) {
    true => 'IDBCursor',
    false => 'IDBCursorWithValue',
  };
}
