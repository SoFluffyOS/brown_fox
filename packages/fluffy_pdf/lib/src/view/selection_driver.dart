import 'dart:async';

import 'package:fluffy_pdf/src/view/text_selection.dart';
import 'package:fluffy_pdf/src/view/view_motion.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Turns what fingers, a mouse and keys do into a selection.
final class SelectionDriver extends ChangeNotifier {
  SelectionDriver(this._viewport, this.selection, this._motion) {
    selection.addListener(_selectionChanged);
  }

  final PdfViewport _viewport;
  final PdfTextSelection selection;
  final ViewMotion _motion;

  bool _isDragging = false;
  bool _hasHandles = false;
  bool _hasToolbar = false;
  bool _isDisposed = false;
  Offset _last = Offset.zero;
  Offset? _menuPosition;

  bool get isDragging => _isDragging;

  /// Whether a finger or the button of the mouse is still down.
  bool _isHeld = false;

  /// Finds the text for the last touch.
  Future<void> _work = Future.value();

  /// Called when fingers or the mouse have finished a selection.
  VoidCallback? onEnded;

  /// Whether fingers made the selection, which need something to hold.
  bool get hasHandles => _hasHandles && !selection.isEmpty;

  bool get hasToolbar => _hasToolbar && !_isDragging && !selection.isEmpty;

  /// Where the toolbar was asked for, or null for next to the selection.
  Offset? get menuPosition => _menuPosition;

  /// Selects the word at [position]. Returns whether there is one.
  Future<bool> selectWordAt(Offset position, {required bool isTouch}) async {
    final hit = _viewport.hit(position);
    if (hit == null) return false;
    final (page, at) = hit;
    _hasHandles = isTouch;
    _hasToolbar = isTouch;
    _menuPosition = null;
    // Fingers are less exact. The distance is in points of the page.
    final reach = switch (isTouch) {
      true => 12.0,
      false => 2.0,
    };
    final slack = reach / (_viewport.layout.scale(page) * _viewport.zoom);
    _isHeld = isTouch;
    final found = selection.selectWord(page, at.dx, at.dy, slack);
    _work = found;
    final hasWord = await found;
    if (!_isDisposed) notifyListeners();
    return hasWord;
  }

  /// Starts a selection at [position], for a mouse.
  void begin(Offset position) {
    _hasHandles = false;
    _hasToolbar = false;
    _isDragging = true;
    _last = position;
    final (page, at) = _viewport.closest(position);
    _isHeld = true;
    _work = selection.startAt(page, at.dx, at.dy);
    notifyListeners();
  }

  /// Takes hold of one end of the selection.
  void grab({required bool isStart}) {
    selection.holdEnd(isStart: isStart);
    resume();
  }

  /// Goes on with the selection there is.
  void resume() {
    _isDragging = true;
    _isHeld = true;
    notifyListeners();
  }

  void dragTo(Offset position) {
    if (!_isDragging) return;
    _last = position;
    _extend();
    if (_pull() != 0 && !_motion.isActive) _scroll();
  }

  /// Extends the selection to [position] at once.
  void extendTo(Offset position) {
    _last = position;
    _extend();
  }

  void end() {
    if (_isHeld) unawaited(_finish());
    _isHeld = false;
    if (!_isDragging) return;
    _isDragging = false;
    if (_motion.isActive) {
      _motion.halt();
      _viewport.isMoving = false;
    }
    _hasToolbar = _hasHandles;
    notifyListeners();
  }

  /// Tells that the selection is finished, once the text under the finger was
  /// found, which a quick touch does not wait for.
  Future<void> _finish() async {
    await _work;
    if (!_isDisposed && !selection.isEmpty) onEnded?.call();
  }

  /// Shows the toolbar at [position], for a selection made with a mouse.
  void showMenu(Offset position) {
    _menuPosition = position;
    _hasToolbar = true;
    notifyListeners();
  }

  void hideToolbar() {
    if (!_hasToolbar) return;
    _hasToolbar = false;
    notifyListeners();
  }

  void clear() {
    _isDragging = false;
    _hasHandles = false;
    _hasToolbar = false;
    selection.clear();
    notifyListeners();
  }

  Future<void> copy() async {
    final text = await selection.read();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
  }

  void _extend() {
    final (page, at) = _viewport.closest(_last);
    selection.extendTo(page, at.dx, at.dy);
  }

  void _selectionChanged() {
    // The text of a page under the pointer may have come in.
    if (_isDragging) _extend();
  }

  static const double _edge = 36;

  /// How far the pointer is into the edge that scrolls the view.
  double _pull() {
    // Such a view would have to turn the page.
    if (_viewport.isPaged) return 0;
    final (at, length) = switch (_viewport.layout.isSideways) {
      true => (_last.dx, _viewport.view.width),
      false => (_last.dy, _viewport.view.height),
    };
    if (at < _edge) return at - _edge;
    if (at > length - _edge) return at - length + _edge;
    return 0;
  }

  void _scroll() {
    var before = 0.0;
    unawaited(
      _motion.run((time) {
        final pull = _pull();
        if (!_isDragging || pull == 0) return false;
        final step = pull.clamp(-120.0, 120.0) * 12 * (time - before);
        before = time;
        final by = switch (_viewport.layout.isSideways) {
          true => Offset(step, 0),
          false => Offset(0, step),
        };
        _viewport.moveTo(_viewport.offset + by);
        _extend();
        return true;
      }),
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    selection.removeListener(_selectionChanged);
    super.dispose();
  }
}
