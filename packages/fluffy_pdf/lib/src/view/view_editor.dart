import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/engine/drawing_path.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';
import 'package:fluffy_pdf/src/view/pdf_editing.dart';
import 'package:fluffy_pdf/src/view/selection_driver.dart';
import 'package:fluffy_pdf/src/view/sketchpad.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// A field that is being filled in, and the box it was tapped in.
typedef OpenField = ({PdfFormField field, PdfFieldBox box});

/// Fills in the form and changes the annotations of the document in a view.
///
/// Notifies its listeners when another field is open, another annotation is
/// selected, or what is on the pages has changed.
final class ViewEditor extends ChangeNotifier {
  ViewEditor(this.document, this.viewport, this.driver, this._options) {
    _pad = Sketchpad(document, viewport, notifyListeners);
    _changes = document.changedPages.listen(_changed);
    viewport.addListener(_moved);
    _moved();
  }

  final PdfDocument document;
  final PdfViewport viewport;
  final SelectionDriver driver;
  late final StreamSubscription<Set<int>> _changes;
  late final Sketchpad _pad;

  PdfEditing _options;

  PdfEditing get options => _options;

  set options(PdfEditing value) {
    _options = value;
    if (!canFill && _open != null) close();
    _moved();
  }

  bool get canFill => _options.canFillForms;

  bool get canAnnotate => _options.canAnnotate;

  /// Called for buttons that lead out of the document.
  void Function(String uri)? onUri;

  ui.Color? _markColor;

  /// The color for new marks and drawings. Until one is chosen, text is marked
  /// in yellow and drawings are red.
  ui.Color get markColor =>
      _markColor ??
      switch (isDrawing) {
        true => const ui.Color(0xFFE5392B),
        false => const ui.Color(0xFFFFD400),
      };

  set markColor(ui.Color value) => _markColor = value;

  /// How wide the lines of new drawings are, in points.
  double lineWidth = 2;

  /// Whether what touches a page draws on it.
  bool get isDrawing => canAnnotate && (_markMode?.isDrawing ?? false);

  /// Where the selected annotation is held, in points, and how far it was
  /// dragged from there.
  ui.Offset? _grip;
  ui.Offset _dragged = ui.Offset.zero;
  int _gripPointer = -1;

  /// Whether the selected annotation is being moved.
  bool get isMoving => _grip != null && _dragged != ui.Offset.zero;

  final Map<int, List<PdfFormField>> _fields = {};

  /// The pages whose fields may be different by now.
  final Set<int> _oldFields = {};

  /// Counts the changes, to tell whether something was read before the last.
  int _change = 0;
  final Map<int, List<PdfAnnotation>> _annotations = {};
  final Set<int> _reading = {};
  bool _isDisposed = false;

  OpenField? _open;
  PdfAnnotation? _selected;
  PdfAnnotationKind? _markMode;

  OpenField? get openField => _open;

  PdfAnnotation? get selected => _selected;

  /// What becomes of text when it is selected, or null to just select it. In
  /// the mode for notes, a tap puts one there.
  PdfAnnotationKind? get markMode => _markMode;

  set markMode(PdfAnnotationKind? value) {
    if (value == _markMode) return;
    _pad
      ..cancel()
      ..finishInk();
    if (value != null) select(null);
    _markMode = value;
    notifyListeners();
  }

  List<PdfFormField> fieldsOn(int page) => _fields[page] ?? const [];

  // Reading.

  void _moved() {
    if (!canFill || viewport.isMoving || !viewport.isShown) return;
    final (from, to) = viewport.visiblePages;
    for (var page = from; page <= to; page++) {
      final isKnown = _fields.containsKey(page) && !_oldFields.contains(page);
      if (isKnown || !_reading.add(page)) continue;
      unawaited(_readFields(page).then((_) => _reading.remove(page)));
    }
  }

  Future<List<PdfFormField>> _readFields(int page) async {
    if (_fields[page] case final known? when !_oldFields.contains(page)) {
      return known;
    }
    final change = _change;
    List<PdfFormField> fields;
    try {
      fields = await document.fields(page: page);
    } on Object {
      // A form that cannot be read cannot be filled in.
      fields = const [];
    }
    if (_isDisposed) return const [];
    // Something else has changed since, so there is more to read.
    if (change != _change) return _readFields(page);
    final hadFields = _fields[page]?.isNotEmpty ?? false;
    _fields[page] = fields;
    _oldFields.remove(page);
    if (hadFields || fields.isNotEmpty) notifyListeners();
    return fields;
  }

