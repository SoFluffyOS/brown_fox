import 'package:fluffy_core/fluffy_core.dart';

/// Where a selection stood, as text nodes and offsets into their data.
typedef SelectionMark = ({
  int anchorNode,
  int anchorOffset,
  int focusNode,
  int focusOffset,
});

/// One change to the DOM an edit made.
sealed class _Change {
  const _Change();
}

final class _TextChange extends _Change {
  const _TextChange(this.node, this.before, this.after);

  final int node;
  final String before;
  final String after;
}

/// [node] went in under [parent] before [next].
final class _Insertion extends _Change {
  const _Insertion(this.parent, this.node, this.next);

  final int parent;
  final int node;
  final int next;
}

/// [node] came out from under [parent], where it stood before [next].
final class _Removal extends _Change {
  const _Removal(this.parent, this.node, this.next);

  final int parent;
  final int node;
  final int next;
}

/// One undoable edit: its changes in order and the selection around it.
final class HistoryStep {
  HistoryStep._(this.inputType, this.before, this._changes);

  final String inputType;

  /// The selection before the edit, which undo puts back.
  final SelectionMark? before;

  /// The selection after the edit, which redo puts back.
  SelectionMark? after;

  final List<_Change> _changes;
}

/// The undo and redo stacks of a `contenteditable` host. The editor makes
/// its DOM changes through [setText], [insertBefore] and [detach], so each
/// edit can be taken back node for node, keeping the nodes scripts hold.
/// Typing in a run is one step, as browsers make it.
final class ContentHistory {
  ContentHistory(this._arena);

  /// How many steps undo keeps.
  static const int limit = 100;

  final DocumentArena _arena;
  final List<HistoryStep> _undo = [];
  final List<HistoryStep> _redo = [];
  HistoryStep? _recording;

  bool get canUndo => _undo.isNotEmpty;

  bool get canRedo => _redo.isNotEmpty;

  void clear() {
    _undo.clear();
    _redo.clear();
    _recording = null;
  }

  /// Starts recording an edit of [inputType] made from the selection
  /// [before].
  void start(String inputType, SelectionMark? before) =>
      _recording = HistoryStep._(inputType, before, []);

  /// Ends the edit being recorded, which left the selection at [after].
  void commit(SelectionMark? after) {
    final step = _recording;
    _recording = null;
    if (step == null || step._changes.isEmpty) return;
    step.after = after;
    _redo.clear();
    final last = switch (_undo.isEmpty) {
      true => null,
      false => _undo.last,
    };
    final continuesTyping =
        last != null &&
        _isTyping(step.inputType) &&
        last.inputType == step.inputType &&
        last.after == step.before;
    if (continuesTyping) {
      last._changes.addAll(step._changes);
      last.after = after;
      return;
    }
    _undo.add(step);
    if (_undo.length > limit) _undo.removeAt(0);
  }

  static bool _isTyping(String inputType) =>
      inputType == 'insertText' || inputType == 'insertCompositionText';

  void setText(int node, String text) {
    final before = _arena.textOf(node);
    if (before == text) return;
    _arena.setText(node, text);
    _recording?._changes.add(_TextChange(node, before, text));
  }

  void insertBefore(int parent, int node, int next) {
    _arena.insertBefore(parent, node, next);
    _recording?._changes.add(_Insertion(parent, node, next));
  }

  void appendChild(int parent, int node) =>
      insertBefore(parent, node, DocumentArena.noNode);

  void detach(int node) {
    final parent = _arena.parentIdx[node];
    if (parent == DocumentArena.noNode) return;
    final next = _arena.nextSiblingIdx[node];
    _arena.detach(node);
    _recording?._changes.add(_Removal(parent, node, next));
  }

  /// Takes back the last step and returns it, or `null` when there is none
  /// or a script changed the text since, which drops the history.
  HistoryStep? undo() {
    if (_undo.isEmpty) return null;
    final step = _undo.last;
    if (!_holds(step._changes.reversed, after: true)) {
      clear();
      return null;
    }
    _undo.removeLast();
    for (final change in step._changes.reversed) {
      switch (change) {
        case _TextChange(:final node, :final before):
          _arena.setText(node, before);
        case _Insertion(:final node):
          _arena.detach(node);
        case _Removal(:final parent, :final node, :final next):
          _arena.insertBefore(parent, node, next);
      }
    }
    _redo.add(step);
    return step;
  }

  /// Makes the last undone step again and returns it, or `null`.
  HistoryStep? redo() {
    if (_redo.isEmpty) return null;
    final step = _redo.last;
    if (!_holds(step._changes, after: false)) {
      clear();
      return null;
    }
    _redo.removeLast();
    for (final change in step._changes) {
      switch (change) {
        case _TextChange(:final node, :final after):
          _arena.setText(node, after);
        case _Insertion(:final parent, :final node, :final next):
          _arena.insertBefore(parent, node, next);
        case _Removal(:final node):
          _arena.detach(node);
      }
    }
    _undo.add(step);
    return step;
  }

  /// Whether the text nodes still hold what [changes], walked in order,
  /// expect to find: their `after` text when undoing, `before` when redoing.
  bool _holds(Iterable<_Change> changes, {required bool after}) {
    final texts = <int, String>{};
    for (final change in changes) {
      if (change is! _TextChange) continue;
      final current = texts[change.node] ?? _arena.textOf(change.node);
      final (expected, next) = switch (after) {
        true => (change.after, change.before),
        false => (change.before, change.after),
      };
      if (current != expected) return false;
      texts[change.node] = next;
    }
    return true;
  }
}
