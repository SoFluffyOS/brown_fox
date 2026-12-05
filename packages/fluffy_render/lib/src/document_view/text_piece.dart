import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/src/document_view/document_text.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// What a [TextPiece] reads from the render object it belongs to.
abstract interface class TextPieceHost {
  DocumentText get text;

  RenderBox get box;

  ui.Paragraph paragraphOf(InlineRun run);

  /// The rectangles of the block widgets, by their order, `null` for one
  /// not shown.
  List<ui.Rect?> get blockSlotRects;

  /// Whether the piece [index] has a block widget right after it, or right
  /// before it with [after] off, whose text a selection runs into.
  bool blockSlotBeside(int index, {required bool after});

  void selectionChanged();

  /// Whether the page's text is at hand; a page at rest lets it go.
  bool get hasText;

  /// Makes the page's text again if the page let it go.
  void ensureText();
}

/// The text of a document between two widgets standing in for elements, as
/// one [Selectable]: a selection that runs through the page selects it a
/// piece at a time, the widgets' own text between.
class TextPiece extends ChangeNotifier implements Selectable {
  TextPiece(this.host, this.index);

  final TextPieceHost host;

  /// The piece's place among the pieces, which sorts it among the widgets.
  final int index;

  TextPlace? _start;
  TextPlace? _end;

  /// What the piece answered last while its page is at rest.
  List<ui.Rect> _boxesAtRest = const [];
  var _hasContentAtRest = false;

  /// The page is about to let its text go: keeps what the selection area
  /// asks of a piece with nothing selected.
  void rest() {
    _boxesAtRest = boundingBoxes;
    _hasContentAtRest = _runs.isNotEmpty;
  }

  /// What [rest] kept, for a view of the same page shown again later.
  ({List<ui.Rect> boxes, bool hasContent}) get atRest =>
      (boxes: _boxesAtRest, hasContent: _hasContentAtRest);

  /// Answers as at rest with what [atRest] gave for the same page.
  void restAs(({List<ui.Rect> boxes, bool hasContent}) kept) {
    _boxesAtRest = kept.boxes;
    _hasContentAtRest = kept.hasContent;
  }

  /// Whether each edge was put at an end of the piece because it is past
  /// that end, so the selection runs on into what is beside the piece.
  var _startOutside = false;
  var _endOutside = false;

  bool _outsideAt(TextPlace place) =>
      (place == _start && _startOutside) || (place == _end && _endOutside);

  /// Whether the selection runs into the piece from what comes before it.
  bool get runsIn => _runsIn;

  /// Whether the selection runs on from the piece into what comes after it.
  bool get runsOut => _runsOut;

  bool get _runsIn => switch (range) {
    (final from, _) => from == _first && _outsideAt(from),
    null => false,
  };

  bool get _runsOut => switch (range) {
    (_, final to) => to == _last && _outsideAt(to),
    null => false,
  };

  void _setOutside({required bool start, required bool end}) {
    _startOutside = start;
    _endOutside = end;
  }

  List<PieceRun> get _runs => switch (index < host.text.pieces.length) {
    true => host.text.pieces[index],
    false => const [],
  };

  TextPlace? get _first => switch (_runs) {
    [] => null,
    [final first, ...] => (run: first.run, offset: first.start),
  };

  TextPlace? get _last => switch (_runs) {
    [] => null,
    [..., final last] => (run: last.run, offset: last.end),
  };

  /// The selected range, start before end, or `null`.
  (TextPlace, TextPlace)? get range {
    final start = _start;
    final end = _end;
    if (start == null || end == null) return null;
    if (compareTextPlaces(start, end) <= 0) return (start, end);
    return (end, start);
  }

  /// Forgets the selection, as when the text it was in changed.
  void reset() {
    _start = null;
    _end = null;
    _setOutside(start: false, end: false);
    _changed();
  }

  // Geometry.

  @override
  SelectionGeometry get value => _geometry ??= _computeGeometry();
  SelectionGeometry? _geometry;

  /// The layout moved the text: what was worked out of it is worked out
  /// again.
  void layoutChanged() {
    final start = _start;
    final end = _end;
    final first = _first;
    final last = _last;
    if (start != null && end != null && first != null && last != null) {
      _start = _clamp(start, first, last);
      _end = _clamp(end, first, last);
    }
    _geometry = null;
    notifyListeners();
  }

