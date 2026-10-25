import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/editing/content_history.dart';
import 'package:fluffy_render/src/interaction/editing/editing_value.dart';
import 'package:fluffy_render/src/interaction/editing/page_editor.dart';
import 'package:fluffy_render/src/interaction/editing/text_unit.dart';
import 'package:fluffy_render/src/interaction/selection/selection.dart';

/// Edits an element with `contenteditable`: the page selection is its
/// caret, typing changes the text node the caret is in, Backspace and
/// Delete take characters, words or lines out, Enter breaks the line with a
/// `<br>`, and each change comes with `beforeinput` and `input` at the
/// editing host. Undo and redo take changes back and make them again, with
/// `historyUndo` and `historyRedo` input events.
///
/// Spaces typed where the page would collapse them are kept as no-break
/// spaces, as browsers keep them.
final class ContentEditor implements PageEditor {
  ContentEditor(this.document, this._dispatch) {
    final atoms = document.arena.atoms;
    _beforeInput = atoms.intern('beforeinput');
    _input = atoms.intern('input');
    _compositionStart = atoms.intern('compositionstart');
    _compositionUpdate = atoms.intern('compositionupdate');
    _compositionEnd = atoms.intern('compositionend');
  }

  final FluffyDocument document;
  final DomEvent Function(DomEvent event) _dispatch;

  late final int _beforeInput;
  late final int _input;
  late final int _compositionStart;
  late final int _compositionUpdate;
  late final int _compositionEnd;

  var _host = DocumentArena.noNode;
  (int, int)? _composing;

  late final ContentHistory _history = ContentHistory(_arena);

  /// The host [_history] belongs to, kept while focus is away so undo works
  /// again on coming back.
  var _historyHost = DocumentArena.noNode;

  static const String _noBreakSpace = ' ';

  /// Holds the place of an empty line after a break, so the caret has text
  /// to stand in.
  static const String _placeholder = '​';

  DocumentArena get _arena => document.arena;

  PageSelection get _selection => PageSelection.of(document);

  /// Whether [node] starts an editing host: its `contenteditable` is empty,
  /// `true` or `plaintext-only`.
  static bool isHost(DocumentArena arena, int node) {
    if (!arena.isElement(node)) return false;
    final atom = arena.atoms.lookup('contenteditable');
    if (atom < 0) return false;
    return editsWith(arena.attribute(node, atom));
  }

  /// Whether a `contenteditable` attribute of [value] makes an editing host.
  static bool editsWith(String? value) => switch (value?.trim().toLowerCase()) {
    '' || 'true' || 'plaintext-only' => true,
    _ => false,
  };

  @override
  int get node => _host;

  @override
  bool get isEditing => _host != DocumentArena.noNode;

  @override
  bool get isMultiline => true;

  @override
  bool get isObscured => false;

  @override
  bool get isReadOnly => false;

  @override
  bool get isNumber => false;

  @override
  bool get isComposing => _composing != null;

  @override
  bool get hasCaretOnly => _selection.isEmpty;

  /// Starts editing [host], keeping a caret already inside it or putting
  /// one at its end.
  void begin(int host) {
    if (host == _host) return;
    _host = host;
    if (host != _historyHost) _history.clear();
    _historyHost = host;
    _selection.showsCaret = true;
    final focus = _selection.focus;
    if (focus == null || !_inside(focus.node)) _placeAtEnd();
    document.notifyChanged();
  }

  void end() {
    if (!isEditing) return;
    _host = DocumentArena.noNode;
    _composing = null;
    _selection.showsCaret = false;
    document.notifyChanged();
  }

  bool _inside(int node) => _arena.isInside(node, _host);

  List<int> _texts() => [
    for (final node in _arena.descendants(_host))
      if (_arena.tagAtom[node] == Atoms.text) node,
  ];

  void _placeAtEnd() {
    final texts = _texts();
    if (texts.isEmpty) {
      _selection.clear();
      return;
    }
    final last = texts.last;
    _setCaret(last, _arena.textOf(last).length);
  }

  void _setCaret(int node, int offset) {
    final point = TextPoint(node, _selection.shownOffset(node, offset));
    _selection.select(point, point);
  }

  (int, int) _data(TextPoint point) => (
    point.node,
    _selection.dataOffset(point),
  );

  /// The selection as data positions inside the host, start first.
  ((int, int), (int, int))? _range() {
    final anchor = _selection.anchor;
    final focus = _selection.focus;
    if (anchor == null || focus == null) return null;
    if (!_inside(anchor.node) || !_inside(focus.node)) return null;
    final from = _data(anchor);
    final to = _data(focus);
    if (from.$1 == to.$1) {
      return switch (from.$2 <= to.$2) {
        true => (from, to),
        false => (to, from),
      };
    }
    final texts = _texts();
    return switch (texts.indexOf(from.$1) <= texts.indexOf(to.$1)) {
      true => (from, to),
      false => (to, from),
    };
  }

