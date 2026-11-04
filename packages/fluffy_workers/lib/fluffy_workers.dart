/// Optional messaging APIs for fluffy pages: `Worker`, `MessageChannel`,
/// `MessagePort` and `BroadcastChannel`. Add [WorkersExtension] to a
/// `ScriptRuntime`'s extensions; without it they are absent and a page runs
/// its work on the main thread.
library;

export 'package:fluffy_workers/src/workers_extension.dart';