  static TextPlace _clamp(TextPlace place, TextPlace first, TextPlace last) {
    if (compareTextPlaces(place, first) < 0) return first;
    if (compareTextPlaces(place, last) > 0) return last;
    return place;
  }

  void _changed() {
    _geometry = null;
    notifyListeners();
    host.selectionChanged();
  }

  SelectionGeometry _computeGeometry() {
    final hasContent = switch (host.hasText) {
      true => _runs.isNotEmpty,
      false => _hasContentAtRest,
    };
    final start = _start;
    final end = _end;
    if (start == null || end == null) {
      return SelectionGeometry(
        status: SelectionStatus.none,
        hasContent: hasContent,
      );
    }
    final forward = compareTextPlaces(start, end) <= 0;
    final collapsed = start == end;
    return SelectionGeometry(
      status: switch (collapsed) {
        true => SelectionStatus.collapsed,
        false => SelectionStatus.uncollapsed,
      },
      hasContent: hasContent,
      startSelectionPoint: _point(start, switch (forward) {
        true => TextSelectionHandleType.left,
        false => TextSelectionHandleType.right,
      }, collapsed: collapsed),
      endSelectionPoint: _point(end, switch (forward) {
        true => TextSelectionHandleType.right,
        false => TextSelectionHandleType.left,
      }, collapsed: collapsed),
      selectionRects: selectionRects(),
    );
  }

  SelectionPoint _point(
    TextPlace place,
    TextSelectionHandleType type, {
    required bool collapsed,
  }) {
    final caret = caretRect(place);
    return SelectionPoint(
      localPosition: caret.bottomLeft,
      lineHeight: caret.height,
      handleType: switch (collapsed) {
        true => TextSelectionHandleType.collapsed,
        false => type,
      },
    );
  }

  /// Where a caret at [place] stands, in the render object's frame.
  ui.Rect caretRect(TextPlace place) {
    final runs = host.text.runs;
    if (place.run >= runs.length || place.run < 0) return ui.Rect.zero;
    final textRun = runs[place.run];
    final paragraph = host.paragraphOf(textRun.run);
    final offset = place.offset.clamp(0, textRun.length);
    return PageSelection.caretInParagraph(
      paragraph,
      offset,
    ).shift(textRun.origin);
  }

  /// The rectangles the selection covers, in the render object's frame.
  List<ui.Rect> selectionRects() {
    final selected = range;
    if (selected == null) return const [];
    final (from, to) = selected;
    final rects = <ui.Rect>[];
    final runs = host.text.runs;
    for (final piece in _runs) {
      if (piece.run < from.run || piece.run > to.run) continue;
      final start = switch (piece.run == from.run) {
        true => math.max(from.offset, piece.start),
        false => piece.start,
      };
      final end = switch (piece.run == to.run) {
        true => math.min(to.offset, piece.end),
        false => piece.end,
      };
      if (end <= start) continue;
      final textRun = runs[piece.run];
      final paragraph = host.paragraphOf(textRun.run);
      for (final box in paragraph.getBoxesForRange(start, end)) {
        rects.add(box.toRect().shift(textRun.origin));
      }
    }
    return rects;
  }

  @override
  List<ui.Rect> get boundingBoxes {
    if (!host.hasText) return _boxesAtRest;
    return [for (final piece in _runs) host.text.runs[piece.run].bounds];
  }

  @override
  Matrix4 getTransformTo(RenderObject? ancestor) =>
      host.box.getTransformTo(ancestor);

  @override
  ui.Size get size => host.box.size;

  LayerLink? _startHandle;
  LayerLink? _endHandle;

  /// The layers selection handles follow, for the render object to place.
  (LayerLink?, LayerLink?) get handles => (_startHandle, _endHandle);

  @override
  void pushHandleLayers(LayerLink? startHandle, LayerLink? endHandle) {
    if (startHandle == _startHandle && endHandle == _endHandle) return;
    _startHandle = startHandle;
    _endHandle = endHandle;
    host.selectionChanged();
  }