  Future<List<PdfAnnotation>> _readAnnotations(int page) async {
    if (_annotations[page] case final known?) return known;
    final change = _change;
    List<PdfAnnotation> annotations;
    try {
      annotations = await document.annotations(page);
    } on Object {
      annotations = const [];
    }
    if (_isDisposed) return const [];
    if (change != _change) return _readAnnotations(page);
    return _annotations[page] = annotations;
  }

  void _changed(Set<int> pages) {
    _change++;
    // Fields stay where they are until they are read again: without them, the
    // page would flash.
    _oldFields.addAll(pages.where(_fields.containsKey));
    pages.forEach(_annotations.remove);
    if (_open case final open? when pages.contains(open.box.page)) {
      unawaited(_followOpen(open));
    }
    if (_selected case final selected? when pages.contains(selected.page)) {
      unawaited(_followSelected(selected));
    }
    _moved();
    notifyListeners();
  }

  /// Finds the open field again after a change.
  Future<void> _followOpen(OpenField old) async {
    final fields = await _readFields(old.box.page);
    final now = _open;
    if (_isDisposed || now == null || now.field.name != old.field.name) return;
    for (final field in fields) {
      if (field.name != old.field.name) continue;
      _open = (field: field, box: now.box);
      return notifyListeners();
    }
    close();
  }

  /// Finds the selected annotation again after a change.
  Future<void> _followSelected(PdfAnnotation old) async {
    final all = await _readAnnotations(old.page);
    if (_isDisposed || _selected?.id != old.id) return;
    for (final one in all) {
      if (one.id != old.id) continue;
      _selected = one;
      return notifyListeners();
    }
    select(null);
  }

  // Drawing and moving.

  /// Takes [event] if it draws or moves something. The page then stays where
  /// it is.
  bool pointerDown(PointerDownEvent event) {
    if (_grip != null) {
      // Two fingers zoom.
      _letGo();
      return false;
    }
    final mode = _markMode;
    if (isDrawing && mode != null) {
      return _pad.begin(event, mode, markColor, lineWidth);
    }
    final selected = _selected;
    final isMovable =
        selected != null &&
        (selected.kind.isDrawing || selected.kind == PdfAnnotationKind.note);
    if (!canAnnotate || !isMovable) return false;
    final hit = viewport.hit(event.localPosition);
    if (hit == null || hit.$1 != selected.page) return false;
    final (page, at) = hit;
    final [left, top, right, bottom] = selected.bounds;
    final area = ui.Rect.fromLTRB(left, top, right, bottom);
    if (!area.inflate(_reach / viewport.scaleOf(page)).contains(at)) {
      return false;
    }
    _gripPointer = event.pointer;
    _grip = at;
    _dragged = ui.Offset.zero;
    return true;
  }

  /// How far a finger may be off, in logical pixels.
  static const double _reach = 10;

  void pointerMove(PointerMoveEvent event) {
    _pad.move(event);
    final grip = _grip;
    final selected = _selected;
    if (grip == null || selected == null || event.pointer != _gripPointer) {
      return;
    }
    final at = viewport.pointOn(selected.page, event.localPosition);
    final isTap =
        _dragged == ui.Offset.zero &&
        (at - grip).distance * viewport.scaleOf(selected.page) < _reach;
    if (isTap) return;
    _dragged = at - grip;
    notifyListeners();
  }

  void pointerUp(PointerUpEvent event) {
    _hasDrawn = isDrawing && _pad.isActive && _pad.end(event, _options.author);
    if (event.pointer != _gripPointer || _grip == null) return;
    final selected = _selected;
    final dragged = _dragged;
    _letGo();
    if (selected == null || dragged == ui.Offset.zero) return;
    // Its frame and buttons go there at once, before the document does.
    _selected = selected.movedBy(dragged.dx, dragged.dy);
    _pad.showMoved(selected, dragged);
  }

  void pointerCancel() {
    _pad.cancel();
    _letGo();
  }

  void _letGo() {
    if (_grip == null) return;
    _grip = null;
    _gripPointer = -1;
    _dragged = ui.Offset.zero;
    notifyListeners();
  }

  /// Whether the pointer that was lifted last has left a drawing, so that it
  /// was no tap.
  bool _hasDrawn = false;

  /// Tells that once.
  bool takeDrawn() {
    final hasDrawn = _hasDrawn;
    _hasDrawn = false;
    return hasDrawn;
  }

  // Taps.

