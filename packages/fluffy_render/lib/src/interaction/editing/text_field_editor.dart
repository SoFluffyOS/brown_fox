import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/editing/editing_value.dart';
import 'package:fluffy_render/src/interaction/editing/page_editor.dart';
import 'package:fluffy_render/src/interaction/editing/text_boundaries.dart';
import 'package:fluffy_render/src/interaction/editing/text_unit.dart';
import 'package:fluffy_render/src/paint/paint.dart';

/// Edits the focused text field the way a browser does: a caret and a
/// selection, moves by character, word, line and the whole value, deletion,
/// typing that replaces the selection, undo and redo, input method
/// composition, `maxlength`, and the `beforeinput`, `input`, `change` and
/// composition events around each change.
///
/// The value and selection live in the arena's [ControlState], so script
/// reading `value` or `selectionStart` sees what the user did.
final class TextFieldEditor implements PageEditor {
  TextFieldEditor(this.document, this._dispatch) {
    final atoms = document.arena.atoms;
    _beforeInput = atoms.intern('beforeinput');
    _input = atoms.intern('input');
    _compositionStart = atoms.intern('compositionstart');
    _compositionUpdate = atoms.intern('compositionupdate');
    _compositionEnd = atoms.intern('compositionend');
    _maxLength = atoms.intern('maxlength');
    _readOnly = atoms.intern('readonly');
  }

  final FluffyDocument document;

  /// Delivers an event through the page and hands it back, so the editor
  /// can see whether a listener cancelled it.
  final DomEvent Function(DomEvent event) _dispatch;

  late final int _beforeInput;
  late final int _input;
  late final int _compositionStart;
  late final int _compositionUpdate;
  late final int _compositionEnd;
  late final int _maxLength;
  late final int _readOnly;

  /// How many changes undo keeps.
  static const int historyLimit = 100;

  var _node = DocumentArena.noNode;
  var _valueAtFocus = '';
  String? _lastValue;
  final List<EditingValue> _undo = [];
  final List<EditingValue> _redo = [];
  var _coalescing = false;
  (int, int)? _composing;
  double? _column;

  DocumentArena get _arena => document.arena;

  FieldGeometry get _geometry => FieldGeometry.of(document.layout);

  /// The field being edited, or [DocumentArena.noNode].
  @override
  int get node => _node;

  @override
  bool get isEditing => _node != DocumentArena.noNode;

  /// Whether the field is `readonly`: it can be selected and copied but not
  /// changed.
  @override
  bool get isReadOnly => isEditing && _arena.hasAttribute(_node, _readOnly);

  @override
  bool get isMultiline => isEditing && _geometry.isMultiline(_node);

  @override
  bool get isObscured => isEditing && _geometry.isObscured(_node);

  /// Whether the field is `type=number`, whose arrows step its value.
  @override
  bool get isNumber =>
      isEditing &&
      _arena.tagAtom[_node] == Atoms.input &&
      _geometry.inputType(_node) == 'number';

  /// Whether an input method is composing text now.
  @override
  bool get isComposing => _composing != null;

  String get value => switch (isEditing) {
    true => _arena.controls.value(_node),
    false => '',
  };

  /// The selection, the caret before the value when nothing placed one, as
  /// a field's selection starts out in Chrome and as script reads it.
  TextControlSelection get selection {
    final length = value.length;
    final stored = switch (isEditing) {
      true => _arena.controls.selectionOf(_node),
      false => null,
    };
    if (stored == null) return const TextControlSelection(0, 0);
    final end = stored.end.clamp(0, length);
    return TextControlSelection(
      stored.start.clamp(0, end),
      end,
      backward: stored.backward,
    );
  }

  /// The value, selection and composition, as a platform input method
  /// keeps them.
  @override
  bool get hasCaretOnly => selection.isCollapsed;

  @override
  EditingValue get editingValue {
    final current = selection;
    final (composeStart, composeEnd) = _composing ?? (-1, -1);
    return EditingValue(
      value,
      current.base,
      current.extent,
      composingStart: composeStart,
      composingEnd: composeEnd,
    );
  }