  // Content.

  @override
  SelectedContent? getSelectedContent() {
    final selected = range;
    if (selected != null) host.ensureText();
    if (selected == null) return null;
    final (from, to) = selected;
    final text = host.text.textBetween(from, to);
    final before = switch (_runsIn &&
        host.blockSlotBeside(index, after: false)) {
      true => '\n',
      false => '',
    };
    final after = switch (_runsOut &&
        host.blockSlotBeside(index, after: true)) {
      true => '\n',
      false => '',
    };
    return SelectedContent(plainText: '$before$text$after');
  }

  @override
  int get contentLength {
    host.ensureText();
    return _lengthTo(_last);
  }

  /// Characters of the piece before [place].
  int _lengthTo(TextPlace? place) {
    if (place == null) return 0;
    var length = 0;
    for (final piece in _runs) {
      if (piece.run > place.run) break;
      final end = switch (piece.run == place.run) {
        true => place.offset.clamp(piece.start, piece.end),
        false => piece.end,
      };
      length += end - piece.start;
    }
    return length;
  }

  @override
  SelectedContentRange? getSelection() {
    final start = _start;
    final end = _end;
    if (start == null || end == null) return null;
    return SelectedContentRange(
      startOffset: _lengthTo(start),
      endOffset: _lengthTo(end),
    );
  }

