import 'dart:async';

import 'package:fluffy_pdf/src/view/selection_driver.dart';
import 'package:fluffy_pdf/src/view/view_motion.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Scrolls, selects and copies with keys. Returns whether [event] did
/// anything, so that others can use it if not.
bool handleViewKey(
  KeyEvent event, {
  required PdfViewport viewport,
  required ViewMotion motion,
  required SelectionDriver driver,
  required bool isSelectable,
  required bool isScrollable,
}) {
  if (event is KeyUpEvent) return false;
  final keys = HardwareKeyboard.instance;
  final key = event.logicalKey;
  final isApple = switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => true,
    _ => false,
  };
  final hasCommand = switch (isApple) {
    true => keys.isMetaPressed,
    false => keys.isControlPressed,
  };
  if (hasCommand) {
    if (!isSelectable) return false;
    if (key == LogicalKeyboardKey.keyA) {
      unawaited(driver.selection.selectAll());
      return true;
    }
    if (key != LogicalKeyboardKey.keyC || driver.selection.isEmpty) {
      return false;
    }
    unawaited(driver.copy());
    return true;
  }
  if (key == LogicalKeyboardKey.escape) {
    if (driver.selection.isEmpty) return false;
    driver.clear();
    return true;
  }
  if (!isScrollable) return false;
  final layout = viewport.layout;
  final forward = switch (layout.isSideways &&
      layout.arrangement.isRightToLeft) {
    true => -1.0,
    false => 1.0,
  };
  Offset along(double distance) => switch (layout.isSideways) {
    true => Offset(distance * forward, 0),
    false => Offset(0, distance),
  };

  /// Turns the page, or shows more of this one if it is zoomed.
  bool turn(int step) {
    final extent = switch (layout.isSideways) {
      true => viewport.view.width,
      false => viewport.view.height,
    };
    motion.halt();
    viewport.isMoving = false;
    if (viewport.moveWithinRow(viewport.offset + along(extent * 0.9 * step))) {
      return true;
    }
    motion.turnPage(step);
    return true;
  }

  final isBack = keys.isShiftPressed;
  if (viewport.isPaged) {
    final toRight = forward.toInt();
    final step = switch (key) {
      LogicalKeyboardKey.arrowRight => toRight,
      LogicalKeyboardKey.arrowLeft => -toRight,
      LogicalKeyboardKey.space when isBack => -1,
      LogicalKeyboardKey.arrowDown ||
      LogicalKeyboardKey.pageDown ||
      LogicalKeyboardKey.space => 1,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.pageUp => -1,
      _ => 0,
    };
    if (step != 0) return turn(step);
  }
  const line = 60.0;
  final screen = switch (layout.isSideways) {
    true => viewport.view.width * 0.9,
    false => viewport.view.height * 0.9,
  };
  final offset = viewport.offset;
  final target = switch (key) {
    LogicalKeyboardKey.arrowDown => offset + const Offset(0, line),
    LogicalKeyboardKey.arrowUp => offset - const Offset(0, line),
    LogicalKeyboardKey.arrowRight => offset + const Offset(line, 0),
    LogicalKeyboardKey.arrowLeft => offset - const Offset(line, 0),
    LogicalKeyboardKey.space when isBack => offset - along(screen),
    LogicalKeyboardKey.space ||
    LogicalKeyboardKey.pageDown => offset + along(screen),
    LogicalKeyboardKey.pageUp => offset - along(screen),
    LogicalKeyboardKey.home => viewport.offsetOf(0, y: 0),
    LogicalKeyboardKey.end => switch (layout.isSideways || viewport.isPaged) {
      true => viewport.offsetOf(layout.count - 1),
      false => Offset(offset.dx, viewport.maxOffset.dy),
    },
    _ => null,
  };
  if (target == null) return false;
  motion.halt();
  viewport.isMoving = false;
  return viewport.moveTo(target);
}
