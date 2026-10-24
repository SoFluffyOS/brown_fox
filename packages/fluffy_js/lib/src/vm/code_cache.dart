import 'dart:collection';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/vm/code_key.dart';
import 'package:fluffy_js/src/vm/function_template.dart';

export 'package:fluffy_js/src/vm/code_key.dart';

/// A compiled script or a parsed module, kept for the next run of the same
/// source. The templates are never run themselves: each run takes a
/// [FunctionTemplate.toRealmCopy] copy, so caches that remember one realm's
/// objects stay with that realm.
final class CachedCode {
  CachedCode.script(this.source, FunctionTemplate this.script) : module = null;

  CachedCode.module(this.source, ModuleUnit this.module) : script = null;

  final String source;
  final FunctionTemplate? script;
  final ModuleUnit? module;

  /// Roughly how many bytes the entry keeps alive: the source and the code
  /// compiled so far, which grows as lazily compiled functions run.
  int get bytes =>
      64 + source.length * 2 + (script?.compiledBytes ?? source.length * 4);
}

/// Where an interpreter keeps compiled code between runs, so a script seen
/// before (a reload, back and forward, the same library on another page)
/// skips lexing, parsing and compiling. A host can put a store of its own
/// behind it.
abstract interface class ScriptCodeCache {
  CachedCode? lookup(CodeKey key);

  void store(CodeKey key, CachedCode code);
}

/// A [ScriptCodeCache] in memory that keeps the most recently used entries
/// within [maxBytes].
final class MemoryCodeCache implements ScriptCodeCache {
  MemoryCodeCache({this.maxBytes = 16 << 20});

  /// The cache every interpreter starts with.
  static final MemoryCodeCache shared = MemoryCodeCache();

  /// The budget; lowering it evicts on the next store.
  int maxBytes;

  final LinkedHashMap<CodeKey, CachedCode> _entries = LinkedHashMap();
  final Map<CodeKey, int> _sizes = {};
  var _bytes = 0;

  /// The bytes the entries held when they were last measured.
  int get bytes => _bytes;

  int get length => _entries.length;

  @override
  CachedCode? lookup(CodeKey key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    _measure(key, entry);
    return entry;
  }

  @override
  void store(CodeKey key, CachedCode code) {
    final size = code.bytes;
    if (size > maxBytes) return;
    _forget(key);
    _entries[key] = code;
    _sizes[key] = size;
    _bytes += size;
    _evict();
  }

  void clear() {
    _entries.clear();
    _sizes.clear();
    _bytes = 0;
  }

  void _measure(CodeKey key, CachedCode entry) {
    final size = entry.bytes;
    _bytes += size - (_sizes[key] ?? 0);
    _sizes[key] = size;
    _evict();
  }

  void _forget(CodeKey key) {
    if (_entries.remove(key) == null) return;
    _bytes -= _sizes.remove(key) ?? 0;
  }

  void _evict() {
    while (_bytes > maxBytes && _entries.isNotEmpty) {
      _forget(_entries.keys.first);
    }
  }
}
