import 'dart:collection';
import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/vm/code_key.dart';
import 'package:fluffy_js/src/vm/code_snapshot.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/module_code.dart';

export 'package:fluffy_js/src/vm/code_key.dart';
export 'package:fluffy_js/src/vm/code_snapshot.dart';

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

  /// A script [lookup] did not find, brought back from a store that outlives
  /// the process, or `null`. [rebuild] compiles [source] as the key says,
  /// for the functions the stored copy did not hold compiled.
  CachedCode? restore(
    CodeKey key,
    String source,
    FunctionTemplate Function() rebuild,
  );
}

/// Bytes kept between runs under a name, such as files in a profile. A
/// [MemoryCodeCache] reads a script's compiled code from it before compiling
/// and writes the code back on [MemoryCodeCache.flush].
abstract interface class CodeStore {
  /// The bytes saved under [name], or `null`.
  Uint8List? read(String name);

  /// Saves [bytes] under [name]; the store may do it later.
  void write(String name, Uint8List bytes);
}

/// A [CodeStore] that can tell what it holds without reading it.
abstract interface class CodeStoreIndex {
  /// Whether bytes are saved under [name].
  bool holds(String name);
}

/// A [ScriptCodeCache] in memory that keeps the most recently used entries
/// within [maxBytes], over an optional [CodeStore] that keeps scripts
/// between runs.
final class MemoryCodeCache implements ScriptCodeCache {
  MemoryCodeCache({this.maxBytes = 16 << 20, this.codeStore});

  /// The cache every interpreter starts with.
  static final MemoryCodeCache shared = MemoryCodeCache();

  /// The budget; lowering it evicts on the next store.
  int maxBytes;

  /// Where scripts outlive the process; `null` keeps them in memory only.
  CodeStore? codeStore;

  /// Scripts shorter than this are compiled again rather than read from the
  /// store: inline handlers and snippets cost less to compile than a file.
  int minStoredLength = 2048;

  final LinkedHashMap<CodeKey, CachedCode> _entries = LinkedHashMap();
  final Map<CodeKey, int> _sizes = {};

  /// [FunctionTemplate.compilations] when each entry was last measured.
  final Map<CodeKey, int> _measuredAt = {};
  var _bytes = 0;

  /// The compiled size of each entry when the store last saw it, so a flush
  /// writes only scripts that compiled more since.
  final Map<CodeKey, int> _stored = {};

  /// The bytes the entries held when they were last measured.
  int get bytes => _bytes;

  int get length => _entries.length;

  /// Entries let go of over the budget, held only as long as something
  /// else holds their code, as a page still running it does: the code costs
  /// nothing more while it lives, and a reload of that page finds it. A
  /// page as large as the budget no longer pushes its own code out of the
  /// cache as it loads.
  final Map<CodeKey, WeakReference<Object>> _released = {};

  @override
  CachedCode? lookup(CodeKey key) {
    final entry = _entries.remove(key) ?? _revive(key);
    if (entry == null) return null;
    _entries[key] = entry;
    // Measuring walks every compiled function; nothing grew unless some
    // function compiled since the last time.
    if (_measuredAt[key] != FunctionTemplate.compilations) {
      _measure(key, entry);
    }
    return entry;
  }

  @override
  void store(CodeKey key, CachedCode code) {
    final size = code.bytes;
    if (size > maxBytes) return;
    _forget(key);
    _entries[key] = code;
    _sizes[key] = size;
    _measuredAt[key] = FunctionTemplate.compilations;
    _bytes += size;
    _evict();
  }

  @override
  CachedCode? restore(
    CodeKey key,
    String source,
    FunctionTemplate Function() rebuild,
  ) {
    final persistent = codeStore;
    if (persistent == null || !_isStorable(key)) return null;
    final bytes = persistent.read(key.name);
    if (bytes == null) return null;
    final decoded = CodeSnapshot.decode(bytes, source, rebuild);
    if (decoded == null) return null;
    final (:template, :module) = decoded;
    final isModule = key.mode == CodeMode.module;
    if (isModule != (module != null)) return null;
    final code = switch (module) {
      final unit? => CachedCode.module(source, unit),
      null => CachedCode.script(source, template),
    };
    if (module != null) moduleCode[module] = template;
    store(key, code);
    _stored[key] = template.compiledBytes;
    return code;
  }

  /// Writes every script that compiled more functions since the store last
  /// saw it, so the next run starts with them. Returns how many it wrote.
  int flush() {
    final persistent = codeStore;
    if (persistent == null) return 0;
    var written = 0;
    for (final MapEntry(:key, value: code) in _entries.entries) {
      final module = code.module;
      final template = switch (module) {
        final unit? => moduleCode[unit],
        null => code.script,
      };
      if (template == null || !_isStorable(key)) continue;
      final compiled = template.compiledBytes;
      if (compiled <= (_stored[key] ?? 0)) continue;
      _stored[key] = compiled;
      final bytes = CodeSnapshot.encode(
        template,
        code.source,
        module: module,
      );
      if (bytes == null) continue;
      persistent.write(key.name, bytes);
      written++;
    }
    return written;
  }

  bool _isStorable(CodeKey key) => key.length >= minStoredLength;

  /// Whether compiling the source of [key] would find its code: in memory,
  /// or in a store that can tell without reading it.
  bool knows(CodeKey key) {
    if (_entries.containsKey(key)) return true;
    if (_released[key]?.target != null) return true;
    return switch (codeStore) {
      final CodeStoreIndex index when _isStorable(key) => index.holds(key.name),
      _ => false,
    };
  }

  void clear() {
    _entries.clear();
    _released.clear();
    _sizes.clear();
    _measuredAt.clear();
    _stored.clear();
    _bytes = 0;
  }

  void _measure(CodeKey key, CachedCode entry) {
    final size = entry.bytes;
    _bytes += size - (_sizes[key] ?? 0);
    _sizes[key] = size;
    _measuredAt[key] = FunctionTemplate.compilations;
    _evict();
  }

  void _forget(CodeKey key) {
    if (_entries.remove(key) == null) return;
    _bytes -= _sizes.remove(key) ?? 0;
    _measuredAt.remove(key);
    _stored.remove(key);
  }

  void _evict() {
    while (_bytes > maxBytes && _entries.isNotEmpty) {
      final key = _entries.keys.first;
      final entry = _entries[key];
      _forget(key);
      if (entry != null) _release(key, entry);
    }
  }

  void _release(CodeKey key, CachedCode entry) {
    final Object? code = entry.script ?? entry.module;
    if (code == null) return;
    _released[key] = WeakReference(code);
    if (_released.length > _entries.length * 2 + 256) {
      _released.removeWhere((_, held) => held.target == null);
    }
  }

  /// Takes back an entry let go of whose code is still alive.
  CachedCode? _revive(CodeKey key) {
    final code = _released.remove(key)?.target;
    final revived = switch (code) {
      final FunctionTemplate script => CachedCode.script(
        script.sourceText,
        script,
      ),
      final ModuleUnit unit => switch (moduleCode[unit]) {
        final wrapper? => CachedCode.module(wrapper.sourceText, unit),
        null => null,
      },
      _ => null,
    };
    if (revived == null) return null;
    _entries[key] = revived;
    _sizes[key] = 0;
    _measure(key, revived);
    return revived;
  }
}
