import 'dart:typed_data';

import 'package:fluffy_pdf/src/edit/document_writer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

/// One change that can be taken back: the pages that look different, and what
/// each object was before, or that it was as in the file.
final class _Step {
  final Set<int> pages = {};
  final Map<int, (bool, Object?)> before = {};
}

/// The changes made to a document.
///
/// Objects are never changed in place: a new one takes the number of the old
/// one, so taking a change back is putting the old one there again.
final class DocumentEdits {
  DocumentEdits(this.file);

  final PdfFile file;
  final List<_Step> _done = [];
  final List<_Step> _undone = [];
  _Step? _open;

  bool get canUndo => _done.isNotEmpty;

  bool get canRedo => _undone.isNotEmpty;

  /// The last step when the document was saved.
  _Step? _saved;

  /// Whether anything was changed since the document was opened or saved.
  bool get hasUnsaved => !identical(_done.lastOrNull, _saved);

  void markSaved() => _saved = _done.lastOrNull;

  /// Makes the changes of [change] one step. [pages] are the ones that look
  /// different afterwards.
  T run<T>(Set<int> pages, T Function() change) {
    if (_open != null) return change();
    final step = _open = _Step()..pages.addAll(pages);
    try {
      final result = change();
      _open = null;
      if (step.before.isNotEmpty) {
        _done.add(step);
        _undone.clear();
      }
      return result;
    } on Object {
      // Half a change would damage the document.
      _open = null;
      _swap(step);
      rethrow;
    }
  }

  /// The pages that the last change is on.
  Set<int> get lastPages => _done.lastOrNull?.pages ?? const {};

  /// The bytes of the document as it is now.
  Uint8List write() {
    // Without a change, not a byte is another.
    if (!canUndo) return file.source.read(0, file.source.length);
    return writeDocument(file);
  }

  /// Adds [page] to those that the step in progress changes.
  void touch(int page) => _open?.pages.add(page);

  /// Gives [value] a number.
  PdfRef add(Object? value) {
    final number = file.nextNumber;
    set(number, value);
    return PdfRef(number, 0);
  }

  /// Puts [value] in place of the object with [number].
  void set(int number, Object? value) {
    _open?.before.putIfAbsent(number, () => file.changeOf(number));
    file.change(number, value);
  }

  /// Changes entries of the dictionary with [number]. Null removes one.
  void update(int number, Map<String, Object?> entries) {
    final old = file.object(number);
    if (old is! PdfDict) return;
    set(
      number,
      PdfDict(
        {...old.entries, ...entries}
          ..removeWhere((key, value) => value == null),
        file,
      ),
    );
  }

  /// Takes the last step back as if it had never been made.
  void dropLast() {
    if (_done.isNotEmpty) _swap(_done.removeLast());
  }

  /// Takes the last step back. Returns the pages it changes.
  Set<int> undo() => _move(_done, _undone);

  Set<int> redo() => _move(_undone, _done);

  /// Makes [change], calls [use], and takes the change back without a trace.
  T temporarily<T>(void Function() change, T Function() use) {
    final step = _open = _Step();
    try {
      change();
      return use();
    } finally {
      _open = null;
      _swap(step);
    }
  }

  Set<int> _move(List<_Step> from, List<_Step> to) {
    if (from.isEmpty) return const {};
    final step = from.removeLast();
    to.add(_swap(step));
    return step.pages;
  }

  /// Puts back what was before [step]. Returns the step that undoes that.
  _Step _swap(_Step step) {
    final back = _Step()..pages.addAll(step.pages);
    for (final MapEntry(key: number, value: before) in step.before.entries) {
      back.before[number] = file.changeOf(number);
      final (wasChanged, value) = before;
      if (wasChanged) {
        file.change(number, value);
      } else {
        file.restore(number);
      }
    }
    return back;
  }
}
