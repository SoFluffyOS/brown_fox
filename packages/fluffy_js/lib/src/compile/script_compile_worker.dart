import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/src/parser/parser.dart';
import 'package:fluffy_js/src/vm/code_cache.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/module_code.dart';

/// A script lexed, parsed and compiled on the [ScriptCompileWorker], ready
/// for an interpreter's code cache: running its source then compiles
/// nothing but the function bodies the parser left for their first call.
final class CompiledScript {
  const CompiledScript._({
    required this.source,
    required this.key,
    this.script,
    this.module,
    this.moduleWrapper,
  });

  /// The decoded text of the script.
  final String source;
  final CodeKey key;
  final FunctionTemplate? script;
  final ModuleUnit? module;

  /// The compiled wrapper of [module].
  final FunctionTemplate? moduleWrapper;

  /// A script the worker did not compile, since the code it would make is
  /// known here already: running [source] finds it.
  const CompiledScript._known({required this.source, required this.key})
    : script = null,
      module = null,
      moduleWrapper = null;

  /// Puts the code where an interpreter compiling [source] looks first,
  /// unless [cache] holds it already.
  void storeIn(ScriptCodeCache cache) {
    final known = cache.lookup(key);
    if (known != null && known.source == source) return;
    switch ((script, module)) {
      case (final FunctionTemplate template, _):
        cache.store(key, CachedCode.script(source, template));
      case (_, final ModuleUnit unit):
        final wrapper = moduleWrapper;
        if (wrapper != null) moduleCode[unit] = wrapper;
        cache.store(key, CachedCode.module(source, unit));
      case _:
        break;
    }
  }
}

/// A long-lived isolate that decodes, lexes, parses and compiles page
/// scripts as their files arrive, so the isolate that runs them only runs
/// them. Scripts of [minimumLength] bytes or more always go; smaller ones
/// down to [idleLength] go while the worker has nothing else to do, as
/// [takes] says: receiving their code costs the isolate that runs them a
/// fifth of compiling them there, but one behind others waits for them.
///
/// With `known`, the worker first sends back the script's text and key,
/// and compiles it only when the code is not known where it runs already,
/// as for a page loaded again or code a store kept from an earlier run.
///
/// The templates come back as copies made by the worker, which reach the
/// receiving isolate without a copy there.
final class ScriptCompileWorker {
  ScriptCompileWorker._(
    this._isolate,
    this._requests,
    this._port,
    Stream<Object?> replies,
  ) {
    _replies = replies.listen(_answered);
  }

  /// Scripts at least this long are always worth the hop.
  static const int minimumLength = 16 * 1024;

  /// Scripts shorter than [minimumLength] but at least this long go when
  /// no other compile waits; github.com's 48 chunks under 16 KB compiled in
  /// 13 ms here and cost 2.7 ms to receive.
  static const int idleLength = 1024;

  final Isolate _isolate;
  final SendPort _requests;
  final ReceivePort _port;
  late final StreamSubscription<Object?> _replies;
  final Map<int, Completer<CompiledScript?>> _pending = {};
  final Map<int, bool Function(CodeKey key)> _knownChecks = {};
  var _nextId = 0;
  var _closed = false;

  /// Starts the worker isolate.
  static Future<ScriptCompileWorker> spawn() async {
    final port = ReceivePort('script compile worker');
    final replies = port.asBroadcastStream();
    final handshake = replies.firstWhere((message) => message is SendPort);
    final isolate = await Isolate.spawn(
      _workerMain,
      port.sendPort,
      debugName: 'script compile worker',
    );
    final requests = await handshake;
    if (requests is! SendPort) throw StateError('no worker port');
    return ScriptCompileWorker._(isolate, requests, port, replies);
  }

  /// Whether a script of [length] bytes is worth the hop.
  static bool shouldCompile(int length) => length >= minimumLength;

  /// Whether a script of [length] bytes goes to the worker now: always
  /// past [minimumLength], down to [idleLength] while nothing waits.
  bool takes(int length) {
    if (_closed) return false;
    if (length >= minimumLength) return true;
    return length >= idleLength && _pending.isEmpty;
  }

  /// Compiles waiting for an answer.
  int get pendingCount => _pending.length;

