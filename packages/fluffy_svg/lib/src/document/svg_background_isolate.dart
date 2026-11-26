import 'dart:async';
import 'dart:isolate';

/// Runs [work] on the process's parse isolate and returns what it made.
///
/// The isolate is started on first use and kept while work comes, so a
/// parse pays neither for starting an isolate (about a millisecond) nor
/// for what a parse sets up once per isolate; it stops after a few idle
/// seconds.
Future<T> runInBackground<T>(T Function() work) async =>
    await _ParseWorker.instance.run(work) as T;

final class _ParseWorker {
  _ParseWorker._();

  static final _ParseWorker instance = _ParseWorker._();

  /// How long the isolate is kept without work.
  static const Duration _idle = Duration(seconds: 5);

  final Map<int, Completer<Object?>> _jobs = {};
  final List<(int, Object? Function())> _waiting = [];
  RawReceivePort? _port;
  SendPort? _worker;
  Timer? _idleTimer;
  var _next = 0;

  Future<Object?> run(Object? Function() work) {
    _idleTimer?.cancel();
    _idleTimer = null;
    final id = _next++;
    final done = Completer<Object?>();
    _jobs[id] = done;
    final worker = _worker;
    if (worker == null) {
      _waiting.add((id, work));
      if (_port == null) _start();
    } else {
      _send(worker, id, work);
    }
    return done.future;
  }

  void _send(SendPort worker, int id, Object? Function() work) {
    try {
      worker.send((id, work));
    } on Object catch (error, stackTrace) {
      _jobs.remove(id)?.completeError(error, stackTrace);
      _restIfIdle();
    }
  }

  void _start() {
    final port = RawReceivePort(_receive, 'fluffy_svg parse');
    _port = port;
    Isolate.spawn(
      _main,
      port.sendPort,
      debugName: 'fluffy_svg parse',
      onExit: port.sendPort,
      errorsAreFatal: false,
    ).then<void>((_) {}, onError: _failAll);
  }

  void _receive(Object? message) {
    switch (message) {
      case final SendPort worker:
        _worker = worker;
        for (final (id, work) in _waiting) {
          _send(worker, id, work);
        }
        _waiting.clear();
      case (final int id, true, final Object? result, _):
        _jobs.remove(id)?.complete(result);
        _restIfIdle();
      case (final int id, false, final Object error, final String stack):
        _jobs.remove(id)?.completeError(error, StackTrace.fromString(stack));
        _restIfIdle();
      case null:
        // The isolate exited: work it held fails, the next starts another.
        _failAll(StateError('The parse isolate exited'));
    }
  }

  void _failAll(Object error, [StackTrace? stackTrace]) {
    _stop();
    final jobs = [..._jobs.values];
    _jobs.clear();
    _waiting.clear();
    for (final job in jobs) {
      job.completeError(error, stackTrace);
    }
  }

  void _restIfIdle() {
    if (_jobs.isNotEmpty) return;
    _idleTimer?.cancel();
    // A real timer, outside any zone that fakes time, as a test's does.
    _idleTimer = Zone.root.createTimer(_idle, () {
      _idleTimer = null;
      if (_jobs.isEmpty) _stop();
    });
  }

  void _stop() {
    _idleTimer?.cancel();
    _idleTimer = null;
    _worker?.send(null);
    _worker = null;
    _port?.close();
    _port = null;
  }

  static void _main(SendPort main) {
    final port = RawReceivePort(null, 'fluffy_svg parse jobs');
    port.handler = (Object? message) {
      if (message case (final int id, final Object? Function() work)) {
        _answer(main, id, work);
        return;
      }
      port.close();
    };
    main.send(port.sendPort);
  }

  static void _answer(SendPort main, int id, Object? Function() work) {
    try {
      main.send((id, true, work(), null));
    } on Object catch (error, stackTrace) {
      // An error that cannot be sent is sent as its text.
      try {
        main.send((id, false, error, '$stackTrace'));
      } on Object {
        main.send((id, false, '$error', '$stackTrace'));
      }
    }
  }
}