  /// Starts editing [field], whose value the `change` event compares with.
  /// With [selectAll] the whole value is selected, as Tab focus does.
  void begin(int field, {bool selectAll = false}) {
    if (field == _node) return;
    end();
    if (!_geometry.isTextField(field)) return;
    _node = field;
    _valueAtFocus = _arena.controls.value(field);
    _lastValue = _valueAtFocus;
    _undo.clear();
    _redo.clear();
    _coalescing = false;
    _column = null;
    if (selectAll) _select(0, _valueAtFocus.length);
  }

  /// Stops editing: a composition is committed as it stands, the field
  /// scrolls back to its start, and `change` fires when the value differs
  /// from the one it had on focus.
  void end() {
    final field = _node;
    if (field == DocumentArena.noNode) return;
    if (_composing != null) _finishComposition();
    commitChange();
    _geometry.resetScroll(field);
    _geometry.setComposing(field, null);
    _node = DocumentArena.noNode;
  }

  /// Fires `change` when the value differs from the last committed one, as
  /// leaving the field or pressing Enter in it does.
  void commitChange() {
    final field = _node;
    if (field == DocumentArena.noNode) return;
    final now = _arena.controls.value(field);
    if (now == _valueAtFocus) return;
    _valueAtFocus = now;
    _dispatch(DomEvent(Atoms.change, field, cancelable: false));
  }

  // ───────────── caret and selection ─────────────

  /// Moves the caret by [unit], or with [extend] moves the selection's end.
  /// A selection collapses to its edge in the direction of travel first.
  @override
  void move(TextUnit unit, {required bool forward, bool extend = false}) {
    if (!isEditing) return;
    _settle();
    _column = null;
    final current = selection;
    if (!extend && !current.isCollapsed && unit == TextUnit.character) {
      _collapse(switch (forward) {
        true => current.end,
        false => current.start,
      });
      return;
    }
    final target = _stop(unit, current.extent, forward: forward);
    switch (extend) {
      case true:
        _extendTo(current.base, target);
      case false:
        _collapse(target);
    }
  }

  /// Moves a line up or down in a textarea at the same x; a single line goes
  /// to its start or end, as browsers do.
  @override
  void moveVertically({required bool down, bool extend = false}) {
    if (!isEditing) return;
    _settle();
    final current = selection;
    final field = _node;
    final target = switch (_geometry.isMultiline(field)) {
      true => () {
        final column = _column ??= _geometry.caretColumn(
          field,
          current.extent,
        );
        return _geometry.verticalMove(
              field,
              current.extent,
              down: down,
              x: column,
            ) ??
            switch (down) {
              true => value.length,
              false => 0,
            };
      }(),
      false => switch (down) {
        true => value.length,
        false => 0,
      },
    };
    final keepsColumn = _column;
    switch (extend) {
      case true:
        _extendTo(current.base, target);
      case false:
        _collapse(target);
    }
    _column = keepsColumn;
  }

  /// Places the caret at [offset], or with [extend] moves the selection's
  /// moving end there, as a click and a shift click do.
  void placeCaret(int offset, {bool extend = false}) {
    if (!isEditing) return;
    _settle();
    _column = null;
    final target = offset.clamp(0, value.length);
    switch (extend) {
      case true:
        _extendTo(selection.base, target);
      case false:
        _collapse(target);
    }
  }

  /// Selects from [base] to [extent], which may run backwards.
  void selectRange(int base, int extent) {
    if (!isEditing) return;
    _settle();
    final length = value.length;
    _extendTo(base.clamp(0, length), extent.clamp(0, length));
  }

  @override
  void selectAll() {
    if (!isEditing) return;
    _settle();
    _select(0, value.length);
  }

  /// Selects the word around [offset], as a double click does. A password
  /// is one word.
  void selectWord(int offset) {
    if (!isEditing) return;
    if (isObscured) {
      selectAll();
      return;
    }
    final (start, end) = TextBoundaries.wordAt(value, offset);
    _settle();
    _select(start, end);
  }

  /// Selects the line around [offset], as a triple click does.
  void selectLine(int offset) {
    if (!isEditing) return;
    final text = value;
    _settle();
    _select(
      TextBoundaries.lineStart(text, offset),
      TextBoundaries.lineEnd(text, offset),
    );
  }

  /// The selected text, empty in a password field, which never gives its
  /// value away.
  @override
  String get selectedText {
    if (!isEditing || isObscured) return '';
    final current = selection;
    return value.substring(current.start, current.end);
  }

  // ───────────── changes ─────────────