  /// The caret's text node and offset, making an empty text node in a host
  /// that has none.
  (int, int) _caret() {
    if (_range() case ((final node, final offset), _)) return (node, offset);
    final created = _arena.createTextNode('');
    _history.appendChild(_host, created);
    return (created, 0);
  }

  /// Fires `beforeinput`; returns whether the edit goes ahead, and then
  /// starts recording it for undo unless it is one of undo's own.
  bool _before(
    String inputType,
    String? data, {
    bool cancelable = true,
    bool records = true,
  }) {
    final event = DomEvent(
      _beforeInput,
      _host,
      inputType: inputType,
      data: data,
      isComposing: isComposing,
      cancelable: cancelable,
    );
    _dispatch(event);
    final proceeds = !(event.defaultPrevented && cancelable);
    if (proceeds && records) _history.start(inputType, _mark());
    return proceeds;
  }

  void _after(String inputType, String? data) {
    _history.commit(_mark());
    document.notifyChanged();
    _dispatch(
      DomEvent(
        _input,
        _host,
        inputType: inputType,
        data: data,
        isComposing: isComposing,
        cancelable: false,
      ),
    );
  }

  /// Takes the selected text out; returns where the caret is left.
  (int, int) _deleteRange(((int, int), (int, int)) range) {
    final ((startNode, startOffset), (endNode, endOffset)) = range;
    if (startNode == endNode) {
      final data = _arena.textOf(startNode);
      _history.setText(
        startNode,
        data.substring(0, startOffset) + data.substring(endOffset),
      );
      return (startNode, startOffset);
    }
    _history.setText(
      startNode,
      _arena.textOf(startNode).substring(0, startOffset),
    );
    var between = false;
    final breaks = <int>[];
    for (final node in _arena.descendants(_host)) {
      if (node == startNode) {
        between = true;
        continue;
      }
      if (node == endNode) break;
      if (!between) continue;
      if (_arena.tagAtom[node] == Atoms.text) _history.setText(node, '');
      if (_arena.tagAtom[node] == Atoms.br) breaks.add(node);
    }
    breaks.forEach(_history.detach);
    _history.setText(endNode, _arena.textOf(endNode).substring(endOffset));
    return (startNode, startOffset);
  }

  static bool _isSpace(String text, int index) {
    if (index < 0 || index >= text.length) return true;
    final unit = text.codeUnitAt(index);
    return unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0xA0;
  }

  /// [text] with each space the page would collapse made a no-break space.
  static String _keepSpaces(String text, String data, int offset) {
    final buffer = StringBuffer();
    for (var index = 0; index < text.length; index++) {
      final character = text[index];
      if (character != ' ') {
        buffer.write(character);
        continue;
      }
      final previousIsSpace = switch (index == 0) {
        true => _isSpace(data, offset - 1),
        false => text[index - 1] == ' ',
      };
      final nextIsSpace = switch (index == text.length - 1) {
        true => _isSpace(data, offset),
        false => text[index + 1] == ' ',
      };
      buffer.write(switch (previousIsSpace || nextIsSpace) {
        true => _noBreakSpace,
        false => ' ',
      });
    }
    return buffer.toString();
  }

  @override
  void insert(String text, {String inputType = 'insertText'}) {
    if (!isEditing || text.isEmpty) return;
    if (!_before(inputType, text)) return;
    final range = _range();
    final (node, offset) = switch (range) {
      final selected? => _deleteRange(selected),
      null => _caret(),
    };
    var data = _arena.textOf(node);
    if (data == _placeholder) data = '';
    final at = offset.clamp(0, data.length);
    final typed = _keepSpaces(text, data, at);
    // A no-break space that kept a space at the end becomes a plain one
    // once a letter follows it.
    final relaxes =
        at > 1 &&
        data[at - 1] == _noBreakSpace &&
        !_isSpace(data, at - 2) &&
        !typed.startsWith(_noBreakSpace);
    final head = switch (relaxes) {
      true => '${data.substring(0, at - 1)} ',
      false => data.substring(0, at),
    };
    _history.setText(node, head + typed + data.substring(at));
    _setCaret(node, at + typed.length);
    _after(inputType, text);
  }