  /// Scripts whose code came back compiled, and those the worker left
  /// since their code was known where they run, for tests and profiling.
  int compiled = 0;
  int skipped = 0;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// Decodes [bytes] as UTF-8 and compiles them as a classic script, or as
  /// a module with [module], as an interpreter whose function bodies under
  /// [lazyThreshold] characters are parsed with their script would.
  /// Completes with `null` when the script does not compile or the worker
  /// closed; the caller then compiles it where it runs, which reports the
  /// error as the page expects.
  ///
  /// With [known], the worker sends the text and key back first and the
  /// script is compiled only when [known] says the code is not had here; a
  /// known one completes with the text alone.
  Future<CompiledScript?> compileBytes(
    Uint8List bytes, {
    bool module = false,
    int lazyThreshold = defaultLazyBodyThreshold,
    bool Function(CodeKey key)? known,
  }) {
    if (_closed) return Future.value();
    final id = _nextId++;
    final completer = Completer<CompiledScript?>();
    _pending[id] = completer;
    if (known != null) _knownChecks[id] = known;
    _requests.send(
      _CompileRequest(id, bytes, module, lazyThreshold, asks: known != null),
    );
    return completer.future;
  }

  void _answered(Object? message) {
    switch (message) {
      case _CompileReply(id: final id, compiled: final code):
        _knownChecks.remove(id);
        if (code != null) compiled++;
        _pending.remove(id)?.complete(code);
      case _Decoded(:final id, :final source, :final key):
        final known = _knownChecks.remove(id)?.call(key) ?? false;
        _requests.send(_Decision(id, compile: !known));
        if (!known) return;
        skipped++;
        _pending
            .remove(id)
            ?.complete(CompiledScript._known(source: source, key: key));
    }
  }

  /// Stops the worker. Compiles still waiting complete with `null`.
  void close() {
    if (_closed) return;
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    unawaited(_replies.cancel());
    _port.close();
    for (final waiting in _pending.values) {
      waiting.complete();
    }
    _pending.clear();
    _knownChecks.clear();
  }
}

final class _CompileRequest {
  const _CompileRequest(
    this.id,
    this.bytes,
    this.module,
    this.lazyThreshold, {
    required this.asks,
  });

  final int id;
  final Uint8List bytes;
  final bool module;
  final int lazyThreshold;

  /// Whether to send the text and key first and wait for a [_Decision].
  final bool asks;
}

/// The text and key of a script whose request asks before it compiles.
final class _Decoded {
  const _Decoded(this.id, this.source, this.key);

  final int id;
  final String source;
  final CodeKey key;
}

/// Whether to compile a script the worker sent [_Decoded] for.
final class _Decision {
  const _Decision(this.id, {required this.compile});

  final int id;
  final bool compile;
}

final class _CompileReply {
  const _CompileReply(this.id, this.compiled);

  final int id;
  final CompiledScript? compiled;
}

void _workerMain(SendPort replies) {
  final requests = ReceivePort('script compile requests');
  replies.send(requests.sendPort);
  // Requests waiting for a decision, with their text.
  final asked = <int, (_CompileRequest, String)>{};
  requests.listen((message) {
    switch (message) {
      case _CompileRequest(:final id, :final asks) when asks:
        final source = utf8.decode(message.bytes, allowMalformed: true);
        final mode = switch (message.module) {
          true => CodeMode.module,
          false => CodeMode.script,
        };
        asked[id] = (message, source);
        replies.send(
          _Decoded(id, source, CodeKey.of(source, mode, message.lazyThreshold)),
        );
      case final _CompileRequest request:
        final source = utf8.decode(request.bytes, allowMalformed: true);
        replies.send(
          _CompileReply(request.id, _compileOrNull(request, source)),
        );
      case _Decision(:final id, :final compile):
        final waiting = asked.remove(id);
        if (waiting == null || !compile) return;
        final (request, source) = waiting;
        replies.send(_CompileReply(id, _compileOrNull(request, source)));
    }
  });
}

CompiledScript? _compileOrNull(_CompileRequest request, String source) {
  try {
    return _compile(request, source);
  } on Object {
    return null;
  }
}

CompiledScript _compile(_CompileRequest request, String source) {
  final threshold = request.lazyThreshold;
  final parser = Parser(source, lazy: true, lazyThreshold: threshold);
  if (request.module) {
    final unit = parser.parseModule();
    return CompiledScript._(
      source: source,
      key: CodeKey.of(source, CodeMode.module, threshold),
      module: unit,
      moduleWrapper: compileModuleWrapper(unit, source),
    );
  }
  final template = Compiler(source).compileProgram(parser.parseProgram());
  return CompiledScript._(
    source: source,
    key: CodeKey.of(source, CodeMode.script, threshold),
    script: template,
  );
}