  /// Types [text] over the selection. [inputType] names the change for the
  /// input events: `insertText`, `insertFromPaste`, `insertLineBreak`, ...
  @override
  void insert(String text, {String inputType = 'insertText'}) {
    if (!isEditing || isReadOnly) return;
    _settle();
    final current = selection;
    var inserted = _filter(text);
    final room = _room(current.end - current.start);
    if (inserted.length > room) inserted = inserted.substring(0, room);
    if (inserted.isEmpty && current.isCollapsed) return;
    _replace(
      current.start,
      current.end,
      inserted,
      inputType: inputType,
      data: switch (inputType) {
        'insertLineBreak' || 'insertParagraph' => null,
        _ => inserted,
      },
      coalesce: inputType == 'insertText',
    );
  }

  /// Deletes the selection, or when it is empty, the [unit] before or after
  /// the caret.
  @override
  void delete(TextUnit unit, {required bool forward}) {
    if (!isEditing || isReadOnly) return;
    _settle();
    final current = selection;
    var start = current.start;
    var end = current.end;
    if (current.isCollapsed) {
      final reach = _stop(unit, current.extent, forward: forward);
      start = math.min(current.extent, reach);
      end = math.max(current.extent, reach);
    }
    if (start == end) return;
    final inputType = switch ((unit, forward)) {
      (TextUnit.character, true) => 'deleteContentForward',
      (TextUnit.character, false) => 'deleteContentBackward',
      (TextUnit.word || TextUnit.windowsWord, true) => 'deleteWordForward',
      (TextUnit.word || TextUnit.windowsWord, false) => 'deleteWordBackward',
      (TextUnit.line, true) => 'deleteSoftLineForward',
      (TextUnit.line, false) => 'deleteSoftLineBackward',
      (TextUnit.document, true) => 'deleteHardLineForward',
      (TextUnit.document, false) => 'deleteHardLineBackward',
    };
    _replace(
      start,
      end,
      '',
      inputType: switch (current.isCollapsed) {
        true => inputType,
        false => 'deleteContentBackward',
      },
    );
  }

  /// Takes the selection out and returns it for the clipboard; `null` when
  /// nothing was cut.
  @override
  String? cut() {
    final text = selectedText;
    if (text.isEmpty || isReadOnly) return null;
    final current = selection;
    _replace(current.start, current.end, '', inputType: 'deleteByCut');
    return text;
  }

  /// Pastes [text] over the selection. A single-line field keeps the text
  /// before the first line break off, as browsers strip them.
  @override
  void paste(String text) {
    final shown = switch (isMultiline) {
      true => text.replaceAll('\r\n', '\n'),
      false => text.replaceAll(RegExp('[\r\n]+'), ''),
    };
    insert(shown, inputType: 'insertFromPaste');
  }

  /// Steps a number field up or down by its `step`, as the arrow keys do.
  @override
  void step({required bool up}) {
    if (!isEditing || isReadOnly) return;
    final atoms = _arena.atoms;
    double attribute(String name, double fallback) =>
        double.tryParse(_arena.attribute(_node, atoms.intern(name)) ?? '') ??
        fallback;
    final step = attribute('step', 1);
    final min = attribute('min', double.negativeInfinity);
    final max = attribute('max', double.infinity);
    final now = double.tryParse(value) ?? 0;
    final next =
        (now +
                switch (up) {
                  true => step,
                  false => -step,
                })
            .clamp(min, max);
    final text = switch (next == next.roundToDouble()) {
      true => next.toInt().toString(),
      false => next.toString(),
    };
    _replace(0, value.length, text, inputType: 'insertReplacementText');
  }

  /// Takes back the last change.
  @override
  bool undo() {
    if (!isEditing || isReadOnly || _undo.isEmpty) return false;
    _settle();
    final previous = _undo.removeLast();
    _redo.add(editingValue);
    _restore(previous, 'historyUndo');
    return true;
  }

  /// Makes the last undone change again.
  @override
  bool redo() {
    if (!isEditing || isReadOnly || _redo.isEmpty) return false;
    _settle();
    final next = _redo.removeLast();
    _undo.add(editingValue);
    _restore(next, 'historyRedo');
    return true;
  }

