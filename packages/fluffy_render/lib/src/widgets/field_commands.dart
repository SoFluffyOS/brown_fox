import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:flutter/services.dart';

/// Something a key does in a focused text field.
sealed class FieldCommand {
  const FieldCommand();

  /// The command a key press means on [platform], or `null` when the key
  /// is not an editing key there. On macOS only the Cmd chords are; the
  /// rest reach the field as the selectors the system's key bindings send
  /// (see [forSelector]), so custom and Emacs bindings work as in other
  /// apps.
  static FieldCommand? forKey(
    LogicalKeyboardKey key,
    int modifiers,
    TargetPlatform platform,
  ) {
    final shift = modifiers & DomEvent.shiftKey != 0;
    final control = modifiers & DomEvent.ctrlKey != 0;
    final alt = modifiers & DomEvent.altKey != 0;
    final meta = modifiers & DomEvent.metaKey != 0;
    final isMac =
        platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
    final command = switch (isMac) {
      true => meta && !control && !alt,
      false => control && !meta && !alt,
    };
    if (command) {
      final chord = _chord(key, shift: shift, isMac: isMac);
      if (chord != null || isMac) return chord;
    }
    if (isMac || alt || meta) return null;
    final word = switch (platform) {
      TargetPlatform.windows => TextUnit.windowsWord,
      _ => TextUnit.word,
    };
    final byWord = switch (control) {
      true => word,
      false => TextUnit.character,
    };
    final toEdge = switch (control) {
      true => TextUnit.document,
      false => TextUnit.line,
    };
    if (key == LogicalKeyboardKey.arrowLeft) {
      return MoveCommand(byWord, forward: false, extend: shift);
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      return MoveCommand(byWord, forward: true, extend: shift);
    }
    if (key == LogicalKeyboardKey.arrowUp && !control) {
      return VerticalCommand(down: false, extend: shift);
    }
    if (key == LogicalKeyboardKey.arrowDown && !control) {
      return VerticalCommand(down: true, extend: shift);
    }
    if (key == LogicalKeyboardKey.home) {
      return MoveCommand(toEdge, forward: false, extend: shift);
    }
    if (key == LogicalKeyboardKey.end) {
      return MoveCommand(toEdge, forward: true, extend: shift);
    }
    if (key == LogicalKeyboardKey.backspace) {
      return DeleteCommand(byWord, forward: false);
    }
    if (key == LogicalKeyboardKey.delete && shift && !control) {
      return const CutCommand();
    }
    if (key == LogicalKeyboardKey.delete) {
      return DeleteCommand(byWord, forward: true);
    }
    if (key == LogicalKeyboardKey.insert && shift && !control) {
      return const PasteCommand();
    }
    return null;
  }

  static FieldCommand? _chord(
    LogicalKeyboardKey key, {
    required bool shift,
    required bool isMac,
  }) {
    if (key == LogicalKeyboardKey.keyA && !shift) {
      return const SelectAllCommand();
    }
    if (key == LogicalKeyboardKey.keyC && !shift) return const CopyCommand();
    if (key == LogicalKeyboardKey.insert && !isMac) return const CopyCommand();
    if (key == LogicalKeyboardKey.keyX && !shift) return const CutCommand();
    if (key == LogicalKeyboardKey.keyV) return const PasteCommand();
    if (key == LogicalKeyboardKey.keyZ) {
      return switch (shift) {
        true => const RedoCommand(),
        false => const UndoCommand(),
      };
    }
    if (key == LogicalKeyboardKey.keyY && !isMac) return const RedoCommand();
    return null;
  }

