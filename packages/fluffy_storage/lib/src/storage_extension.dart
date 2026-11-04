import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_storage/src/cache_api.dart';
import 'package:fluffy_storage/src/idb/idb.dart';

/// `indexedDB` and the Cache API (`caches`), both kept in memory for the
/// page's lifetime.
final class StorageExtension implements ScriptExtension {
  const StorageExtension();

  @override
  void install(ScriptRealm realm) {
    realm.eventTargets.defineEventClass('IDBVersionChangeEvent', const {
      'oldVersion': 0,
      'newVersion': null,
    });
    IdbApi(realm.ctx, realm.eventTargets, realm.exceptions).install();
    CacheApi(realm.ctx, realm.network.fetch, realm.network.data).install();
  }
}
