import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/editing/document_editing.dart';
import 'package:fluffy_render/src/document_view/editing/edit_geometry.dart';
import 'package:fluffy_render/src/document_view/editing/edit_paint.dart';
import 'package:fluffy_render/src/document_view/editing/editor_input.dart';
import 'package:fluffy_render/src/document_view/editing/editor_keys.dart';
import 'package:fluffy_render/src/document_view/editing/source_editor_handle.dart';
import 'package:fluffy_render/src/document_view/editing/text_diff.dart';
import 'package:fluffy_render/src/document_view/render_html_document.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Builds the document's render widget under its editor: [paint] is what
/// the editor draws over the page, and the widget takes [renderKey].
typedef EditableViewBuilder =
    Widget Function(
      BuildContext context,
      EditPaint? paint,
      GlobalKey renderKey,
    );

/// The editor of an editable document view: the caret and the selection in
/// offsets of the text the document is built from, the keyboard, the
/// pointer and the input method, each edit reported through
/// [DocumentEditing.onChange].
class DocumentEditor extends StatefulWidget {
  const DocumentEditor({
    required this.editing,
    required this.text,
    required this.builder,
    required this.onText,
    this.onAttach,
    super.key,
  });

  final DocumentEditing editing;

  /// The text the view shows.
  final String text;

  final EditableViewBuilder builder;

  /// Shows [text] at once, before the host gives it back, so what follows
  /// maps onto it.
  final void Function(String text) onText;

  /// Called with the editor once it is made, and with `null` when it goes.
  final void Function(SourceEditorHandle? editor)? onAttach;

  @override
  State<DocumentEditor> createState() => _DocumentEditorState();
}