  /// Breaks the line at the caret with a `<br>`, as Enter does.
  void insertLineBreak() {
    if (!isEditing) return;
    if (!_before('insertParagraph', null)) return;
    final range = _range();
    final (node, offset) = switch (range) {
      final selected? => _deleteRange(selected),
      null => _caret(),
    };
    final data = _arena.textOf(node);
    final at = offset.clamp(0, data.length);
    _history.setText(node, data.substring(0, at));
    final parent = _arena.parentIdx[node];
    final next = _arena.nextSiblingIdx[node];
    final lineBreak = _arena.createElement(Atoms.br);
    _history.insertBefore(parent, lineBreak, next);
    final rest = switch (data.substring(at)) {
      '' => _placeholder,
      final after => after,
    };
    final line = _arena.createTextNode(rest);
    _history.insertBefore(parent, line, _arena.nextSiblingIdx[lineBreak]);
    _setCaret(line, 0);
    _after('insertParagraph', null);
  }

  @override
  void delete(TextUnit unit, {required bool forward}) {
    if (!isEditing) return;
    final inputType = switch ((unit, forward)) {
      (TextUnit.character, true) => 'deleteContentForward',
      (TextUnit.character, false) => 'deleteContentBackward',
      (TextUnit.word || TextUnit.windowsWord, true) => 'deleteWordForward',
      (TextUnit.word || TextUnit.windowsWord, false) => 'deleteWordBackward',
      (_, true) => 'deleteSoftLineForward',
      (_, false) => 'deleteSoftLineBackward',
    };
    final range = _range();
    if (range == null) return;
    final (from, to) = range;
    if (from != to) {
      if (!_before('deleteContentBackward', null)) return;
      final (node, offset) = _deleteRange(range);
      _setCaret(node, offset);
      _after('deleteContentBackward', null);
      return;
    }
    final (node, offset) = from;
    final data = _arena.textOf(node);
    // A line break next to the caret goes before any text.
    final lineBreak = switch (forward) {
      true when offset >= data.length => _arena.nextSiblingIdx[node],
      false when offset <= 0 || data == _placeholder =>
        _arena.prevSiblingIdx[node],
      _ => DocumentArena.noNode,
    };
    final takesBreak =
        lineBreak != DocumentArena.noNode &&
        _arena.tagAtom[lineBreak] == Atoms.br;
    if (takesBreak) {
      if (!_before(inputType, null)) return;
      _history.detach(lineBreak);
      if (data == _placeholder) _history.setText(node, '');
      _setCaret(node, math.min(offset, _arena.textOf(node).length));
      _after(inputType, null);
      return;
    }
    final focus = _selection.focus;
    if (focus == null) return;
    final target = _selection.step(focus, unit, forward: forward);
    if (target == null || !_inside(target.node)) return;
    final reach = _data(target);
    final ordered = switch (forward) {
      true => (from, reach),
      false => (reach, from),
    };
    if (!_before(inputType, null)) return;
    final (left, leftOffset) = _deleteRange(ordered);
    _setCaret(left, leftOffset);
    _after(inputType, null);
  }

  @override
  void move(TextUnit unit, {required bool forward, bool extend = false}) {
    if (!isEditing) return;
    final range = _range();
    final focus = _selection.focus;
    if (range == null || focus == null) return;
    final (from, to) = range;
    if (!extend && from != to && unit == TextUnit.character) {
      final (node, offset) = switch (forward) {
        true => to,
        false => from,
      };
      _setCaret(node, offset);
      return;
    }
    final target = _selection.step(focus, unit, forward: forward);
    if (target == null || !_inside(target.node)) return;
    switch (extend) {
      case true:
        _selection.extendTo(target);
      case false:
        _selection.select(target, target);
    }
  }

  @override
  void moveVertically({required bool down, bool extend = false}) {
    if (!isEditing) return;
    final focus = _selection.focus;
    if (focus == null) return;
    final caret = _selection.caretRect(focus);
    if (caret == null) return;
    final y = switch (down) {
      true => caret.bottom + caret.height / 2,
      false => caret.top - caret.height / 2,
    };
    final target = _selection.pointAt(caret.left, y, 0);
    if (target == null || !_inside(target.node)) {
      move(TextUnit.document, forward: down, extend: extend);
      return;
    }
    switch (extend) {
      case true:
        _selection.extendTo(target);
      case false:
        _selection.select(target, target);
    }
  }

  @override
  void selectAll() {
    if (!isEditing) return;
    final texts = _texts();
    if (texts.isEmpty) return;
    final last = texts.last;
    _selection.select(
      TextPoint(texts.first, 0),
      TextPoint(
        last,
        _selection.shownOffset(last, _arena.textOf(last).length),
      ),
    );
  }

  @override
  String get selectedText => switch (isEditing) {
    true => _selection.text,
    false => '',
  };

  @override
  String? cut() {
    final text = selectedText;
    final range = _range();
    if (text.isEmpty || range == null) return null;
    if (!_before('deleteByCut', null)) return null;
    final (node, offset) = _deleteRange(range);
    _setCaret(node, offset);
    _after('deleteByCut', null);
    return text;
  }

