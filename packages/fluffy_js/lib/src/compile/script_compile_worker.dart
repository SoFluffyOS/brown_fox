import 'dart:async';
import 'dart:collection';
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

  /// The template whose functions are the script's or module's top-level
  /// ones: the script's, or the module's function inside its wrapper.
  FunctionTemplate? get _outermost =>
      script ?? moduleWrapper?.functions.singleOrNull;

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
/// The worker never asks back before it compiles: whoever sends a script
/// first checks it does not have the code already ([CodeKey.ofBytes]), so a
/// compile does not wait for the isolate that runs scripts to be free, and
/// that isolate takes the code at its first turn after it is done.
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

  /// Scripts sent back whose outermost functions the worker goes on
  /// compiling, by request.
  final Map<int, FunctionTemplate> _aheadOf = {};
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

  /// Scripts sent to be compiled, and those whose code came back compiled,
  /// for tests and profiling.
  int requested = 0;
  int compiled = 0;

  /// Function bodies compiled here after their script came back and taken
  /// before their first call, for tests and profiling.
  int bodiesAhead = 0;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// Decodes [bytes] as UTF-8 and compiles them as a classic script, or as
  /// a module with [module], as an interpreter whose function bodies under
  /// [lazyThreshold] characters are parsed with their script would.
  /// Completes with `null` when the script does not compile or the worker
  /// closed; the caller then compiles it where it runs, which reports the
  /// error as the page expects.
  Future<CompiledScript?> compileBytes(
    Uint8List bytes, {
    bool module = false,
    int lazyThreshold = defaultLazyBodyThreshold,
  }) {
    if (_closed) return Future.value();
    final id = _nextId++;
    final completer = Completer<CompiledScript?>();
    _pending[id] = completer;
    requested++;
    _requests.send(_CompileRequest(id, bytes, module, lazyThreshold));
    return completer.future;
  }

  void _answered(Object? message) {
    switch (message) {
      case _CompileReply(id: final id, compiled: final code, :final ahead):
        if (code != null) compiled++;
        if (code?._outermost case final outermost? when ahead) {
          _aheadOf[id] = outermost;
        }
        _pending.remove(id)?.complete(code);
      case _Bodies(:final id, :final indices, :final bodies, :final last):
        final script = _aheadOf[id];
        if (last) _aheadOf.remove(id);
        if (script == null) return;
        final functions = script.functions;
        for (var at = 0; at < indices.length; at++) {
          final index = indices[at];
          if (index >= functions.length) continue;
          if (functions[index].takeAhead(bodies[at])) bodiesAhead++;
        }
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
    _aheadOf.clear();
  }
}

final class _CompileRequest {
  const _CompileRequest(this.id, this.bytes, this.module, this.lazyThreshold);

  final int id;
  final Uint8List bytes;
  final bool module;
  final int lazyThreshold;
}

final class _CompileReply {
  const _CompileReply(this.id, this.compiled, {this.ahead = false});

  final int id;
  final CompiledScript? compiled;

  /// Whether [_Bodies] for the script's outermost functions follow.
  final bool ahead;
}

/// Bodies of a script's outermost functions, compiled after the script was
/// sent back, for the functions at [indices] of its template.
final class _Bodies {
  const _Bodies(this.id, this.indices, this.bodies, {required this.last});

  final int id;
  final Int32List indices;
  final List<FunctionTemplate> bodies;

  /// Whether no more bodies of the script follow.
  final bool last;
}

/// A script whose outermost function bodies the worker compiles while it
/// has nothing else to do.
final class _AheadJob {
  _AheadJob(this.id, this.script);

  final int id;
  final FunctionTemplate script;
  var next = 0;
  var compiledLength = 0;
}

/// Compiles the bodies of the functions a script defines at its top level,
/// such as the modules of a bundle that the script registers and the page
/// requires as it starts, between requests, a slice at a time, and sends
/// them back for their first call to find compiled. A body called before
/// its batch arrives is compiled where it runs, and the batch's copy is
/// dropped.
final class _CompileAhead {
  _CompileAhead(this.replies);

  final SendPort replies;

  /// Work per turn of the worker's loop, so a request waits at most this.
  static const slice = Duration(milliseconds: 4);

  /// Source of a script's bodies compiled ahead at most, so a large bundle
  /// whose modules mostly never run does not fill memory with their code.
  static const maxLength = 512 * 1024;

  final Queue<_AheadJob> _jobs = Queue();
  var _scheduled = false;

  /// Whether [script] has bodies to compile ahead, in which case they are
  /// queued and follow its reply.
  bool plan(int id, FunctionTemplate script) {
    if (!script.functions.any((inner) => inner.isPending)) return false;
    _jobs.add(_AheadJob(id, script));
    _schedule();
    return true;
  }

  void _schedule() {
    if (_scheduled || _jobs.isEmpty) return;
    _scheduled = true;
    Timer.run(_run);
  }

  void _run() {
    _scheduled = false;
    final clock = Stopwatch()..start();
    final budget = slice.inMicroseconds;
    while (_jobs.isNotEmpty && clock.elapsedMicroseconds < budget) {
      final job = _jobs.first;
      final functions = job.script.functions;
      final indices = <int>[];
      final bodies = <FunctionTemplate>[];
      while (job.next < functions.length &&
          job.compiledLength < maxLength &&
          clock.elapsedMicroseconds < budget) {
        final index = job.next++;
        final inner = functions[index];
        if (!inner.isPending) continue;
        try {
          inner.ensureCompiled();
        } on Object {
          continue;
        }
        job.compiledLength += inner.sourceEnd - inner.sourceStart;
        indices.add(index);
        bodies.add(inner);
      }
      final last =
          job.next >= functions.length || job.compiledLength >= maxLength;
      if (last) _jobs.removeFirst();
      if (indices.isEmpty && !last) continue;
      replies.send(
        _Bodies(job.id, Int32List.fromList(indices), bodies, last: last),
      );
    }
    _schedule();
  }
}

void _workerMain(SendPort replies) {
  final requests = ReceivePort('script compile requests');
  replies.send(requests.sendPort);
  final ahead = _CompileAhead(replies);
  void reply(int id, CompiledScript? compiled) {
    final planned = switch (compiled?._outermost) {
      final FunctionTemplate outermost => ahead.plan(id, outermost),
      null => false,
    };
    replies.send(_CompileReply(id, compiled, ahead: planned));
  }

  requests.listen((message) {
    if (message is! _CompileRequest) return;
    final source = utf8.decode(message.bytes, allowMalformed: true);
    reply(message.id, _compileOrNull(message, source));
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