  // Events.

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) {
    if (event is ClearSelectionEvent && range == null) {
      return SelectionResult.none;
    }
    host.ensureText();
    final first = _first;
    final last = _last;
    if (first == null || last == null) return SelectionResult.none;
    return switch (event) {
      SelectionEdgeUpdateEvent() => _edge(event, first, last),
      SelectAllSelectionEvent() => _selectAll(first, last),
      ClearSelectionEvent() => _clear(),
      SelectWordSelectionEvent(:final globalPosition) => _boundary(
        globalPosition,
        first,
        last,
        word: true,
      ),
      SelectParagraphSelectionEvent(:final globalPosition) => _boundary(
        globalPosition,
        first,
        last,
        word: false,
      ),
      GranularlyExtendSelectionEvent() => _extend(event, first, last),
      DirectionallyExtendSelectionEvent(:final isEnd, :final direction) =>
        _extend(
          GranularlyExtendSelectionEvent(
            forward:
                direction == SelectionExtendDirection.nextLine ||
                direction == SelectionExtendDirection.forward,
            isEnd: isEnd,
            granularity: TextGranularity.line,
          ),
          first,
          last,
        ),
      _ => SelectionResult.none,
    };
  }

  TextPlace _placeAt(ui.Offset globalPosition) {
    final local = host.box.globalToLocal(globalPosition);
    return host.text.placeAt(local, host.paragraphOf, host.blockSlotRects);
  }

  SelectionResult _edge(
    SelectionEdgeUpdateEvent event,
    TextPlace first,
    TextPlace last,
  ) {
    final isEnd = event.type == SelectionEventType.endEdgeUpdate;
    final place = _placeAt(event.globalPosition);
    final (target, result) = switch (place) {
      final at when compareTextPlaces(at, first) < 0 => (
        first,
        SelectionResult.previous,
      ),
      final at when compareTextPlaces(at, last) > 0 => (
        last,
        SelectionResult.next,
      ),
      final at => (
        _snap(at, event.granularity, isEnd: isEnd),
        SelectionResult.end,
      ),
    };
    final outside = result != SelectionResult.end;
    switch (isEnd) {
      case true:
        _end = target;
        _endOutside = outside;
        _start ??= target;
      case false:
        _start = target;
        _startOutside = outside;
        _end ??= target;
    }
    _changed();
    return result;
  }

  TextPlace _snap(
    TextPlace place,
    TextGranularity granularity, {
    required bool isEnd,
  }) {
    if (granularity != TextGranularity.word) return place;
    final text = host.text.runs[place.run].text;
    final (start, end) = TextBoundaries.wordAt(text, place.offset);
    final anchor = switch (isEnd) {
      true => _start,
      false => _end,
    };
    final forward = anchor == null || compareTextPlaces(anchor, place) <= 0;
    return (
      run: place.run,
      offset: switch (forward) {
        true => end,
        false => start,
      },
    );
  }

  SelectionResult _selectAll(TextPlace first, TextPlace last) {
    _start = first;
    _end = last;
    _setOutside(start: true, end: true);
    _changed();
    return SelectionResult.none;
  }

  SelectionResult _clear() {
    if (_start == null && _end == null) return SelectionResult.none;
    _start = null;
    _end = null;
    _setOutside(start: false, end: false);
    _changed();
    return SelectionResult.none;
  }

  SelectionResult _boundary(
    ui.Offset globalPosition,
    TextPlace first,
    TextPlace last, {
    required bool word,
  }) {
    final place = _placeAt(globalPosition);
    if (compareTextPlaces(place, first) < 0) return SelectionResult.previous;
    if (compareTextPlaces(place, last) > 0) return SelectionResult.next;
    final textRun = host.text.runs[place.run];
    final (start, end) = switch (word) {
      true => TextBoundaries.wordAt(textRun.text, place.offset),
      false => (0, textRun.length),
    };
    _start = _clamp((run: place.run, offset: start), first, last);
    _end = _clamp((run: place.run, offset: end), first, last);
    _setOutside(start: false, end: false);
    _changed();
    return SelectionResult.end;
  }

  SelectionResult _extend(
    GranularlyExtendSelectionEvent event,
    TextPlace first,
    TextPlace last,
  ) {
    final edge = switch (event.isEnd) {
      true => _end,
      false => _start,
    };
    // A selection that starts in this piece by the keyboard starts at the
    // end it is moving away from.
    final from =
        edge ??
        switch (event.forward) {
          true => first,
          false => last,
        };
    final moved = _step(from, event.granularity, forward: event.forward);
    final (target, result) = switch (moved) {
      final at when compareTextPlaces(at, first) < 0 => (
        first,
        SelectionResult.previous,
      ),
      final at when compareTextPlaces(at, last) > 0 => (
        last,
        SelectionResult.next,
      ),
      final at => (at, SelectionResult.end),
    };
    final outside = result != SelectionResult.end;
    switch (event.isEnd) {
      case true:
        _end = target;
        _endOutside = outside;
        _start ??= from;
      case false:
        _start = target;
        _startOutside = outside;
        _end ??= from;
    }
    _changed();
    return result;
  }

  TextPlace _step(
    TextPlace place,
    TextGranularity granularity, {
    required bool forward,
  }) {
    final runs = host.text.runs;
    final text = runs[place.run].text;
    final offset = place.offset.clamp(0, text.length);
    final atEnd = switch (forward) {
      true => offset >= text.length,
      false => offset <= 0,
    };
    if (atEnd && granularity != TextGranularity.document) {
      final next =
          place.run +
          switch (forward) {
            true => 1,
            false => -1,
          };
      if (next < 0) return (run: 0, offset: -1);
      if (next >= runs.length) {
        return (run: runs.length - 1, offset: runs.last.length + 1);
      }
      return (
        run: next,
        offset: switch (forward) {
          true => 0,
          false => runs[next].length,
        },
      );
    }
    final target = switch ((granularity, forward)) {
      (TextGranularity.character, true) => TextBoundaries.nextCharacter(
        text,
        offset,
      ),
      (TextGranularity.character, false) => TextBoundaries.previousCharacter(
        text,
        offset,
      ),
      (TextGranularity.word, true) => TextBoundaries.nextWordEnd(text, offset),
      (TextGranularity.word, false) => TextBoundaries.previousWordStart(
        text,
        offset,
      ),
      (TextGranularity.line || TextGranularity.paragraph, _) => _lineEdge(
        place.run,
        offset,
        forward: forward,
      ),
      (TextGranularity.document, true) => text.length + 1,
      (TextGranularity.document, false) => -1,
    };
    return (run: place.run, offset: target);
  }

  int _lineEdge(int run, int offset, {required bool forward}) {
    final textRun = host.text.runs[run];
    final paragraph = host.paragraphOf(textRun.run);
    final line = paragraph.getLineBoundary(ui.TextPosition(offset: offset));
    return switch (forward) {
      true => math.min(line.end, textRun.length),
      false => line.start,
    };
  }
}
