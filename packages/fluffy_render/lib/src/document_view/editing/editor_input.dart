import 'dart:ui' as ui;

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/editing/edit_geometry.dart';
import 'package:fluffy_render/src/document_view/editing/text_diff.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// What [EditorInput] reads of and asks of the editor it serves.
abstract interface class EditorInputHost {
  EditGeometry? get geometry;

  /// The selection, in offsets of the text.
  SourceSelection get current;

  /// The text being composed, in offsets of the text.
  (int, int)? get composing;

  /// Puts [text] in place of the text from [start] to [end], the last
  /// [composingLength] characters of it still being composed.
  void replaceText(int start, int end, String text, {int? composingLength});

  void moveSelection(int base, int extent);

  void setComposing((int, int)? range);
}

/// The editor's connection to the platform's text input: the input method
/// sees the paragraph the caret is in, and what it types, composes and
/// deletes there comes back as edits of the text.
final class EditorInput with TextInputClient {
  EditorInput(this.host);

  final EditorInputHost host;

  TextInputConnection? _connection;
  TextEditingValue _sent = TextEditingValue.empty;

  /// The paragraph [_sent] holds, by its index in the page's text.
  int _run = -1;

  bool get isAttached => _connection?.attached ?? false;

  /// Whether the input method is composing text.
  bool get isComposing =>
      isAttached && _sent.composing.isValid && !_sent.composing.isCollapsed;

  void open() {
    if (isAttached) return;
    _connection = TextInput.attach(
      this,
      const TextInputConfiguration(
        inputType: TextInputType.multiline,
        inputAction: TextInputAction.newline,
        enableSuggestions: false,
        autocorrect: false,
      ),
    )..show();
    _sent = TextEditingValue.empty;
    _run = -1;
  }

  void close() {
    _connection?.close();
    _connection = null;
    _sent = TextEditingValue.empty;
    _run = -1;
  }

  /// Gives the input method the paragraph the caret is now in, where the
  /// caret is and where [render] stands, unless it is composing.
  void sync(RenderBox? render, ui.Rect? caret) {
    final connection = _connection;
    if (connection == null || !connection.attached) return;
    if (render != null && render.attached && render.hasSize) {
      connection.setEditableSizeAndTransform(
        render.size,
        render.getTransformTo(null),
      );
      if (caret != null) {
        connection
          ..setCaretRect(caret)
          ..setComposingRect(caret);
      }
    }
    if (isComposing) return;
    final value = _valueNow();
    if (value == null || value == _sent) return;
    _sent = value;
    connection.setEditingState(value);
  }

  TextEditingValue? _valueNow() {
    final layout = host.geometry;
    if (layout == null) return null;
    final (:base, :extent) = host.current;
    final around = layout.paragraphAround(extent);
    if (around == null) {
      _run = -1;
      return const TextEditingValue(
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    final (text, place) = around;
    _run = place.run;
    final basePlace = layout.placeOf(base);
    final baseOffset = switch (basePlace) {
      final at? when at.run == place.run => at.offset,
      _ => place.offset,
    };
    return TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: baseOffset,
        extentOffset: place.offset,
      ),
    );
  }

  @override
  TextEditingValue? get currentTextEditingValue => _sent;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    final before = _sent;
    _sent = value;
    final layout = host.geometry;
    if (layout == null) return;
    final run = _run;
    final inParagraph = run >= 0 && run < layout.text.runs.length;
    if (value.text == before.text) {
      if (inParagraph) _selectionOnly(layout, run, before, value);
      return;
    }
    final (from, to, inserted) = _changed(before, value);
    final selected = before.selection;
    // An edit of what the caret or the selection stands on is made where
    // they are in the text, which white space shown collapsed or marks
    // between characters make finer than the paragraph's offsets.
    final atSelection =
        !inParagraph ||
        (selected.isValid && from == selected.start && to == selected.end);
    final (:base, :extent) = host.current;
    final int? start;
    final int? end;
    switch ((atSelection, from == to)) {
      case (true, _):
        start = base < extent ? base : extent;
        end = base < extent ? extent : base;
      case (false, true):
        start = layout.caretOffsetAt((run: run, offset: from));
        end = start;
      case (false, false):
        start = layout.characterAt((run: run, offset: from))?.$1;
        end = layout.characterAt((run: run, offset: to - 1))?.$2;
    }
    if (start == null || end == null) return;
    final composing = value.composing;
    final composingLength = switch (composing.isValid &&
        !composing.isCollapsed) {
      true => composing.end - composing.start,
      false => null,
    };
    host.replaceText(start, end, inserted, composingLength: composingLength);
  }

  /// What changed from [before] to [after]: the range of [before] and the
  /// text in its place. A plain insertion is read where the caret was, as
  /// typing a letter after the same letter is ambiguous otherwise.
  static (int, int, String) _changed(
    TextEditingValue before,
    TextEditingValue after,
  ) {
    final caret = before.selection;
    final grew = after.text.length - before.text.length;
    if (caret.isValid && caret.isCollapsed && grew > 0) {
      final at = caret.baseOffset.clamp(0, before.text.length);
      final inserted = switch (at + grew <= after.text.length) {
        true => after.text.substring(at, at + grew),
        false => '',
      };
      final rebuilt =
          '${before.text.substring(0, at)}$inserted${before.text.substring(at)}';
      if (inserted.isNotEmpty && rebuilt == after.text) {
        return (at, at, inserted);
      }
    }
    final diff = TextDiff.of(before.text, after.text);
    return (
      diff.prefix,
      diff.oldEnd,
      after.text.substring(diff.prefix, diff.newEnd),
    );
  }

  void _selectionOnly(
    EditGeometry layout,
    int run,
    TextEditingValue before,
    TextEditingValue value,
  ) {
    final composing = value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      final start = layout.selectionEdge((
        run: run,
        offset: composing.start,
      ), start: true);
      final end = layout.caretOffsetAt((run: run, offset: composing.end));
      if (start != null && end != null) host.setComposing((start, end));
    }
    if (!composing.isValid || composing.isCollapsed) host.setComposing(null);
    final selection = value.selection;
    if (selection == before.selection || !selection.isValid) return;
    final base = layout.caretOffsetAt((run: run, offset: selection.baseOffset));
    final extent = layout.caretOffsetAt((
      run: run,
      offset: selection.extentOffset,
    ));
    if (base == null || extent == null) return;
    host.moveSelection(base, extent);
  }

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _connection = null;
    _sent = TextEditingValue.empty;
    _run = -1;
  }
}