  /// Takes the state an input method reports: typed and composed text, and
  /// where it put the selection. Each difference from the field's own state
  /// becomes the edit and events a browser would make of it. Returns whether
  /// the field now holds [next]; when a listener cancelled the change it
  /// does not, and the platform should be told the field's state again.
  @override
  bool applyPlatformValue(EditingValue next) {
    if (!isEditing) return false;
    _settle();
    final before = value;
    final composing = switch (next.composingStart >= 0 &&
        next.composingEnd > next.composingStart &&
        next.composingEnd <= next.text.length) {
      true => (next.composingStart, next.composingEnd),
      false => null,
    };
    final textChanged = next.text != before;
    if (textChanged && isReadOnly) return false;
    final startsComposing = composing != null && _composing == null;
    final endsComposing = composing == null && _composing != null;
    if (startsComposing) {
      _dispatch(
        DomEvent(
          _compositionStart,
          _node,
          data: selectedText,
          cancelable: false,
        ),
      );
    }
    if (textChanged) {
      final applied = _applyText(before, next, composing);
      if (!applied) return false;
    }
    _composing = composing;
    _geometry.setComposing(_node, composing);
    if (endsComposing) {
      _dispatch(
        DomEvent(
          _compositionEnd,
          _node,
          data: _committedText,
          cancelable: false,
        ),
      );
    }
    final length = value.length;
    _extendTo(
      next.selectionBase.clamp(0, length),
      next.selectionExtent.clamp(0, length),
    );
    return value == next.text;
  }

  var _committedText = '';

  bool _applyText(String before, EditingValue next, (int, int)? composing) {
    final after = next.text;
    var prefix = 0;
    final shortest = math.min(before.length, after.length);
    while (prefix < shortest &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shortest - prefix &&
        before.codeUnitAt(before.length - 1 - suffix) ==
            after.codeUnitAt(after.length - 1 - suffix)) {
      suffix++;
    }
    final removedEnd = before.length - suffix;
    final inserted = after.substring(prefix, after.length - suffix);
    final composingText = composing != null || _composing != null;
    final inputType = switch ((composingText, inserted.isEmpty)) {
      (true, _) => 'insertCompositionText',
      (false, true) => switch (next.selectionExtent < selection.extent) {
        true => 'deleteContentBackward',
        false => 'deleteContentForward',
      },
      (false, false) => switch (removedEnd > prefix) {
        true => 'insertReplacementText',
        false => 'insertText',
      },
    };
    if (composing case (final start, final end)) {
      _committedText = after.substring(start, end);
    }
    if (composing == null && _composing != null) {
      _committedText = inserted;
    }
    final kept = switch (composingText) {
      true => inserted,
      false => _filter(inserted),
    };
    final update = switch (composing) {
      (final start, final end) => after.substring(start, end),
      null => inserted,
    };
    return _replace(
      prefix,
      removedEnd,
      kept,
      inputType: inputType,
      data: switch (inserted.isEmpty) {
        true => null,
        false => inserted,
      },
      coalesce: inputType == 'insertText' || composingText,
      cancelable: !composingText,
      composing: composingText,
      caret: next.selectionExtent,
      beforeChange: switch (composingText) {
        true => () => _dispatch(
          DomEvent(
            _compositionUpdate,
            _node,
            data: update,
            cancelable: false,
          ),
        ),
        false => null,
      },
    );
  }

  /// Replaces [start] to [end] with [text] after a `beforeinput` that may
  /// cancel it, then fires `input`. Returns whether the value changed.
  bool _replace(
    int start,
    int end,
    String text, {
    required String inputType,
    String? data,
    bool coalesce = false,
    bool cancelable = true,
    bool? composing,
    int? caret,
    void Function()? beforeChange,
  }) {
    final field = _node;
    final isComposing = composing ?? _composing != null;
    final before = DomEvent(
      _beforeInput,
      field,
      inputType: inputType,
      data: data,
      isComposing: isComposing,
      cancelable: cancelable,
    );
    _dispatch(before);
    if (before.defaultPrevented && cancelable) return false;
    if (_node != field) return false;
    beforeChange?.call();
    final previous = editingValue;
    final current = value;
    final updated =
        current.substring(0, start.clamp(0, current.length)) +
        text +
        current.substring(end.clamp(0, current.length));
    if (!(coalesce && _coalescing)) _remember(previous);
    _coalescing = coalesce;
    _redo.clear();
    _arena.controls.setValue(field, updated);
    _lastValue = updated;
    _arena.controls.markInteracted(field);
    final at = (caret ?? start + text.length).clamp(0, updated.length);
    _arena.controls.setSelection(field, at, at);
    _reveal();
    document.notifyChanged();
    _dispatch(
      DomEvent(
        _input,
        field,
        inputType: inputType,
        data: data,
        isComposing: isComposing,
        cancelable: false,
      ),
    );
    return true;
  }

