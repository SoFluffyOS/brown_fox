import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:test/test.dart';

/// Runs [source], lets queued tasks finish and returns the lines the script
/// pushed to `log`.
String run(String source) {
  final dom = DomHarness(
    '<html><body></body></html>',
    extensions: const [StorageExtension()],
  );
  dom.run('globalThis.log = [];\n$source');
  for (var step = 0; step < 1500; step++) {
    dom.advance(1);
  }
  expect(dom.reports, isEmpty);
  return dom.show("result = log.join('|')");
}

/// Promise helpers in the style of the `idb` library.
const _promisify = '''
function wrap(request) {
  return new Promise((resolve, reject) => {
    request.addEventListener('success', () => resolve(request.result));
    request.addEventListener('error', () => reject(request.error));
  });
}
function done(tx) {
  return new Promise((resolve, reject) => {
    tx.addEventListener('complete', () => resolve());
    tx.addEventListener('abort', () => reject(tx.error || new Error('aborted')));
  });
}
function openDb(name, version, upgrade) {
  const request = indexedDB.open(name, version);
  request.onupgradeneeded = (event) => upgrade(request.result, event, request.transaction);
  return wrap(request);
}
''';

void main() {
  group('opening', () {
    test('open creates the database and runs upgradeneeded', () {
      expect(
        run('''
          const request = indexedDB.open('db1', 3);
          log.push(request.readyState);
          request.onupgradeneeded = (event) => {
            const db = request.result;
            log.push('upgrade ' + event.oldVersion + '->' + event.newVersion + ' ' + db.version);
            log.push(event instanceof IDBVersionChangeEvent);
            db.createObjectStore('a');
            db.createObjectStore('b', { keyPath: 'id' });
            log.push(db.objectStoreNames.contains('a') + ',' + [...db.objectStoreNames].join());
          };
          request.onsuccess = () => {
            const db = request.result;
            log.push('success ' + db.name + ' ' + db.version + ' ' + request.readyState);
            log.push(request instanceof IDBOpenDBRequest);
            log.push(Object.prototype.toString.call(db));
            db.close();
          };
        '''),
        "'pending|upgrade 0->3 3|true|true,a,b|success db1 3 done|true|[object IDBDatabase]'",
      );
    });

    test(
      'reopening at the same version skips the upgrade, a lower one fails',
      () {
        expect(
          run('''
          indexedDB.open('db2', 2).onupgradeneeded = (e) => e.target.result.createObjectStore('s');
          setTimeout(() => {
            const same = indexedDB.open('db2', 2);
            same.onupgradeneeded = () => log.push('unexpected upgrade');
            same.onsuccess = () => { log.push('same ok ' + same.result.version); same.result.close(); };
            const lower = indexedDB.open('db2', 1);
            lower.onerror = (e) => { log.push(lower.error.name); e.preventDefault(); };
            const none = indexedDB.open('db2');
            none.onsuccess = () => { log.push('none ' + none.result.version); none.result.close(); };
          }, 5);
        '''),
          "'same ok 2|VersionError|none 2'",
        );
      },
    );

    test('a newer version fires versionchange on open connections', () {
      expect(
        run('''
          const first = indexedDB.open('db3', 1);
          first.onsuccess = () => {
            const db = first.result;
            db.onversionchange = (e) => { log.push('vc ' + e.oldVersion + '->' + e.newVersion); db.close(); };
            const second = indexedDB.open('db3', 2);
            second.onblocked = () => log.push('blocked');
            second.onupgradeneeded = (e) => log.push('upgrade ' + e.oldVersion);
            second.onsuccess = () => { log.push('second ok'); second.result.close(); };
          };
        '''),
        "'vc 1->2|upgrade 1|second ok'",
      );
    });

    test('deleteDatabase and databases()', () {
      expect(
        run('''
          indexedDB.open('gone', 1).onsuccess = (e) => {
            e.target.result.close();
            indexedDB.databases().then(list => {
              log.push(list.map(d => d.name + ':' + d.version).join());
              const del = indexedDB.deleteDatabase('gone');
              del.onsuccess = () => {
                log.push('deleted ' + (del.result === undefined));
                indexedDB.databases().then(after => log.push(after.length));
              };
            });
          };
        '''),
        "'gone:1|deleted true|0'",
      );
    });

    test('invalid versions and missing names throw', () {
      expect(
        run('''
          for (const v of [0, -1, NaN]) {
            try { indexedDB.open('x', v); } catch (e) { log.push(e.name); }
          }
        '''),
        "'TypeError|TypeError|TypeError'",
      );
    });
  });

  group('object stores', () {
    test('put, get, delete and count with in-line keys', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('s1', 1, (db) => db.createObjectStore('people', { keyPath: 'id' }));
            const tx = db.transaction('people', 'readwrite');
            const store = tx.objectStore('people');
            const key = await wrap(store.put({ id: 2, name: 'Bo' }));
            store.put({ id: 1, name: 'Al' });
            store.add({ id: 3, name: 'Cy' });
            log.push('key ' + key);
            log.push((await wrap(store.get(1))).name);
            log.push(await wrap(store.count()));
            log.push(String(await wrap(store.get(9))));
            await wrap(store.delete(2));
            log.push(await wrap(store.count()));
            log.push((await wrap(store.getAll())).map(p => p.name).join());
            log.push((await wrap(store.getAllKeys())).join());
            await done(tx);
            log.push('complete');
          })();
        '''),
        "'key 2|Al|3|undefined|2|Al,Cy|1,3|complete'",
      );
    });

    test('out-of-line keys and auto increment', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('s2', 1, (db) => {
              db.createObjectStore('plain');
              db.createObjectStore('auto', { autoIncrement: true });
              db.createObjectStore('path', { keyPath: 'k', autoIncrement: true });
            });
            const tx = db.transaction(['plain', 'auto', 'path'], 'readwrite');
            await wrap(tx.objectStore('plain').put('v', 'key'));
            const a = await wrap(tx.objectStore('auto').add('x'));
            const b = await wrap(tx.objectStore('auto').add('y'));
            const c = await wrap(tx.objectStore('auto').add('z', 10));
            const d = await wrap(tx.objectStore('auto').add('w'));
            const p = await wrap(tx.objectStore('path').add({ n: 1 }));
            const q = await wrap(tx.objectStore('path').get(p));
            log.push([a, b, c, d, p, JSON.stringify(q)].join());
            const stores = tx.objectStore('path');
            log.push([stores.name, stores.keyPath, stores.autoIncrement,
              tx.objectStore('plain').keyPath, tx.db === db, tx.mode].join());
          })();
        '''),
        '\'1,2,10,11,1,{"n":1,"k":1}|path,k,true,,true,readwrite\'',
      );
    });

    test('values are copied in and out', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('s3', 1, (db) => db.createObjectStore('o'));
            const tx = db.transaction('o', 'readwrite');
            const store = tx.objectStore('o');
            const original = { list: [1, 2], when: new Date(5), nested: { a: 1 } };
            store.put(original, 'k');
            original.list.push(3);
            const read = await wrap(store.get('k'));
            read.nested.a = 99;
            const again = await wrap(store.get('k'));
            log.push(read.list.length, again.nested.a, again.when instanceof Date, again.when.getTime(), read !== again);
          })();
        '''),
        "'2|1|true|5|true'",
      );
    });

    test('invalid use throws DOMExceptions', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('s4', 1, (db) => {
              db.createObjectStore('in', { keyPath: 'id' });
              db.createObjectStore('out');
              try { db.createObjectStore('in'); } catch (e) { log.push('dup ' + e.name); }
            });
            const ro = db.transaction('in');
            try { ro.objectStore('in').put({ id: 1 }); } catch (e) { log.push('ro ' + e.name); }
            const rw = db.transaction(['in', 'out'], 'readwrite');
            try { rw.objectStore('in').put({ id: 1 }, 5); } catch (e) { log.push('inline ' + e.name); }
            try { rw.objectStore('out').put(1); } catch (e) { log.push('nokey ' + e.name); }
            try { rw.objectStore('in').put({ name: 'x' }); } catch (e) { log.push('nopath ' + e.name); }
            try { rw.objectStore('out').get({}); } catch (e) { log.push('badkey ' + e.name); }
            try { db.transaction('missing'); } catch (e) { log.push('missing ' + e.name); }
            try { rw.objectStore('zzz'); } catch (e) { log.push('scope ' + e.name); }
            try { db.createObjectStore('late'); } catch (e) { log.push('late ' + e.name); }
            try { rw.objectStore('out').put(() => {}, 'f'); } catch (e) { log.push('clone ' + e.name); }
          })();
        '''),
        "'dup ConstraintError|ro ReadOnlyError|inline DataError|nokey DataError|nopath DataError|badkey DataError|missing NotFoundError|scope NotFoundError|late InvalidStateError|clone DataCloneError'",
      );
    });

    test('deleteObjectStore and clear', () {
      expect(
        run('''
          $_promisify
          (async () => {
            let db = await openDb('s5', 1, (db) => { db.createObjectStore('a'); db.createObjectStore('b'); });
            let tx = db.transaction('a', 'readwrite');
            tx.objectStore('a').put(1, 'x'); tx.objectStore('a').put(2, 'y');
            await done(tx);
            tx = db.transaction('a', 'readwrite');
            await wrap(tx.objectStore('a').clear());
            log.push(await wrap(tx.objectStore('a').count()));
            db.close();
            db = await openDb('s5', 2, (db) => db.deleteObjectStore('b'));
            log.push([...db.objectStoreNames].join());
          })();
        '''),
        "'0|a'",
      );
    });
  });

  group('constraints and transactions', () {
    test('a duplicate add fails the request and aborts the transaction', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('t1', 1, (db) => db.createObjectStore('s', { keyPath: 'id' }));
            let tx = db.transaction('s', 'readwrite');
            tx.objectStore('s').add({ id: 1 });
            await done(tx);
            tx = db.transaction('s', 'readwrite');
            tx.objectStore('s').put({ id: 2 });
            const dup = tx.objectStore('s').add({ id: 1 });
            dup.onerror = () => log.push('request error ' + dup.error.name);
            tx.onabort = () => log.push('abort ' + (tx.error && tx.error.name));
            db.onerror = (e) => log.push('db saw ' + e.target.error.name);
            await new Promise(r => setTimeout(r, 20));
            tx = db.transaction('s');
            log.push('count ' + await wrap(tx.objectStore('s').count()));
          })();
        '''),
        "'request error ConstraintError|db saw ConstraintError|abort ConstraintError|count 1'",
      );
    });

    test('preventDefault on a failed request keeps the transaction', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('t2', 1, (db) => db.createObjectStore('s', { keyPath: 'id' }));
            const tx = db.transaction('s', 'readwrite');
            const store = tx.objectStore('s');
            store.add({ id: 1 });
            const dup = store.add({ id: 1 });
            dup.onerror = (e) => { e.preventDefault(); log.push('handled'); };
            store.add({ id: 2 });
            await done(tx);
            log.push('committed');
            log.push(await wrap(db.transaction('s').objectStore('s').count()));
          })();
        '''),
        "'handled|committed|2'",
      );
    });

    test('abort rolls back every change and fails pending requests', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('t3', 1, (db) => db.createObjectStore('s', { autoIncrement: true }));
            let tx = db.transaction('s', 'readwrite');
            tx.objectStore('s').put('keep', 'k');
            await done(tx);
            tx = db.transaction('s', 'readwrite');
            const store = tx.objectStore('s');
            store.put('lost', 'k2');
            store.delete('k');
            const pending = store.put('never', 'k3');
            pending.onerror = () => log.push('pending ' + pending.error.name);
            tx.onabort = () => log.push('aborted ' + tx.error);
            tx.abort();
            try { tx.abort(); } catch (e) { log.push('twice ' + e.name); }
            try { store.get('k'); } catch (e) { log.push('after ' + e.name); }
            await new Promise(r => setTimeout(r, 20));
            const keys = await wrap(db.transaction('s').objectStore('s').getAllKeys());
            log.push(keys.join());
          })();
        '''),
        "'pending AbortError|twice InvalidStateError|after TransactionInactiveError|aborted null|k'",
      );
    });

    test('readwrite transactions on one store run one after another', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('t4', 1, (db) => db.createObjectStore('s'));
            const one = db.transaction('s', 'readwrite');
            const two = db.transaction('s', 'readwrite');
            one.oncomplete = () => log.push('one complete');
            two.oncomplete = () => log.push('two complete');
            const a = one.objectStore('s').put(1, 'x');
            a.onsuccess = () => {
              log.push('one put');
              const b = two.objectStore('s').get('x');
              b.onsuccess = () => log.push('two sees ' + b.result);
            };
          })();
        '''),
        "'one put|one complete|two sees 1|two complete'",
      );
    });

    test('a transaction stays alive across awaits inside it', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('t5', 1, (db) => db.createObjectStore('s'));
            const tx = db.transaction('s', 'readwrite');
            const store = tx.objectStore('s');
            for (let i = 0; i < 5; i++) {
              const current = (await wrap(store.get('n'))) || 0;
              await wrap(store.put(current + 1, 'n'));
            }
            await done(tx);
            log.push(await wrap(db.transaction('s').objectStore('s').get('n')));
          })();
        '''),
        "'5'",
      );
    });

    test('an empty transaction completes, a finished one rejects requests', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('t6', 1, (db) => db.createObjectStore('s'));
            const tx = db.transaction('s');
            await done(tx);
            log.push('complete');
            try { tx.objectStore('s'); } catch (e) { log.push(e.name); }
          })();
        '''),
        "'complete|InvalidStateError'",
      );
    });

    test('an upgrade that aborts undoes its stores and fails the open', () {
      expect(
        run('''
          $_promisify
          const request = indexedDB.open('t7', 1);
          request.onupgradeneeded = () => {
            request.result.createObjectStore('s');
            request.transaction.abort();
          };
          request.onerror = (e) => { log.push('open error ' + request.error.name); e.preventDefault(); };
          request.onsuccess = () => log.push('unexpected success');
          setTimeout(() => {
            indexedDB.databases().then(l => log.push('databases ' + l.length));
            const again = indexedDB.open('t7', 1);
            again.onupgradeneeded = (e) => log.push('fresh upgrade ' + e.oldVersion + ' ' + again.result.objectStoreNames.length);
            again.onsuccess = () => again.result.close();
          }, 10);
        '''),
        "'open error AbortError|databases 0|fresh upgrade 0 0'",
      );
    });
  });

  group('indexes', () {
    const setup =
        '''
      $_promisify
      async function people() {
        const db = await openDb('i' + Math.random(), 1, (db) => {
          const s = db.createObjectStore('p', { keyPath: 'id' });
          s.createIndex('byName', 'name');
          s.createIndex('byEmail', 'email', { unique: true });
          s.createIndex('byTag', 'tags', { multiEntry: true });
          s.createIndex('byPair', ['team', 'name']);
        });
        const tx = db.transaction('p', 'readwrite');
        const s = tx.objectStore('p');
        s.put({ id: 1, name: 'Cy', email: 'c@x', tags: ['a', 'b'], team: 't1' });
        s.put({ id: 2, name: 'Al', email: 'a@x', tags: ['b'], team: 't2' });
        s.put({ id: 3, name: 'Bo', email: 'b@x', tags: [], team: 't1' });
        s.put({ id: 4, name: 'Al', email: 'a2@x', team: 't1' });
        await done(tx);
        return db;
      }
    ''';

    test('get, getAll and ranges through an index', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await people();
            const s = db.transaction('p').objectStore('p');
            const byName = s.index('byName');
            log.push((await wrap(byName.get('Al'))).id);
            log.push((await wrap(byName.getAll('Al'))).map(p => p.id).join());
            log.push((await wrap(byName.getAllKeys())).join());
            log.push((await wrap(byName.getKey('Bo'))));
            log.push(await wrap(byName.count()));
            log.push((await wrap(byName.getAll(IDBKeyRange.bound('Al', 'Bo')))).map(p => p.id).join());
            log.push((await wrap(byName.getAll(IDBKeyRange.lowerBound('Bo', true)))).map(p => p.id).join());
            log.push((await wrap(s.index('byTag').getAll('b'))).map(p => p.id).join());
            log.push((await wrap(s.index('byPair').get(['t1', 'Bo']))).id);
            log.push([byName.name, byName.keyPath, byName.unique, byName.multiEntry,
              s.indexNames.contains('byTag'), byName.objectStore === s].join());
          })();
        '''),
        "'2|2,4|2,4,3,1|3|4|2,4,3|1|1,2|3|byName,name,false,false,true,true'",
      );
    });

    test('a unique index rejects a second record with the same value', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await people();
            const tx = db.transaction('p', 'readwrite');
            const s = tx.objectStore('p');
            const clash = s.put({ id: 9, name: 'Zed', email: 'a@x' });
            clash.onerror = (e) => { log.push(clash.error.name); e.preventDefault(); };
            const same = s.put({ id: 2, name: 'Al', email: 'a@x' });
            same.onsuccess = () => log.push('self ok');
            await done(tx);
          })();
        '''),
        "'ConstraintError|self ok'",
      );
    });

    test('createIndex outside an upgrade and deleteIndex', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await people();
            const s = db.transaction('p').objectStore('p');
            try { s.createIndex('x', 'y'); } catch (e) { log.push(e.name); }
            try { s.index('none'); } catch (e) { log.push(e.name); }
            db.close();
            const again = await openDb('i2', 1, (db, e, tx) => {
              const st = db.createObjectStore('p');
              st.createIndex('a', 'a');
              try { st.createIndex('a', 'a'); } catch (e) { log.push('dup ' + e.name); }
              st.deleteIndex('a');
              log.push(st.indexNames.length);
            });
          })();
        '''),
        "'InvalidStateError|NotFoundError|dup ConstraintError|0'",
      );
    });
  });

  group('cursors', () {
    const setup =
        '''
      $_promisify
      async function seeded() {
        const db = await openDb('c' + Math.random(), 1, (db) => {
          const s = db.createObjectStore('s', { keyPath: 'id' });
          s.createIndex('byGroup', 'group');
        });
        const tx = db.transaction('s', 'readwrite');
        for (const [id, group] of [[1, 'x'], [2, 'y'], [3, 'x'], [4, 'z'], [5, 'y']]) {
          tx.objectStore('s').put({ id, group });
        }
        await done(tx);
        return db;
      }
      function collect(request, pick) {
        return new Promise((resolve) => {
          const out = [];
          request.onsuccess = () => {
            const cursor = request.result;
            if (!cursor) return resolve(out);
            out.push(pick(cursor));
            cursor.continue();
          };
        });
      }
    ''';

    test('walks a store in each direction and over a range', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await seeded();
            const s = () => db.transaction('s').objectStore('s');
            log.push((await collect(s().openCursor(), c => c.key)).join());
            log.push((await collect(s().openCursor(null, 'prev'), c => c.key)).join());
            log.push((await collect(s().openCursor(IDBKeyRange.bound(2, 4, true, false)), c => c.value.id)).join());
            log.push((await collect(s().openKeyCursor(), c => c.primaryKey + String('value' in c))).join());
            log.push((await collect(s().openCursor(IDBKeyRange.only(3)), c => c.direction)).join());
            const none = await collect(s().openCursor(IDBKeyRange.lowerBound(99)), c => c.key);
            log.push(none.length);
          })();
        '''),
        "'1,2,3,4,5|5,4,3,2,1|3,4|1false,2false,3false,4false,5false|next|0'",
      );
    });

    test('index cursors order by index key then primary key', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await seeded();
            const index = () => db.transaction('s').objectStore('s').index('byGroup');
            log.push((await collect(index().openCursor(), c => c.key + c.primaryKey)).join());
            log.push((await collect(index().openCursor(null, 'prev'), c => c.key + c.primaryKey)).join());
            log.push((await collect(index().openCursor(null, 'nextunique'), c => c.key + c.primaryKey)).join());
            log.push((await collect(index().openCursor(null, 'prevunique'), c => c.key + c.primaryKey)).join());
          })();
        '''),
        "'x1,x3,y2,y5,z4|z4,y5,y2,x3,x1|x1,y2,z4|z4,y2,x1'",
      );
    });

    test('advance, continue with a key and cursor properties', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await seeded();
            const store = db.transaction('s').objectStore('s');
            const request = store.openCursor();
            const seen = [];
            request.onsuccess = () => {
              const c = request.result;
              if (!c) { log.push(seen.join()); return; }
              seen.push(c.key);
              if (c.key === 1) c.advance(2);
              else if (c.key === 3) c.continue(5);
              else c.continue();
              if (seen.length === 1) log.push([c.source === store, c.request === request, c instanceof IDBCursorWithValue].join());
            };
          })();
        '''),
        "'true,true,true|1,3,5'",
      );
    });

    test('update and delete through a cursor', () {
      expect(
        run('''
          $setup
          (async () => {
            const db = await seeded();
            const tx = db.transaction('s', 'readwrite');
            const store = tx.objectStore('s');
            await new Promise((resolve) => {
              const request = store.openCursor();
              request.onsuccess = () => {
                const c = request.result;
                if (!c) return resolve();
                if (c.value.id % 2 === 0) c.delete();
                else c.update({ id: c.value.id, group: 'odd' });
                c.continue();
              };
            });
            await done(tx);
            const all = await wrap(db.transaction('s').objectStore('s').getAll());
            log.push(JSON.stringify(all));
            const ro = db.transaction('s').objectStore('s').openCursor();
            ro.onsuccess = () => { try { ro.result.delete(); } catch (e) { log.push(e.name); } };
          })();
        '''),
        '\'[{"id":1,"group":"odd"},{"id":3,"group":"odd"},{"id":5,"group":"odd"}]|ReadOnlyError\'',
      );
    });
  });

  group('keys', () {
    test('ordering of numbers, dates, strings and arrays', () {
      expect(
        run('''
          const keys = ['b', 2, new Date(1), [1, 2], 'a', 10, [1], -5, new Date(0), [0, 'z']];
          keys.sort((x, y) => indexedDB.cmp(x, y));
          log.push(keys.map(k => k instanceof Date ? 'D' + k.getTime() : JSON.stringify(k)).join(' '));
          log.push(indexedDB.cmp(1, 1) + ',' + indexedDB.cmp('a', 'b') + ',' + indexedDB.cmp('b', 'a') + ',' + indexedDB.cmp([1], [1, 0]));
          for (const bad of [undefined, null, {}, true, NaN, [undefined]]) {
            try { indexedDB.cmp(bad, 1); log.push('ok'); } catch (e) { log.push(e.name); }
          }
        '''),
        '\'-5 2 10 D0 D1 "a" "b" [0,"z"] [1] [1,2]|0,-1,1,-1|DataError|DataError|DataError|DataError|DataError|DataError\'',
      );
    });

    test('IDBKeyRange bounds and includes', () {
      expect(
        run('''
          const r = IDBKeyRange.bound(2, 5, true, false);
          log.push([r.lower, r.upper, r.lowerOpen, r.upperOpen, r.includes(2), r.includes(3), r.includes(5), r.includes(6)].join());
          const only = IDBKeyRange.only('k');
          log.push([only.lower, only.upper, only.includes('k'), only.includes('j')].join());
          log.push(String(IDBKeyRange.lowerBound(3).upper) + IDBKeyRange.upperBound(3, true).includes(3));
          try { IDBKeyRange.bound(5, 2); } catch (e) { log.push(e.name); }
          try { IDBKeyRange.bound(2, 2, true); } catch (e) { log.push(e.name); }
          log.push(r instanceof IDBKeyRange);
        '''),
        "'2,5,true,false,false,true,true,false|k,k,true,false|undefinedfalse|DataError|DataError|true'",
      );
    });

    test('compound key paths and date keys survive a round trip', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('k1', 1, (db) => {
              db.createObjectStore('c', { keyPath: ['a', 'b'] });
              db.createObjectStore('d');
            });
            const tx = db.transaction(['c', 'd'], 'readwrite');
            const key = await wrap(tx.objectStore('c').put({ a: 1, b: 'x', v: 1 }));
            log.push(JSON.stringify(key));
            log.push(JSON.stringify(await wrap(tx.objectStore('c').get([1, 'x']))));
            const dk = await wrap(tx.objectStore('d').put('v', new Date(86400000)));
            log.push(dk instanceof Date, dk.getTime());
          })();
        '''),
        '\'[1,"x"]|{"a":1,"b":"x","v":1}|true|86400000\'',
      );
    });
  });

  group('library style usage', () {
    test('a localForage-like key value store', () {
      expect(
        run('''
          $_promisify
          class Store {
            constructor(name) { this.name = name; this.db = null; }
            async ready() {
              if (!this.db) this.db = await openDb(this.name, 1, (db) => db.createObjectStore('keyvaluepairs'));
              return this.db;
            }
            async tx(mode, fn) {
              const db = await this.ready();
              const tx = db.transaction('keyvaluepairs', mode);
              const result = await fn(tx.objectStore('keyvaluepairs'));
              await done(tx);
              return result;
            }
            setItem(k, v) { return this.tx('readwrite', (s) => wrap(s.put(v, k))); }
            getItem(k) { return this.tx('readonly', async (s) => { const v = await wrap(s.get(k)); return v === undefined ? null : v; }); }
            removeItem(k) { return this.tx('readwrite', (s) => wrap(s.delete(k))); }
            length() { return this.tx('readonly', (s) => wrap(s.count())); }
            keys() { return this.tx('readonly', (s) => wrap(s.getAllKeys())); }
            clear() { return this.tx('readwrite', (s) => wrap(s.clear())); }
            iterate(fn) {
              return this.tx('readonly', (s) => new Promise((resolve) => {
                const request = s.openCursor();
                request.onsuccess = () => {
                  const c = request.result;
                  if (!c) return resolve();
                  fn(c.value, c.key);
                  c.continue();
                };
              }));
            }
          }
          (async () => {
            const store = new Store('lf');
            await store.setItem('a', { n: 1 });
            await store.setItem('b', [1, 2]);
            log.push(JSON.stringify(await store.getItem('a')));
            log.push(String(await store.getItem('missing')));
            log.push(await store.length());
            const seen = [];
            await store.iterate((v, k) => seen.push(k));
            log.push(seen.join());
            await store.removeItem('a');
            log.push((await store.keys()).join());
            await store.clear();
            log.push(await store.length());
          })();
        '''),
        '\'{"n":1}|null|2|a,b|b|0\'',
      );
    });

    test('many writes in one transaction stay ordered', () {
      expect(
        run('''
          $_promisify
          (async () => {
            const db = await openDb('bulk', 1, (db) => db.createObjectStore('s', { keyPath: 'id' }));
            const tx = db.transaction('s', 'readwrite');
            const s = tx.objectStore('s');
            for (let i = 0; i < 300; i++) s.put({ id: (i * 7) % 300, i });
            await done(tx);
            const keys = await wrap(db.transaction('s').objectStore('s').getAllKeys());
            let sorted = true;
            for (let i = 1; i < keys.length; i++) if (keys[i] <= keys[i - 1]) sorted = false;
            log.push(keys.length, sorted);
          })();
        '''),
        "'300|true'",
      );
    });
  });
}