  /// What a macOS key binding selector, such as `moveWordLeft:`, does.
  static FieldCommand? forSelector(String selector) => switch (selector) {
    'moveLeft:' || 'moveBackward:' => const MoveCommand(
      TextUnit.character,
      forward: false,
    ),
    'moveRight:' || 'moveForward:' => const MoveCommand(
      TextUnit.character,
      forward: true,
    ),
    'moveLeftAndModifySelection:' ||
    'moveBackwardAndModifySelection:' => const MoveCommand(
      TextUnit.character,
      forward: false,
      extend: true,
    ),
    'moveRightAndModifySelection:' ||
    'moveForwardAndModifySelection:' => const MoveCommand(
      TextUnit.character,
      forward: true,
      extend: true,
    ),
    'moveWordLeft:' || 'moveWordBackward:' => const MoveCommand(
      TextUnit.word,
      forward: false,
    ),
    'moveWordRight:' || 'moveWordForward:' => const MoveCommand(
      TextUnit.word,
      forward: true,
    ),
    'moveWordLeftAndModifySelection:' ||
    'moveWordBackwardAndModifySelection:' => const MoveCommand(
      TextUnit.word,
      forward: false,
      extend: true,
    ),
    'moveWordRightAndModifySelection:' ||
    'moveWordForwardAndModifySelection:' => const MoveCommand(
      TextUnit.word,
      forward: true,
      extend: true,
    ),
    'moveToBeginningOfLine:' ||
    'moveToLeftEndOfLine:' ||
    'moveToBeginningOfParagraph:' ||
    'moveParagraphBackward:' => const MoveCommand(
      TextUnit.line,
      forward: false,
    ),
    'moveToEndOfLine:' ||
    'moveToRightEndOfLine:' ||
    'moveToEndOfParagraph:' ||
    'moveParagraphForward:' => const MoveCommand(TextUnit.line, forward: true),
    'moveToBeginningOfLineAndModifySelection:' ||
    'moveToLeftEndOfLineAndModifySelection:' ||
    'moveToBeginningOfParagraphAndModifySelection:' ||
    'moveParagraphBackwardAndModifySelection:' => const MoveCommand(
      TextUnit.line,
      forward: false,
      extend: true,
    ),
    'moveToEndOfLineAndModifySelection:' ||
    'moveToRightEndOfLineAndModifySelection:' ||
    'moveToEndOfParagraphAndModifySelection:' ||
    'moveParagraphForwardAndModifySelection:' => const MoveCommand(
      TextUnit.line,
      forward: true,
      extend: true,
    ),
    'moveToBeginningOfDocument:' => const MoveCommand(
      TextUnit.document,
      forward: false,
    ),
    'moveToEndOfDocument:' => const MoveCommand(
      TextUnit.document,
      forward: true,
    ),
    'moveToBeginningOfDocumentAndModifySelection:' => const MoveCommand(
      TextUnit.document,
      forward: false,
      extend: true,
    ),
    'moveToEndOfDocumentAndModifySelection:' => const MoveCommand(
      TextUnit.document,
      forward: true,
      extend: true,
    ),
    'moveUp:' => const VerticalCommand(down: false),
    'moveDown:' => const VerticalCommand(down: true),
    'moveUpAndModifySelection:' => const VerticalCommand(
      down: false,
      extend: true,
    ),
    'moveDownAndModifySelection:' => const VerticalCommand(
      down: true,
      extend: true,
    ),
    'deleteBackward:' ||
    'deleteBackwardByDecomposingPreviousCharacter:' => const DeleteCommand(
      TextUnit.character,
      forward: false,
    ),
    'deleteForward:' => const DeleteCommand(
      TextUnit.character,
      forward: true,
    ),
    'deleteWordBackward:' => const DeleteCommand(
      TextUnit.word,
      forward: false,
    ),
    'deleteWordForward:' => const DeleteCommand(TextUnit.word, forward: true),
    'deleteToBeginningOfLine:' ||
    'deleteToBeginningOfParagraph:' => const DeleteCommand(
      TextUnit.line,
      forward: false,
    ),
    'deleteToEndOfLine:' || 'deleteToEndOfParagraph:' => const DeleteCommand(
      TextUnit.line,
      forward: true,
    ),
    'selectAll:' => const SelectAllCommand(),
    'insertNewline:' ||
    'insertLineBreak:' ||
    'insertParagraphSeparator:' => const KeyCommand('Enter'),
    'insertTab:' => const KeyCommand('Tab'),
    'insertBacktab:' => const KeyCommand('Tab', shift: true),
    _ => null,
  };
}

/// Moves the caret, or with [extend] the selection's moving end.
final class MoveCommand extends FieldCommand {
  const MoveCommand(this.unit, {required this.forward, this.extend = false});

  final TextUnit unit;
  final bool forward;
  final bool extend;
}

/// A line up or down; in a number field, a step.
final class VerticalCommand extends FieldCommand {
  const VerticalCommand({required this.down, this.extend = false});

  final bool down;
  final bool extend;
}

final class DeleteCommand extends FieldCommand {
  const DeleteCommand(this.unit, {required this.forward});

  final TextUnit unit;
  final bool forward;
}

final class SelectAllCommand extends FieldCommand {
  const SelectAllCommand();
}

final class CopyCommand extends FieldCommand {
  const CopyCommand();
}

final class CutCommand extends FieldCommand {
  const CutCommand();
}

final class PasteCommand extends FieldCommand {
  const PasteCommand();
}

final class UndoCommand extends FieldCommand {
  const UndoCommand();
}

final class RedoCommand extends FieldCommand {
  const RedoCommand();
}

/// The default action of a key, as Enter and Tab have, reached through a
/// macOS selector.
final class KeyCommand extends FieldCommand {
  const KeyCommand(this.key, {this.shift = false});

  final String key;
  final bool shift;
}
