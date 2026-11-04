import 'package:fluffy_storage/src/idb/idb_key.dart';

/// One stored value with its primary key.
final class IdbRecord {
  const IdbRecord(this.key, this.value);

  final IdbKey key;

  /// The structured clone script stored.
  final Object? value;
}

/// An index of an object store. Entries are computed from the records when
/// asked for, so a new index needs no backfill.
final class IdbIndexData {
  IdbIndexData(
    this.name,
    this.keyPath, {
    required this.unique,
    required this.multiEntry,
  });

  final String name;

  /// A `String` or a `List<String>`.
  final Object keyPath;
  final bool unique;
  final bool multiEntry;
}

/// A row of an index or store seen by a cursor or query.
final class IdbEntry {
  const IdbEntry(this.key, this.record);

  /// The index key, or the primary key for a store.
  final IdbKey key;
  final IdbRecord record;
}

/// An object store: records sorted by key, its indexes and key generator.
final class IdbStoreData {
  IdbStoreData(this.name, {this.keyPath, required this.autoIncrement});

  final String name;

  /// `null`, a `String` or a `List<String>`.
  final Object? keyPath;
  final bool autoIncrement;
  var nextKey = 1;
  List<IdbRecord> records = [];
  Map<String, IdbIndexData> indexes = {};

  /// Where [key] is, or where it would be inserted as a negative `-(i + 1)`.
  int search(IdbKey key) {
    var low = 0;
    var high = records.length - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      final order = IdbKey.compare(records[middle].key, key);
      if (order == 0) return middle;
      if (order < 0) {
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return -(low + 1);
  }

  IdbRecord? recordFor(IdbKey key) {
    final at = search(key);
    if (at < 0) return null;
    return records[at];
  }

  void store(IdbRecord record) {
    final at = search(record.key);
    if (at >= 0) {
      records[at] = record;
      return;
    }
    records.insert(-(at + 1), record);
  }

  /// Removes the records in [range] (all when `null`); returns how many.
  int remove(IdbRange? range) {
    final before = records.length;
    switch (range) {
      case null:
        records = [];
      case _:
        records = [
          for (final record in records)
            if (!range.includes(record.key)) record,
        ];
    }
    return before - records.length;
  }

  /// The records in [range], in key order.
  Iterable<IdbRecord> inRange(IdbRange? range) => switch (range) {
    null => records,
    _ => records.where((record) => range.includes(record.key)),
  };

  /// What the store looked like, for rolling back an aborted transaction.
  IdbStoreSnapshot snapshot() => IdbStoreSnapshot(
    List<IdbRecord>.of(records),
    nextKey,
    Map<String, IdbIndexData>.of(indexes),
  );

  void restore(IdbStoreSnapshot saved) {
    records = saved.records;
    nextKey = saved.nextKey;
    indexes = saved.indexes;
  }
}

final class IdbStoreSnapshot {
  const IdbStoreSnapshot(this.records, this.nextKey, this.indexes);

  final List<IdbRecord> records;
  final int nextKey;
  final Map<String, IdbIndexData> indexes;
}

/// A database: its version and stores. Connections and transactions are
/// tracked by the runtime.
final class IdbDatabaseData {
  IdbDatabaseData(this.name);

  final String name;
  var version = 0;
  Map<String, IdbStoreData> stores = {};
}