  @override
  void paste(String text) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    for (var index = 0; index < lines.length; index++) {
      if (index > 0) insertLineBreak();
      if (lines[index].isNotEmpty) {
        insert(lines[index], inputType: 'insertFromPaste');
      }
    }
  }

  @override
  void step({required bool up}) {}

  @override
  bool undo() {
    if (!isEditing || !_history.canUndo) return false;
    if (!_before('historyUndo', null, records: false)) return true;
    final step = _history.undo();
    if (step == null) return false;
    _restore(step.before);
    _after('historyUndo', null);
    return true;
  }

  @override
  bool redo() {
    if (!isEditing || !_history.canRedo) return false;
    if (!_before('historyRedo', null, records: false)) return true;
    final step = _history.redo();
    if (step == null) return false;
    _restore(step.after);
    _after('historyRedo', null);
    return true;
  }

  /// The selection as data offsets, for the history to put back.
  SelectionMark? _mark() {
    final anchor = _selection.anchor;
    final focus = _selection.focus;
    if (anchor == null || focus == null) return null;
    return (
      anchorNode: anchor.node,
      anchorOffset: _selection.dataOffset(anchor),
      focusNode: focus.node,
      focusOffset: _selection.dataOffset(focus),
    );
  }

  void _restore(SelectionMark? mark) {
    final usable =
        mark != null && _inside(mark.anchorNode) && _inside(mark.focusNode);
    if (!usable) {
      _placeAtEnd();
      return;
    }
    TextPoint point(int node, int offset) => TextPoint(
      node,
      _selection.shownOffset(
        node,
        offset.clamp(0, _arena.textOf(node).length),
      ),
    );
    _selection.select(
      point(mark.anchorNode, mark.anchorOffset),
      point(mark.focusNode, mark.focusOffset),
    );
  }

  @override
  EditingValue get editingValue {
    final range = _range();
    if (range == null) return const EditingValue('', 0, 0);
    final ((node, start), (endNode, end)) = range;
    final text = _arena.textOf(node);
    final sameNode = endNode == node;
    final anchor = _selection.anchor;
    final backward =
        anchor != null && sameNode && _data(anchor) == (endNode, end);
    final (base, extent) = switch ((sameNode, backward)) {
      (false, _) => (start, start),
      (true, true) => (end, start),
      (true, false) => (start, end),
    };
    final (composeStart, composeEnd) = _composing ?? (-1, -1);
    return EditingValue(
      text,
      base,
      extent,
      composingStart: composeStart,
      composingEnd: composeEnd,
    );
  }

  @override
  bool applyPlatformValue(EditingValue next) {
    if (!isEditing) return false;
    final (node, _) = _caret();
    final before = _arena.textOf(node);
    final composing = switch (next.composingStart >= 0 &&
        next.composingEnd > next.composingStart &&
        next.composingEnd <= next.text.length) {
      true => (next.composingStart, next.composingEnd),
      false => null,
    };
    final starts = composing != null && _composing == null;
    final ends = composing == null && _composing != null;
    if (starts) {
      _dispatch(
        DomEvent(_compositionStart, _host, data: '', cancelable: false),
      );
    }
    final changed = next.text != before;
    if (changed) {
      final composed = composing != null || _composing != null;
      var after = next.text;
      final singleSpace = !composed && after.length == before.length + 1;
      if (singleSpace) {
        final at = next.selectionExtent - 1;
        final typedSpace = at >= 0 && at < after.length && after[at] == ' ';
        if (typedSpace) {
          after = after.replaceRange(
            at,
            at + 1,
            _keepSpaces(' ', before, at),
          );
        }
      }
      final inputType = switch ((composed, after.length < before.length)) {
        (true, _) => 'insertCompositionText',
        (false, true) => 'deleteContentBackward',
        (false, false) => 'insertText',
      };
      final data = switch (composing) {
        (final start, final end) => after.substring(start, end),
        null => null,
      };
      if (!_before(inputType, data, cancelable: !composed)) return false;
      if (composed) {
        _dispatch(
          DomEvent(
            _compositionUpdate,
            _host,
            data: data ?? '',
            cancelable: false,
          ),
        );
      }
      _history.setText(node, after);
      _composing = composing;
      _setSelection(node, next, after.length);
      _after(inputType, data);
    }
    if (!changed) {
      _composing = composing;
      _setSelection(node, next, before.length);
    }
    if (ends) {
      _dispatch(
        DomEvent(_compositionEnd, _host, data: '', cancelable: false),
      );
    }
    return _arena.textOf(node) == next.text;
  }

  void _setSelection(int node, EditingValue next, int length) {
    final base = TextPoint(
      node,
      _selection.shownOffset(node, next.selectionBase.clamp(0, length)),
    );
    final extent = TextPoint(
      node,
      _selection.shownOffset(node, next.selectionExtent.clamp(0, length)),
    );
    _selection.select(base, extent);
  }
}
