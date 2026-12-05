import 'dart:async';
import 'dart:collection';

import 'package:fluffy_render/src/document_view/prepared_document.dart';
import 'package:flutter/scheduler.dart';

/// Prepares documents a host shows soon, one at a time between frames
/// while the app is idle, as a chat prepares the replies just past the end
/// of its list: [PreparedDocument.prepare] builds, styles and lays each
/// out, so the frame that shows it only draws it.
///
/// It runs on the UI isolate, as the text engine lays text out there, and
/// one document a task, so a frame waits on one document at most. Tasks
/// run in the scheduler's order: none while an animation runs at a higher
/// priority, and in a widget test on the next pump.
final class DocumentPreparer {
  DocumentPreparer({this.priority = Priority.idle});

  /// The priority of each document's task.
  final Priority priority;

  final _queue =
      Queue<
        ({PreparedDocument document, double? width, double viewportHeight})
      >();
  var _scheduled = false;
  var _disposed = false;

  /// The documents waiting.
  int get pending => _queue.length;

  /// Prepares [document] [width] wide, after those added before it. A
  /// document disposed while it waits is skipped.
  void add(
    PreparedDocument document, {
    double? width,
    double viewportHeight = 600,
  }) {
    if (_disposed) return;
    _queue.add((
      document: document,
      width: width,
      viewportHeight: viewportHeight,
    ));
    _schedule();
  }

  /// Forgets [document], when it waits.
  void remove(PreparedDocument document) =>
      _queue.removeWhere((entry) => identical(entry.document, document));

  /// Forgets every document waiting.
  void clear() => _queue.clear();

  /// Stops preparing; a task already scheduled does nothing.
  void dispose() {
    _disposed = true;
    _queue.clear();
  }

  void _schedule() {
    if (_scheduled || _disposed || _queue.isEmpty) return;
    _scheduled = true;
    unawaited(
      SchedulerBinding.instance.scheduleTask(
        _next,
        priority,
        debugLabel: 'DocumentPreparer',
      ),
    );
  }

  void _next() {
    _scheduled = false;
    if (_disposed || _queue.isEmpty) return;
    final next = _queue.removeFirst();
    next.document.prepare(
      width: next.width,
      viewportHeight: next.viewportHeight,
    );
    _schedule();
  }
}
