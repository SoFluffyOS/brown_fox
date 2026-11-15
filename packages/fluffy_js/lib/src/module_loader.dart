import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/module_code.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// One loaded ES module.
final class ModuleRecord {
  ModuleRecord(this.url, this.namespace);

  final String url;

  /// What `import * as ns` gives: a frozen-looking object of live getters.
  final JsObject namespace;
  final Map<String, ModuleRecord> dependencies = {};

  /// 0 linking, 1 linked, 2 evaluating, 3 evaluated, 4 failed.
  var state = 0;
  Object? error;

  JsGenerator? _generator;
  JsClosure? _asyncBody;
  List<Object?> _arguments = const [];

  /// The promise of an async module (or one that waited for one).
  JsPromise? done;
}

/// Loads ES modules for a page: it parses and links each module and the ones
/// it imports, runs them dependencies first, and answers dynamic `import()`.
///
/// A module without top-level `await` compiles to a generator. Linking runs
/// its first step, which creates its exports and hoists its functions, so a
/// cycle sees the other side's functions. Evaluating runs the rest.
final class ModuleLoader {
  ModuleLoader(this.vm, this.baseUrl, this.read);

  final Interpreter vm;

  /// The page's address, for `import.meta.url`.
  final String Function() baseUrl;

  /// Source text of the module at a resolved specifier, or `null`.
  final String? Function(String url) read;

  final Map<String, ModuleRecord> _records = {};

  /// Modules parsed ahead of linking, by address, with their source.
  final Map<String, (ModuleUnit, String)> _parsed = {};

  /// Fetches a module that [read] cannot supply yet and calls back with its
  /// text, or `null` when it failed. It may call back at once. Without it a
  /// missing module is an error when it is linked.
  void Function(String url, void Function(String? source) done)? fetch;

  /// Runs [action] as a task of the page: with a fuel budget, reporting what
  /// it throws, and running promise callbacks after it.
  void Function(void Function() action)? runTask;

  /// How long compiling the code of modules that arrived may take in one
  /// event-loop turn before they run, read as each arrives; `null` leaves
  /// each function body to compile at its first call, while the module
  /// runs. A large bundle's module calls most of its functions as it
  /// starts: github.com's 2.4 MB chunk compiled them in the task that ran
  /// it, 110 ms of the 290 it held the isolate.
  Duration? Function()? compileSlice;

  /// The code compiled ahead, in arrival order, and what waits for it.
  final Queue<_AheadModule> _ahead = Queue();
  final List<void Function()> _afterAhead = [];
  Timer? _aheadTurn;

  /// Top-level function bodies compiled ahead of their first call, for
  /// tests and profiling.
  int bodiesAhead = 0;

  /// `<script type="importmap">` entries for bare specifiers.
  final Map<String, String> importMap = {};

