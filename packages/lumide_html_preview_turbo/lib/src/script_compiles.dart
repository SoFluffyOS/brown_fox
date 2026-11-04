import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Compiles the script files of a page on a [ScriptCompileWorker] as they
/// arrive, before the page or the parser reaches them, so this isolate only
/// runs them.
final class ScriptCompiles {
  ScriptCompiles(this.worker);

  /// Where scripts of [ScriptCompileWorker.minimumLength] bytes or more are
  /// decoded, parsed and compiled. The host owns and closes it.
  final ScriptCompileWorker? worker;

  /// Script files the page names, by address, and whether each is a module,
  /// as its element or preload says.
  final Map<String, bool> _modes = {};

  /// Compiles begun as script files arrived, by address, with whether each
  /// was compiled as a module.
  final Map<String, ({bool module, Future<CompiledScript?> code})> _compiling =
      {};

  /// The page names the script at [address].
  void named(String address, {required bool module}) =>
      _modes[address] = module;

  /// A new page: the compiles of the last one are forgotten.
  void clear() {
    _modes.clear();
    _compiling.clear();
  }

  /// Starts compiling the script at [address] on the worker as soon as it
  /// arrived, so it is ready when its turn comes.
  void arrived(LoaderSession session, String address) {
    final compiler = worker;
    final remote = session.remote;
    final module = _modes[address];
    if (compiler == null ||
        compiler.isClosed ||
        remote == null ||
        module == null) {
      return;
    }
    if (_compiling.containsKey(address)) return;
    final bytes = remote.bytesIfDone(address);
    if (bytes == null || !compiler.takes(bytes.length)) return;
    const threshold = defaultLazyBodyThreshold;
    if (_knowsCode(session, bytes, module: module, lazyThreshold: threshold)) {
      return;
    }
    _compiling[address] = (
      module: module,
      code: compiler.compileBytes(
        bytes,
        module: module,
        lazyThreshold: threshold,
      ),
    );
  }

  /// Whether the script at [address] is, or will be, compiled on the
  /// worker.
  bool elsewhere(LoaderSession session, String address) {
    final compiler = worker;
    final remote = session.remote;
    if (compiler == null || compiler.isClosed || remote == null) return false;
    if (_compiling.containsKey(address)) return true;
    final bytes = remote.bytesIfDone(address);
    return bytes != null && ScriptCompileWorker.shouldCompile(bytes.length);
  }

  /// The compile of a script wanted now: one begun on arrival, or a new one
  /// on the worker for a large script whose code is not had here. A small
  /// one compiles here (`null`): the round trip to the worker would hold
  /// the page's next script longer than the compile takes.
  Future<CompiledScript?>? compile(
    LoaderSession session,
    String address,
    Uint8List bytes, {
    required bool module,
    required int lazyThreshold,
  }) {
    final compiler = worker;
    if (compiler == null) return null;
    final early = _compiling[address];
    final offThread =
        early != null ||
        (ScriptCompileWorker.shouldCompile(bytes.length) &&
            !_knowsCode(
              session,
              bytes,
              module: module,
              lazyThreshold: lazyThreshold,
            ));
    if (!offThread) return null;
    return switch (early) {
      (module: final kind, :final code)
          when kind == module && lazyThreshold == defaultLazyBodyThreshold =>
        code,
      _ => compiler.compileBytes(
        bytes,
        module: module,
        lazyThreshold: lazyThreshold,
      ),
    };
  }

  /// Whether the code of a script is had here already, in memory or in a
  /// store that kept it, so the worker need not compile it. Told here
  /// rather than by the worker: asking back would hold the compile, and
  /// then the script, until this isolate is free to answer, which on
  /// react.dev was after the first frame and a script's timers, 40 to
  /// 60 ms later.
  bool _knowsCode(
    LoaderSession session,
    Uint8List bytes, {
    required bool module,
    required int lazyThreshold,
  }) {
    final mode = switch (module) {
      true => CodeMode.module,
      false => CodeMode.script,
    };
    final key = CodeKey.ofBytes(bytes, mode, lazyThreshold);
    return switch (session.shownRuntime?.vm.codeCache ??
        MemoryCodeCache.shared) {
      final MemoryCodeCache cache => cache.knows(key),
      final ScriptCodeCache other => other.lookup(key) != null,
    };
  }
}