  void _remember(EditingValue previous) {
    _undo.add(previous);
    if (_undo.length > historyLimit) _undo.removeAt(0);
  }

  void _restore(EditingValue saved, String inputType) {
    final field = _node;
    final before = DomEvent(_beforeInput, field, inputType: inputType);
    _dispatch(before);
    if (before.defaultPrevented) return;
    _arena.controls.setValue(field, saved.text);
    _lastValue = saved.text;
    _arena.controls.markInteracted(field);
    _extendTo(saved.selectionBase, saved.selectionExtent);
    _coalescing = false;
    document.notifyChanged();
    _dispatch(
      DomEvent(_input, field, inputType: inputType, cancelable: false),
    );
  }

  /// Commits the composition as it stands, as blurring does.
  void _finishComposition() {
    final range = _composing;
    _composing = null;
    _geometry.setComposing(_node, null);
    final text = switch (range) {
      (final start, final end) when end <= value.length => value.substring(
        start,
        end,
      ),
      _ => '',
    };
    _dispatch(
      DomEvent(_compositionEnd, _node, data: text, cancelable: false),
    );
  }

  /// A value script set since the last edit starts the history afresh, as
  /// browsers drop undo across a scripted change.
  void _settle() {
    final now = value;
    if (now == _lastValue) return;
    _lastValue = now;
    _undo.clear();
    _redo.clear();
    _coalescing = false;
  }

  String _filter(String text) {
    if (_arena.tagAtom[_node] != Atoms.input) return text;
    final type = _geometry.inputType(_node);
    final singleLine = text.replaceAll(RegExp('[\r\n]'), '');
    if (type != 'number') return singleLine;
    return singleLine.replaceAll(RegExp(r'[^0-9.,eE+\-]'), '');
  }

  /// How many code units may still be typed when [replacing] are replaced.
  int _room(int replacing) {
    final limit = int.tryParse(_arena.attribute(_node, _maxLength) ?? '');
    if (limit == null || limit < 0) return 1 << 30;
    return math.max(0, limit - (value.length - replacing));
  }

  int _stop(TextUnit unit, int from, {required bool forward}) {
    final text = value;
    final hidesWords = isObscured;
    return switch ((unit, forward)) {
      (TextUnit.character, true) => TextBoundaries.nextCharacter(text, from),
      (TextUnit.character, false) => TextBoundaries.previousCharacter(
        text,
        from,
      ),
      (TextUnit.word || TextUnit.windowsWord, _) when hidesWords =>
        switch (forward) {
          true => text.length,
          false => 0,
        },
      (TextUnit.word, true) => TextBoundaries.nextWordEnd(text, from),
      (TextUnit.windowsWord, true) => TextBoundaries.nextWordStart(text, from),
      (TextUnit.word || TextUnit.windowsWord, false) =>
        TextBoundaries.previousWordStart(text, from),
      (TextUnit.line, _) => _lineStop(from, forward: forward),
      (TextUnit.document, true) => text.length,
      (TextUnit.document, false) => 0,
    };
  }

  int _lineStop(int from, {required bool forward}) {
    if (!_geometry.isMultiline(_node)) {
      return switch (forward) {
        true => value.length,
        false => 0,
      };
    }
    final (start, end) = _geometry.lineAt(_node, from);
    return switch (forward) {
      true => end,
      false => start,
    };
  }

  void _collapse(int offset) {
    _coalescing = false;
    _arena.controls.setSelection(_node, offset, offset);
    _reveal();
    document.notifyChanged();
  }

  void _select(int start, int end) {
    _coalescing = false;
    _arena.controls.setSelection(_node, start, end);
    _reveal();
    document.notifyChanged();
  }

  void _extendTo(int base, int extent) {
    _coalescing = false;
    _arena.controls.setSelection(
      _node,
      math.min(base, extent),
      math.max(base, extent),
      backward: extent < base,
    );
    _reveal();
    document.notifyChanged();
  }

  void _reveal() {
    if (!isEditing) return;
    _geometry.reveal(_node, selection.extent);
  }
}