  /// Reads an import map script's JSON.
  void addImportMap(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return;
      final imports = decoded['imports'];
      if (imports is! Map) return;
      imports.forEach((key, value) {
        if (key is String && value is String) importMap[key] = value;
      });
    } on FormatException {
      return;
    }
  }

  String resolve(String specifier, String from) {
    final mapped = _mapped(specifier);
    if (mapped != null) {
      final absolute = Uri.tryParse(mapped);
      if (absolute != null && absolute.hasScheme) return mapped;
      return Uri.parse(from).resolve(mapped).toString();
    }
    final isRelative =
        specifier.startsWith('./') ||
        specifier.startsWith('../') ||
        specifier.startsWith('/');
    final parsed = Uri.tryParse(specifier);
    if (!isRelative && !(parsed?.hasScheme ?? false)) {
      throw JsThrow(
        vm.makeError(
          'TypeError',
          'Failed to resolve module specifier "$specifier". Relative '
              'references must start with "/", "./" or "../".',
        ),
      );
    }
    return Uri.parse(from).resolve(specifier).toString();
  }

  String? _mapped(String specifier) {
    final exact = importMap[specifier];
    if (exact != null) return exact;
    String? best;
    for (final key in importMap.keys) {
      if (key.endsWith('/') && specifier.startsWith(key)) {
        if (best == null || key.length > best.length) best = key;
      }
    }
    if (best == null) return null;
    return '${importMap[best]}${specifier.substring(best.length)}';
  }

  /// Fetches and parses the module at [url], or [given] as its text, and
  /// everything it imports, then calls [done]. A module that cannot be had
  /// is left for linking to report, so [done] always runs. It runs at once
  /// when nothing is missing, unless [compileSlice] has code compiled ahead
  /// first, in turns of its own.
  void prepare(String url, void Function() done, {String? given}) {
    final visited = <String>{};
    // The walk itself counts as pending until it has visited everything it
    // can reach without waiting.
    var pending = 1;
    var finished = false;

    void finish() {
      if (pending > 0 || finished) return;
      finished = true;
      _whenCompiled(done);
    }

    late void Function(String address, String? text) visit;

    void parseAndFollow(String address, String text) {
      final ModuleUnit unit;
      try {
        unit = vm.parseModule(text);
      } on JsSyntaxError {
        return;
      }
      _parsed[address] = (unit, text);
      _compileAhead(unit, text);
      for (final request in unit.requests) {
        final String target;
        try {
          target = resolve(request, address);
        } on JsThrow {
          continue;
        }
        visit(target, null);
      }
    }

    visit = (address, text) {
      if (_records.containsKey(address) || !visited.add(address)) return;
      final cached = _parsed[address];
      if (cached != null) {
        parseAndFollow(address, cached.$2);
        return;
      }
      final source = text ?? read(address);
      if (source != null) {
        parseAndFollow(address, source);
        return;
      }
      final loader = fetch;
      if (loader == null) return;
      pending++;
      loader(address, (loaded) {
        void arrived() {
          pending--;
          if (loaded != null) parseAndFollow(address, loaded);
          finish();
        }

        switch (runTask) {
          case final task?:
            task(arrived);
          case null:
            arrived();
        }
      });
    };

    visit(url, given);
    pending--;
    finish();
  }

  /// Queues the code of [unit] to compile before it runs, when modules
  /// compile ahead.
  void _compileAhead(ModuleUnit unit, String source) {
    if (compileSlice?.call() == null) return;
    _ahead.add(_AheadModule(unit, source));
    _nextAheadTurn();
  }

  /// Calls [done] once the code queued so far is compiled.
  void _whenCompiled(void Function() done) {
    if (_ahead.isEmpty) {
      done();
      return;
    }
    _afterAhead.add(done);
  }

  void _nextAheadTurn() {
    if (_aheadTurn != null) return;
    _aheadTurn = Timer(Duration.zero, _aheadSlice);
  }

  /// Compiles queued code until the slice is used, at least one piece, and
  /// goes on in the next turn; once all is compiled, what waited for it
  /// goes on as a task of the page.
  void _aheadSlice() {
    _aheadTurn = null;
    if (_closed) return;
    final budget = compileSlice?.call() ?? Duration.zero;
    final clock = Stopwatch()..start();
    var worked = false;
    while (_ahead.isNotEmpty && !(worked && clock.elapsed >= budget)) {
      final piece = _ahead.first.compileNext();
      if (piece == _AheadPiece.none) _ahead.removeFirst();
      if (piece == _AheadPiece.body) bodiesAhead++;
      worked = true;
    }
    if (_ahead.isNotEmpty) {
      _nextAheadTurn();
      return;
    }
    final waiting = List.of(_afterAhead);
    _afterAhead.clear();
    for (final done in waiting) {
      switch (runTask) {
        case final task?:
          task(done);
        case null:
          done();
      }
    }
  }

  var _closed = false;

  /// Stops compiling ahead; what waits for it is dropped.
  void close() {
    _closed = true;
    _aheadTurn?.cancel();
    _aheadTurn = null;
    _ahead.clear();
    _afterAhead.clear();
  }

  /// Runs the module [source] known as [url], with its imports. A slice
  /// of time may stop it, and the rest runs when the interpreter resumes.
  void runSource(String url, String source) {
    final existing = _records[url];
    if (existing != null) {
      _finish(existing);
      return;
    }
    _finish(_link(url, source));
  }

  /// Loads, links and runs the module at [url].
  void run(String url) => _finish(_link(url, null));

  void _finish(ModuleRecord record) => _evaluateThen(
    record,
    (_) {
      if (record.state == 4) throw JsThrow(record.error);
    },
    (error) => throw JsThrow(error),
  );

  ModuleRecord _link(String url, String? given) {
    final existing = _records[url];
    if (existing != null) {
      if (existing.state == 4) throw JsThrow(existing.error);
      return existing;
    }
    final prepared = _parsed.remove(url);
    final source = switch (prepared) {
      (_, final text) => text,
      null => given ?? read(url),
    };
    if (source == null) {
      throw JsThrow(
        vm.makeError('TypeError', 'Failed to fetch module "$url"'),
      );
    }
    final ModuleUnit unit;
    try {
      unit = switch (prepared) {
        (final ready, _) => ready,
        null => vm.parseModule(source),
      };
    } on JsSyntaxError catch (error) {
      throw JsThrow(
        vm.makeError(
          'SyntaxError',
          '${error.message} (line ${error.line}) in $url',
        ),
      );
    }
    final namespace = JsObject(null)
      ..put('@@toStringTag', 'Module')
      ..nonEnumerable = {'@@toStringTag'};
    final record = ModuleRecord(url, namespace);
    _records[url] = record;
    try {
      for (final request in unit.requests) {
        final target = resolve(request, url);
        record.dependencies[request] = _link(target, null);
      }
      for (final reExport in unit.reExports) {
        _forward(record, reExport);
      }
      final closure = vm.instantiateModule(unit, source);
      record._arguments = [
        vm.makeNative('export', (_, args) {
          final name = vm.toStringValue(argAt(args, 0));
          final getter = argAt(args, 1);
          if (getter is JsFunction) {
            namespace.put(name, Accessor(getter: getter));
          }
          return undefined;
        }, arity: 2),
        vm.makeNative('import', (_, args) {
          final dependency =
              record.dependencies[vm.toStringValue(argAt(args, 0))];
          if (dependency == null) {
            vm.throwError('TypeError', 'Module was not linked');
          }
          return dependency.namespace;
        }, arity: 1),
        vm.makeNative(
          'dynamicImport',
          (_, args) => dynamicImport(vm.toStringValue(argAt(args, 0)), url),
          arity: 1,
        ),
        _metaFor(url),
      ];
      if (unit.isAsync) {
        record._asyncBody = closure;
      } else {
        final generator = vm.callFunction(
          closure,
          undefined,
          record._arguments,
        );
        if (generator is JsGenerator) {
          record._generator = generator;
          vm.resumeGenerator(generator, undefined, 0);
        }
      }
      record.state = 1;
      return record;
    } on JsThrow catch (thrown) {
      record
        ..state = 4
        ..error = thrown.value;
      rethrow;
    }
  }

  JsObject _metaFor(String url) {
    final meta = JsObject(null);
    final absolute = switch (Uri.tryParse(url)) {
      final Uri parsed when parsed.hasScheme => url,
      _ => Uri.tryParse(baseUrl())?.resolve(url).toString() ?? url,
    };
    meta.put('url', absolute);
    return meta;
  }

  /// `export { a as b } from`, `export * from` and `export * as n from`.
  void _forward(ModuleRecord record, ReExport reExport) {
    final source = record.dependencies[reExport.request];
    if (source == null) return;
    if (reExport.exported == '*') {
      // Everything the other module exports except its default, forwarded
      // as the other module defines it.
      final names = source.namespace.rawKeys.toList();
      for (final name in names) {
        if (name == 'default' || name.startsWith('@@')) continue;
        if (record.namespace.rawHas(name)) continue;
        _forwardName(record, name, source, name);
      }
      return;
    }
    if (reExport.imported == '*') {
      final namespace = source.namespace;
      record.namespace.put(
        reExport.exported,
        Accessor(
          getter: vm.makeNative('get', (_, _) => namespace),
        ),
      );
      return;
    }
    _forwardName(record, reExport.exported, source, reExport.imported);
  }

  void _forwardName(
    ModuleRecord record,
    String exported,
    ModuleRecord source,
    String imported,
  ) {
    record.namespace.put(
      exported,
      Accessor(
        getter: vm.makeNative(
          'get',
          (_, _) => vm.getProp(source.namespace, imported),
        ),
      ),
    );
  }

  /// Runs [record] after the modules it imports, dependencies first, and
  /// hands [then] its promise when it or something it imports uses
  /// top-level `await`, or [fail] what one of them threw. A module's body
  /// may be sliced: the modules after it run when it is done.
  void _evaluateThen(
    ModuleRecord record,
    void Function(JsPromise?) then,
    void Function(Object? error) fail,
  ) {
    if (record.state >= 2) {
      then(record.done);
      return;
    }
    final order = <ModuleRecord>[];
    void visit(ModuleRecord next) {
      if (next.state >= 2) return;
      next.state = 2;
      for (final dependency in next.dependencies.values) {
        visit(dependency);
      }
      order.add(next);
    }

    visit(record);
    _evaluateFrom(order, 0, () => then(record.done), fail);
  }

  /// Evaluates [order] from [start] on, then calls [then].
  void _evaluateFrom(
    List<ModuleRecord> order,
    int start,
    void Function() then,
    void Function(Object? error) fail,
  ) {
    for (var index = start; index < order.length; index++) {
      final record = order[index];
      final waits = <JsPromise>[];
      for (final dependency in record.dependencies.values) {
        if (dependency.state == 4) {
          record
            ..state = 4
            ..error = dependency.error;
          fail(dependency.error);
          return;
        }
        final pending = dependency.done;
        if (pending != null && pending.state == 0) waits.add(pending);
      }
      if (waits.isNotEmpty) {
        _evaluateAfter(record, waits);
        continue;
      }
      final generator = record._generator;
      if (generator == null) {
        record.state = 3;
        try {
          if (_runAsyncBody(record) case final promise?) {
            record.done = promise;
          }
        } on JsThrow catch (thrown) {
          fail(thrown.value);
          return;
        }
        continue;
      }
      var inline = true;
      var finishedInline = false;
      final next = index + 1;
      vm.resumeGeneratorThen(
        generator,
        (_) {
          record.state = 3;
          if (inline) {
            finishedInline = true;
            return;
          }
          _evaluateFrom(order, next, then, fail);
        },
        onError: (error) {
          record
            ..state = 4
            ..error = error;
          fail(error);
        },
      );
      inline = false;
      if (!finishedInline) return;
    }
    then();
  }

  /// Calls the body of a module with top-level `await`; its promise.
  JsPromise? _runAsyncBody(ModuleRecord record) {
    final async = record._asyncBody;
    if (async == null) return null;
    try {
      final result = vm.callFunction(async, undefined, record._arguments);
      return switch (result) {
        final JsPromise promise => promise,
        _ => null,
      };
    } on JsThrow catch (thrown) {
      record
        ..state = 4
        ..error = thrown.value;
      rethrow;
    }
  }

  /// Runs [record] once the modules it waits for have settled.
  void _evaluateAfter(ModuleRecord record, List<JsPromise> waits) {
    Object? body() {
      try {
        final generator = record._generator;
        if (generator != null) {
          vm.resumeGenerator(generator, undefined, 0);
          return null;
        }
        final async = record._asyncBody;
        if (async != null) {
          return vm.callFunction(async, undefined, record._arguments);
        }
        return null;
      } on JsThrow catch (thrown) {
        record
          ..state = 4
          ..error = thrown.value;
        rethrow;
      }
    }

    final promise = vm.newPromise();
    record.done = promise;
    var remaining = waits.length;
    for (final wait in waits) {
      vm.promiseThen(
        wait,
        vm.makeNative('', (_, _) {
          remaining--;
          if (remaining > 0) return undefined;
          try {
            final result = body();
            record.state = 3;
            if (result is JsPromise) {
              vm.promiseThen(
                result,
                vm.makeNative('', (_, _) {
                  vm.resolvePromise(promise, undefined);
                  return undefined;
                }),
                vm.makeNative('', (_, args) {
                  vm.rejectPromise(promise, argAt(args, 0));
                  return undefined;
                }),
              );
            } else {
              vm.resolvePromise(promise, undefined);
            }
          } on JsThrow catch (thrown) {
            vm.rejectPromise(promise, thrown.value);
          }
          return undefined;
        }),
        vm.makeNative('', (_, args) {
          record
            ..state = 4
            ..error = argAt(args, 0);
          vm.rejectPromise(promise, argAt(args, 0));
          return undefined;
        }),
      );
    }
  }

  /// `import(specifier)` from the module at [from].
  JsPromise dynamicImport(String specifier, String from) {
    final result = vm.newPromise();
    final String target;
    try {
      target = resolve(specifier, from);
    } on JsThrow catch (thrown) {
      vm.rejectPromise(result, thrown.value);
      return result;
    }
    // The module and its imports may still be on their way; the promise
    // settles when they are in.
    var waited = false;
    void settle(ModuleRecord record, JsPromise? pending) {
      if (record.state == 4) {
        vm.rejectPromise(result, record.error);
        return;
      }
      if (pending == null || pending.state != 0) {
        vm.resolvePromise(result, record.namespace);
        return;
      }
      vm.promiseThen(
        pending,
        vm.makeNative('', (_, _) {
          vm.resolvePromise(result, record.namespace);
          return undefined;
        }),
        vm.makeNative('', (_, args) {
          vm.rejectPromise(result, argAt(args, 0));
          return undefined;
        }),
      );
    }

    void link() {
      try {
        final record = _link(target, null);
        _evaluateThen(
          record,
          (pending) => settle(record, pending),
          (error) => vm.rejectPromise(result, error),
        );
      } on JsThrow catch (thrown) {
        vm.rejectPromise(result, thrown.value);
      }
    }

    prepare(target, () {
      final task = runTask;
      if (waited && task != null) {
        task(link);
        return;
      }
      link();
    });
    waited = true;
    return result;
  }
}

/// What one step of compiling a module ahead did.
enum _AheadPiece { wrapper, body, none }

/// A module whose code compiles ahead of its first run: its wrapper, then
/// the pending bodies of the functions at its top level one at a time.
final class _AheadModule {
  _AheadModule(this.unit, this.source);

  final ModuleUnit unit;
  final String source;
  List<FunctionTemplate>? _bodies;
  var _next = 0;

  /// Compiles the next piece; [_AheadPiece.none] once nothing is left. A
  /// piece that does not compile is left to fail where it runs, which
  /// reports it.
  _AheadPiece compileNext() {
    final bodies = _bodies;
    if (bodies == null) {
      try {
        final wrapper = moduleCode[unit] ??= compileModuleWrapper(unit, source);
        _bodies = wrapper.functions.singleOrNull?.functions ?? const [];
      } on Object {
        _bodies = const [];
      }
      return _AheadPiece.wrapper;
    }
    while (_next < bodies.length) {
      final body = bodies[_next++];
      if (!body.isPending) continue;
      try {
        body.ensureCompiled();
      } on Object {
        continue;
      }
      return _AheadPiece.body;
    }
    return _AheadPiece.none;
  }
}