  /// Handles a tap on the point [at] of [page]. Returns whether something was
  /// there for it.
  Future<bool> tap(int page, ui.Offset at) async {
    final hadOpen = _open != null || _selected != null;
    close();
    if (canAnnotate) {
      if (_markMode == PdfAnnotationKind.note) {
        final note = await document.addAnnotation(
          PdfAnnotationKind.note,
          page: page,
          boxes: [at.dx, at.dy, at.dx, at.dy],
          color: markColor,
          author: _options.author,
        );
        if (!_isDisposed) select(note);
        return true;
      }
      final annotations = await _readAnnotations(page);
      if (_isDisposed) return true;
      for (final one in annotations.reversed) {
        final isHit = switch (one.kind) {
          // It may cover most of the page.
          PdfAnnotationKind.other => false,
          final kind when kind.isDrawing => drawingCovers(
            one,
            at.dx,
            at.dy,
            _reach / viewport.scaleOf(page),
          ),
          _ => _covers(one.boxes, at),
        };
        if (isHit) {
          select(one);
          return true;
        }
      }
    }
    if (!canFill) return hadOpen;
    // The fields of a document that is still being downloaded come last.
    final fields = switch (document.isComplete) {
      true => await _readFields(page),
      false => fieldsOn(page),
    };
    if (_isDisposed) return true;
    for (final field in fields.reversed) {
      for (final box in field.boxes) {
        if (!_covers([box.left, box.top, box.right, box.bottom], at)) continue;
        return _use(field, box, at) || hadOpen;
      }
    }
    return hadOpen;
  }

  static bool _covers(List<double> boxes, ui.Offset at) {
    // Thin things need some room for a finger.
    const slack = 2.0;
    for (var i = 0; i + 3 < boxes.length; i += 4) {
      final isInside =
          at.dx >= boxes[i] - slack &&
          at.dy >= boxes[i + 1] - slack &&
          at.dx <= boxes[i + 2] + slack &&
          at.dy <= boxes[i + 3] + slack;
      if (isInside) return true;
    }
    return false;
  }

  bool _use(PdfFormField field, PdfFieldBox box, ui.Offset at) {
    if (field.kind == PdfFieldKind.button) {
      if (field.isReset) unawaited(document.clearForm());
      final uri = field.uri;
      if (uri != null) onUri?.call(uri);
      return field.isReset || uri != null;
    }
    if (field.isReadOnly) return false;
    switch (field.kind) {
      case PdfFieldKind.checkBox || PdfFieldKind.radio:
        final isOn = field.values.contains(box.choice);
        if (isOn && field.kind == PdfFieldKind.radio) return true;
        unawaited(
          fill(field, [
            if (!isOn) box.choice,
          ]),
        );
      case PdfFieldKind.listBox:
        final line = (at.dy - box.top - 2) ~/ listLineHeight(field.textSize);
        final choice = field.choices.elementAtOrNull(line);
        if (choice == null) return true;
        unawaited(fill(field, toggled(field, choice.value)));
      case _:
        open(field, box);
    }
    return true;
  }

  /// What is chosen in [field] after [value] was tapped, in the order of the
  /// list.
  static List<String> toggled(PdfFormField field, String value) {
    if (!field.allowsSeveral) return [value];
    final chosen = field.values.toSet();
    if (!chosen.add(value)) chosen.remove(value);
    return [
      for (final choice in field.choices)
        if (chosen.contains(choice.value)) choice.value,
    ];
  }

  // Fields.

  void open(PdfFormField field, PdfFieldBox box) {
    _open = (field: field, box: box);
    viewport.moveTo(
      viewport.offsetToShow(
        box.page,
        ui.Rect.fromLTRB(box.left, box.top, box.right, box.bottom),
      ),
    );
    _options.onFieldFocused?.call(field);
    notifyListeners();
  }

  /// Puts down whatever is open or selected.
  void close() {
    if (_open != null) {
      _open = null;
      _options.onFieldFocused?.call(null);
      notifyListeners();
    }
    if (_selected != null) select(null);
  }

  /// Puts [values] into [field] and tells the app.
  Future<void> fill(PdfFormField field, List<String> values) async {
    await document.fillForm({field.name: values});
    await _tell(field.name);
  }

  Future<void> sign(
    PdfFormField field,
    List<List<ui.Offset>> strokes,
    double aspect,
  ) async {
    await document.signField(field.name, strokes, aspect: aspect);
    await _tell(field.name);
  }

  Future<void> _tell(String name) async {
    final tell = _options.onFieldChanged;
    if (tell == null || _isDisposed) return;
    for (final field in await document.fields()) {
      if (field.name == name && !_isDisposed) return tell(field);
    }
  }

