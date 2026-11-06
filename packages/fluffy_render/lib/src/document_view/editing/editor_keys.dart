import 'package:fluffy_render/src/document_view/editing/edit_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What a key pressed in an editable document view does.
sealed class EditorKey {
  const EditorKey();

  /// The action of [event], or `null` for a key the view leaves to what is
  /// around it, or to the input method, which types characters. Without
  /// [commands], the keys of select all, copy, cut and paste are left too,
  /// for a host whose keymap names them.
  static EditorKey? of(KeyEvent event, {bool commands = true}) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return null;
    final keyboard = HardwareKeyboard.instance;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final shift = keyboard.isShiftPressed;
    final command = switch (mac) {
      true => keyboard.isMetaPressed,
      false => keyboard.isControlPressed,
    };
    final word = switch (mac) {
      true => keyboard.isAltPressed,
      false => keyboard.isControlPressed,
    };
    final line = mac && keyboard.isMetaPressed;
    final key = event.logicalKey;
    final horizontal = switch ((word, line)) {
      (_, true) => (CaretMove.lineStart, CaretMove.lineEnd),
      (true, _) => (CaretMove.wordBack, CaretMove.wordForward),
      _ => (CaretMove.characterBack, CaretMove.characterForward),
    };
    return switch (key) {
      LogicalKeyboardKey.arrowLeft => MoveKey(horizontal.$1, extend: shift),
      LogicalKeyboardKey.arrowRight => MoveKey(horizontal.$2, extend: shift),
      LogicalKeyboardKey.arrowUp => MoveKey(switch (line) {
        true => CaretMove.documentStart,
        false => CaretMove.lineUp,
      }, extend: shift),
      LogicalKeyboardKey.arrowDown => MoveKey(switch (line) {
        true => CaretMove.documentEnd,
        false => CaretMove.lineDown,
      }, extend: shift),
      LogicalKeyboardKey.home => MoveKey(switch (command) {
        true => CaretMove.documentStart,
        false => CaretMove.lineStart,
      }, extend: shift),
      LogicalKeyboardKey.end => MoveKey(switch (command) {
        true => CaretMove.documentEnd,
        false => CaretMove.lineEnd,
      }, extend: shift),
      LogicalKeyboardKey.backspace => DeleteKey(horizontal.$1),
      LogicalKeyboardKey.delete => DeleteKey(horizontal.$2),
      LogicalKeyboardKey.enter ||
      LogicalKeyboardKey.numpadEnter => switch (shift) {
        true => const BreakKey(),
        false => const SplitKey(),
      },
      LogicalKeyboardKey.tab => IndentKey(outdent: shift),
      LogicalKeyboardKey.keyA when command && commands => const SelectAllKey(),
      LogicalKeyboardKey.keyC when command && commands => const CopyKey(
        cut: false,
      ),
      LogicalKeyboardKey.keyX when command && commands => const CopyKey(
        cut: true,
      ),
      LogicalKeyboardKey.keyV when command && commands => const PasteKey(),
      _ => null,
    };
  }
}

/// What a host's keymap may bind for an editable document view: its own
/// keys for them are then the keymap's.
enum EditCommand {
  selectAll,
  copy,
  cut,
  paste;

  EditorKey get key => switch (this) {
    selectAll => const SelectAllKey(),
    copy => const CopyKey(cut: false),
    cut => const CopyKey(cut: true),
    paste => const PasteKey(),
  };
}

final class MoveKey extends EditorKey {
  const MoveKey(this.move, {required this.extend});

  final CaretMove move;
  final bool extend;
}

final class DeleteKey extends EditorKey {
  const DeleteKey(this.move);

  final CaretMove move;

  bool get backward => switch (move) {
    CaretMove.characterBack ||
    CaretMove.wordBack ||
    CaretMove.lineStart => true,
    _ => false,
  };
}

final class SplitKey extends EditorKey {
  const SplitKey();
}

final class BreakKey extends EditorKey {
  const BreakKey();
}

final class IndentKey extends EditorKey {
  const IndentKey({required this.outdent});

  final bool outdent;
}

final class SelectAllKey extends EditorKey {
  const SelectAllKey();
}

final class CopyKey extends EditorKey {
  const CopyKey({required this.cut});

  final bool cut;
}

final class PasteKey extends EditorKey {
  const PasteKey();
}