class _DocumentEditorState extends State<DocumentEditor>
    implements SourceEditorHandle, EditorInputHost {
  final GlobalKey _renderKey = GlobalKey();
  FocusNode? _ownFocus;
  late final EditorInput _input = EditorInput(this);

  late String _text = widget.text;
  int _base = 0;
  int _extent = 0;
  bool _placed = false;
  (int, int)? _composing;
  double? _preferredX;

  bool _caretOn = true;
  Timer? _blink;

  static const Duration _blinkHalf = Duration(milliseconds: 500);

  FocusNode get _focus =>
      widget.editing.focusNode ??
      (_ownFocus ??= FocusNode(debugLabel: 'DocumentEditor'));

  RenderHtmlDocument? get _render =>
      switch (_renderKey.currentContext?.findRenderObject()) {
        final RenderHtmlDocument render => render,
        _ => null,
      };

  @override
  EditGeometry? get geometry => _render?.editGeometry;

  EditableSource? get _source => switch (_render?.source.builder) {
    final EditableSource editable => editable,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    widget.onAttach?.call(this);
  }

  @override
  void didUpdateWidget(DocumentEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldFocus = oldWidget.editing.focusNode ?? _ownFocus;
    if (!identical(oldFocus, _focus)) {
      oldFocus?.removeListener(_focusChanged);
      _focus.addListener(_focusChanged);
    }
    if (widget.onAttach != oldWidget.onAttach) {
      oldWidget.onAttach?.call(null);
      widget.onAttach?.call(this);
    }
    if (widget.text != _text) {
      final diff = TextDiff.of(_text, widget.text);
      _base = diff.map(_base);
      _extent = diff.map(_extent);
      _composing = null;
      _text = widget.text;
      _afterLayout(syncInput: true);
    }
  }

  @override
  void dispose() {
    widget.onAttach?.call(null);
    _blink?.cancel();
    _input.close();
    _focus.removeListener(_focusChanged);
    _ownFocus?.dispose();
    super.dispose();
  }

  // The handle.

  @override
  SourceSelection? get selection => switch (_placed) {
    true => (base: _base, extent: _extent),
    false => null,
  };

  @override
  void select(SourceSelection selection) {
    final unchanged =
        _placed && selection.base == _base && selection.extent == _extent;
    if (unchanged) return;
    _setSelection(selection.base, selection.extent, notify: false);
  }

  @override
  bool edit(SourceIntent intent) {
    final change = _source?.change(intent);
    if (change == null) return false;
    _emit(change);
    return true;
  }

  @override
  void apply(SourceChange change) => _emit(change);

  @override
  void focus() => _focus.requestFocus();

  @override
  void leaveSlot(int node, {required bool forward}) {
    final target = geometry?.besideSlot(node, forward: forward);
    _focus.requestFocus();
    if (target == null) return;
    _setSelection(target, target);
  }

  // Focus and the caret's blink.

  void _focusChanged() {
    if (!mounted) return;
    if (_focus.hasPrimaryFocus) {
      if (!_placed) {
        final start = geometry?.moved(0, CaretMove.documentStart) ?? 0;
        _setSelection(start, start, notify: false);
      }
      _input.open();
      _restartBlink();
      _afterLayout(syncInput: true);
      setState(() {});
      return;
    }
    _blink?.cancel();
    _composing = null;
    _input.close();
    setState(() {});
  }

  void _restartBlink() {
    _blink?.cancel();
    _caretOn = true;
    if (!widget.editing.blinks || !_focus.hasPrimaryFocus) return;
    _blink = Timer.periodic(_blinkHalf, (_) {
      if (!mounted) return;
      setState(() => _caretOn = !_caretOn);
    });
  }

  // The selection.

  void _setSelection(
    int base,
    int extent, {
    bool notify = true,
    bool keepX = false,
    _Reveal reveal = _Reveal.withRoom,
  }) {
    final length = _text.length;
    _base = base.clamp(0, length);
    _extent = extent.clamp(0, length);
    _placed = true;
    if (!keepX) _preferredX = null;
    _restartBlink();
    if (mounted) setState(() {});
    if (notify) {
      widget.editing.onSelectionChanged?.call((base: _base, extent: _extent));
    }
    _afterLayout(syncInput: true, reveal: reveal);
  }

  int get _start => math.min(_base, _extent);

  int get _end => math.max(_base, _extent);

  /// Reports [change] and takes its selection: the text the view shows is
  /// made again from the change at once, so what follows before the host
  /// shows the new text maps onto it.
  void _emit(SourceChange change) {
    final selection =
        change.selection ??
        (base: change.mapOffset(_base), extent: change.mapOffset(_extent));
    if (change.keepsText) {
      _setSelection(selection.base, selection.extent);
      return;
    }
    final edited = change.applyTo(_text);
    _text = edited;
    widget.onText(edited);
    _composing = null;
    widget.editing.onChange(change);
    _setSelection(selection.base, selection.extent);
  }

  @override
  void replaceText(int start, int end, String text, {int? composingLength}) {
    final intent = switch (text) {
      '\n' => SplitBlock(start, end),
      _ => ReplaceText(start, end, text),
    };
    final change = _source?.change(intent);
    if (change == null) {
      // The input method holds what it typed: it is told the text again.
      _afterLayout(syncInput: true);
      return;
    }
    _emit(change);
    if (composingLength == null || composingLength <= 0) return;
    final caret = _extent;
    _composing = (math.max(0, caret - composingLength), caret);
  }

  @override
  void moveSelection(int base, int extent) => _setSelection(base, extent);

  @override
  SourceSelection get current => (base: _base, extent: _extent);

  @override
  (int, int)? get composing => _composing;

  @override
  void setComposing((int, int)? range) {
    if (range == _composing) return;
    setState(() => _composing = range);
  }

  // After layout: the input method's view of the text, and the caret on
  // screen.

  var _afterLayoutPending = false;
  var _syncPending = false;
  var _revealPending = _Reveal.none;

  void _afterLayout({bool syncInput = false, _Reveal reveal = _Reveal.none}) {
    _syncPending |= syncInput;
    if (reveal.index > _revealPending.index) _revealPending = reveal;
    if (_afterLayoutPending) return;
    _afterLayoutPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _afterLayoutPending = false;
      if (!mounted) return;
      final sync = _syncPending;
      final reveal = _revealPending;
      _syncPending = false;
      _revealPending = _Reveal.none;
      final render = _render;
      final caret = switch (_placed) {
        true => geometry?.caretRect(_extent),
        false => null,
      };
      if (sync && _focus.hasPrimaryFocus) _input.sync(render, caret);
      if (caret == null || render == null || !render.attached) return;
      switch (reveal) {
        case _Reveal.none:
          return;
        case _Reveal.caret:
          render.showOnScreen(rect: caret);
        case _Reveal.withRoom:
          render.showOnScreen(rect: caret.inflate(caret.height));
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  // Keys.

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // A key pressed in a widget standing for an element, such as a code
    // editor, is that widget's.
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (_input.isComposing) return KeyEventResult.ignored;
    final commandOf = widget.editing.commandOf;
    final repeats = event is KeyDownEvent || event is KeyRepeatEvent;
    final command = switch (commandOf) {
      final read? when repeats => read(event),
      _ => null,
    };
    final key =
        command?.key ?? EditorKey.of(event, commands: commandOf == null);
    if (key == null) return KeyEventResult.ignored;
    final handled = switch (key) {
      MoveKey(:final move, :final extend) => _move(move, extend: extend),
      DeleteKey() => _delete(key),
      SplitKey() => _intent(SplitBlock(_start, _end)),
      BreakKey() => _intent(BreakLine(_start, _end)),
      IndentKey(:final outdent) => _indent(outdent: outdent),
      SelectAllKey() => _selectAll(),
      CopyKey(:final cut) => _copy(cut: cut),
      PasteKey() => _paste(),
    };
    return switch (handled) {
      true => KeyEventResult.handled,
      false => KeyEventResult.ignored,
    };
  }

  bool _intent(SourceIntent intent) {
    if (!_placed) return false;
    final change = _source?.change(intent);
    if (change != null) _emit(change);
    return true;
  }

  bool _indent({required bool outdent}) {
    _intent(IndentItems(_start, _end, outdent: outdent));
    return true;
  }

  bool _move(CaretMove move, {required bool extend}) {
    final layout = geometry;
    if (layout == null || !_placed) return false;
    final collapsing = !extend && _base != _extent;
    final horizontal =
        move == CaretMove.characterBack || move == CaretMove.characterForward;
    if (collapsing && horizontal) {
      final edge = switch (move) {
        CaretMove.characterBack => _start,
        _ => _end,
      };
      _setSelection(edge, edge);
      return true;
    }
    final vertical = move == CaretMove.lineUp || move == CaretMove.lineDown;
    final x = switch (vertical) {
      true => _preferredX ?? layout.caretRect(_extent)?.left,
      false => null,
    };
    final target = layout.moved(_extent, move, x: x);
    if (!extend && _enteredSlot(layout, move, target)) return true;
    if (target == null) return true;
    final base = switch (extend) {
      true => _base,
      false => target,
    };
    _setSelection(base, target, keepX: vertical);
    if (vertical) _preferredX = x;
    return true;
  }

  /// Whether a block widget on the way from the caret to [target] took the
  /// caret.
  bool _enteredSlot(EditGeometry layout, CaretMove move, int? target) {
    final enter = widget.editing.enterSlot;
    if (enter == null) return false;
    final down = switch (move) {
      CaretMove.lineDown ||
      CaretMove.characterForward ||
      CaretMove.wordForward => true,
      CaretMove.lineUp ||
      CaretMove.characterBack ||
      CaretMove.wordBack => false,
      _ => null,
    };
    if (down == null) return false;
    final slot = layout.slotPassed(
      _extent,
      switch (_goesOn(layout, move, target)) {
        true => target,
        false => null,
      },
      down: down,
    );
    if (slot == null) return false;
    return enter(slot, down: down);
  }

  /// Whether a caret moving to [target] goes on along the page: at the
  /// first or last line of the page it stays where it is, or on its line,
  /// and a block widget past it that way is the next place.
  bool _goesOn(EditGeometry layout, CaretMove move, int? target) {
    if (target == null || target == _extent) return false;
    final vertical = move == CaretMove.lineUp || move == CaretMove.lineDown;
    if (!vertical) return true;
    final from = layout.caretRect(_extent);
    final to = layout.caretRect(target);
    if (from == null || to == null) return true;
    return (to.top - from.top).abs() >= 1;
  }

  bool _delete(DeleteKey key) {
    if (!_placed) return false;
    if (_base != _extent) return _intent(ReplaceText(_start, _end, ''));
    final atom = _source?.atomNextTo(_extent, backward: key.backward);
    if (atom != null) return _intent(ReplaceText(atom.$1, atom.$2, ''));
    final layout = geometry;
    if (layout == null) return true;
    final range = layout.deletionRange(_extent, key.move);
    if (range != null) return _intent(ReplaceText(range.$1, range.$2, ''));
    final atEdge = layout.atParagraphEdge(_extent, end: !key.backward);
    if (atEdge) return _intent(JoinBlock(_extent, backward: key.backward));
    return true;
  }

  bool _selectAll() {
    final layout = geometry;
    if (layout == null) return false;
    final start = layout.moved(0, CaretMove.documentStart) ?? 0;
    final end = layout.moved(0, CaretMove.documentEnd) ?? _text.length;
    _setSelection(start, end);
    return true;
  }

  bool _copy({required bool cut}) {
    if (!_placed || _base == _extent) return true;
    final copied = _text.substring(_start, _end);
    final clipboard = widget.editing.clipboard;
    if (clipboard == null) {
      unawaited(Clipboard.setData(ClipboardData(text: copied)));
    } else {
      final html = switch ((clipboard.acceptsHtml, _source)) {
        (true, final source?) => source.htmlOfSource(_start, _end),
        _ => '',
      };
      unawaited(
        clipboard.write(
          copied,
          html: switch (html.isEmpty) {
            true => null,
            false => html,
          },
        ),
      );
    }
    if (cut) _intent(ReplaceText(_start, _end, ''));
    return true;
  }

  bool _paste() {
    if (!_placed) return false;
    final start = _start;
    final end = _end;
    final text = _text;
    unawaited(
      Clipboard.getData(Clipboard.kTextPlain).then((data) {
        final pasted = data?.text;
        if (!mounted || pasted == null || pasted.isEmpty) return;
        if (!identical(text, _text) && text != _text) return;
        _intent(ReplaceText(start, end, pasted));
      }),
    );
    return true;
  }

  // The pointer.

  Offset? _lastDown;
  Duration? _lastDownTime;
  var _clicks = 0;
  var _dragging = false;

  static const Duration _multiClick = Duration(milliseconds: 400);

  void _pointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    final render = _render;
    if (render == null) return;
    final local = render.globalToLocal(event.position);
    // A picture is clicked as the text it stands in; other widgets standing
    // for elements take their own clicks.
    final slot = render.slotAt(local);
    final picture = switch (slot) {
      (:final node, inline: true) => geometry?.isPicture(node) ?? false,
      _ => false,
    };
    if (slot != null && !picture) return;
    final near =
        _lastDown != null &&
        _lastDownTime != null &&
        event.timeStamp - (_lastDownTime ?? Duration.zero) < _multiClick &&
        (event.position - (_lastDown ?? Offset.zero)).distance < 6;
    _clicks = switch (near) {
      true => _clicks % 3 + 1,
      false => 1,
    };
    _lastDown = event.position;
    _lastDownTime = event.timeStamp;
    if (!_focus.hasPrimaryFocus) _focus.requestFocus();
    final layout = geometry;
    if (layout == null) return;
    _dragging = true;
    switch (_clicks) {
      case 2:
        if (layout.wordAt(local) case (final start, final end)) {
          _setSelection(start, end, reveal: _Reveal.none);
        }
        return;
      case 3:
        _selectParagraph(layout, local);
        return;
    }
    final offset = layout.offsetAt(local);
    if (offset == null) return;
    final extend = HardwareKeyboard.instance.isShiftPressed && _placed;
    _setSelection(
      switch (extend) {
        true => _base,
        false => offset,
      },
      offset,
      reveal: _Reveal.none,
    );
  }

  void _selectParagraph(EditGeometry layout, Offset local) {
    final offset = layout.offsetAt(local);
    if (offset == null) return;
    final start = layout.moved(offset, CaretMove.lineStart) ?? offset;
    final end = layout.moved(offset, CaretMove.lineEnd) ?? offset;
    _setSelection(start, end, reveal: _Reveal.none);
  }

  void _pointerMove(PointerMoveEvent event) {
    if (!_dragging || _clicks != 1) return;
    final render = _render;
    final layout = geometry;
    if (render == null || layout == null) return;
    final offset = layout.offsetAt(render.globalToLocal(event.position));
    if (offset == null || offset == _extent) return;
    _setSelection(_base, offset, reveal: _Reveal.caret);
  }

  void _pointerUp(PointerEvent event) => _dragging = false;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final selectionColor =
        widget.editing.selectionColor ??
        DefaultSelectionStyle.of(context).selectionColor ??
        const Color(0x663390FF);
    final caretColor =
        widget.editing.caretColor ??
        DefaultSelectionStyle.of(context).cursorColor ??
        style.color ??
        const Color(0xFF000000);
    final paint = switch (_placed && _focus.hasPrimaryFocus) {
      true => EditPaint(
        text: _text,
        base: _base,
        extent: _extent,
        caretColor: caretColor,
        selectionColor: selectionColor,
        showsCaret: _caretOn,
        composing: _composing,
      ),
      false => null,
    };
    return Focus(
      focusNode: _focus,
      autofocus: widget.editing.autofocus,
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: Listener(
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerUp: _pointerUp,
          onPointerCancel: _pointerUp,
          child: widget.builder(context, paint, _renderKey),
        ),
      ),
    );
  }
}

/// How far a new selection scrolls the page to show its caret.
enum _Reveal {
  /// Not at all: a click puts the caret where the reader is looking, as a
  /// browser's does.
  none,

  /// Just the caret, as a selection dragged past the view's edge does.
  caret,

  /// The caret with a line to spare around it, as keys and typing do.
  withRoom,
}