  /// Opens the field [step] further on that text can be typed into, or that
  /// has something to choose.
  Future<void> openNext(int step) async {
    final now = _open;
    if (now == null) return;
    final fields = [
      for (final field in await document.fields())
        if (!field.isReadOnly && _opens(field.kind)) field,
    ];
    if (_isDisposed || fields.isEmpty) return;
    final at = fields.indexWhere((field) => field.name == now.field.name);
    final next = fields[(at + step) % fields.length];
    if (next.boxes.firstOrNull case final box?) open(next, box);
  }

  static bool _opens(PdfFieldKind kind) =>
      kind == PdfFieldKind.text || kind == PdfFieldKind.comboBox;

  // Annotations.

  void select(PdfAnnotation? annotation) {
    if (annotation == _selected) return;
    _selected = annotation;
    _options.onAnnotationSelected?.call(annotation);
    notifyListeners();
  }

  /// Marks the text that is selected.
  Future<void> markSelection(PdfAnnotationKind kind, {ui.Color? color}) async {
    final selection = driver.selection;
    final start = selection.start;
    final end = selection.end;
    if (start == null || end == null) return;
    final boxes = {
      for (var page = start.page; page <= end.page; page++)
        page: selection.boxesOn(page),
    };
    driver.clear();
    for (final MapEntry(key: page, value: lines) in boxes.entries) {
      if (lines.length < 4) continue;
      await document.addAnnotation(
        kind,
        page: page,
        boxes: lines,
        color: color ?? markColor,
        author: _options.author,
      );
      if (_isDisposed) return;
    }
  }

  /// Called when fingers or the mouse have finished a selection.
  void selectionEnded() {
    final mode = _markMode;
    if (mode == null || !canAnnotate) return;
    if (mode == PdfAnnotationKind.note || mode.isDrawing) return;
    unawaited(markSelection(mode));
  }

  /// The cursor over the point [at] of [page], or null if nothing is there.
  MouseCursor? cursorAt(int page, ui.Offset at) {
    if (isDrawing) return SystemMouseCursors.precise;
    if (_markMode == PdfAnnotationKind.note) return SystemMouseCursors.copy;
    if (!canFill) return null;
    for (final field in fieldsOn(page).reversed) {
      if (field.isReadOnly) continue;
      for (final box in field.boxes) {
        if (!_covers([box.left, box.top, box.right, box.bottom], at)) continue;
        return switch (field.kind) {
          PdfFieldKind.text => SystemMouseCursors.text,
          _ => SystemMouseCursors.click,
        };
      }
    }
    return null;
  }

  /// Takes changes back, and removes what is selected. Returns whether
  /// [event] did anything.
  bool handleKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final key = event.logicalKey;
    final keys = HardwareKeyboard.instance;
    if (keys.isMetaPressed || keys.isControlPressed) {
      if (key != LogicalKeyboardKey.keyZ) return false;
      if (keys.isShiftPressed) {
        if (!document.canRedo) return false;
        unawaited(document.redo());
        return true;
      }
      if (!document.canUndo) return false;
      unawaited(document.undo());
      return true;
    }
    final selected = _selected;
    if (selected == null) return false;
    switch (key) {
      case LogicalKeyboardKey.escape:
        select(null);
        return true;
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        select(null);
        unawaited(document.removeAnnotation(selected));
        return true;
    }
    return false;
  }

  /// Paints what can be filled in on [page], and what is selected, on
  /// [canvas], whose unit is a point of the page.
  void paint(ui.Canvas canvas, int page) {
    final fields = _fields[page];
    if (canFill && fields != null) {
      final paint = ui.Paint()..color = _options.fieldColor;
      for (final field in fields) {
        if (field.isReadOnly || field.kind == PdfFieldKind.button) continue;
        for (final box in field.boxes) {
          canvas.drawRect(
            ui.Rect.fromLTRB(box.left, box.top, box.right, box.bottom),
            paint,
          );
        }
      }
    }
    _pad.paint(canvas, page);
    final selected = _selected;
    if (selected == null || selected.page != page) return;
    final [left, top, right, bottom] = selected.bounds;
    canvas.drawRRect(
      ui.RRect.fromLTRBR(
        left - 2,
        top - 2,
        right + 2,
        bottom + 2,
        const ui.Radius.circular(2),
      ).shift(_dragged),
      ui.Paint()
        ..color = _options.accentColor
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    viewport.removeListener(_moved);
    unawaited(_changes.cancel());
    super.dispose();
  }
}
