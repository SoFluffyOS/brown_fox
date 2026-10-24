import 'package:fluffy_render/src/interaction/editing/editing_value.dart';
import 'package:fluffy_render/src/interaction/editing/text_unit.dart';

/// What the keyboard and the platform's text input edit: a focused text
/// field, or an element with `contenteditable`.
abstract interface class PageEditor {
  /// The field or editing host, or `-1` when nothing is being edited.
  int get node;

  bool get isEditing;

  /// Whether Enter breaks the line instead of submitting.
  bool get isMultiline;

  bool get isObscured;

  bool get isReadOnly;

  bool get isNumber;

  bool get isComposing;

  /// Whether the selection is only a caret.
  bool get hasCaretOnly;

  /// The text, selection and composition as the platform keeps them.
  EditingValue get editingValue;

  /// Takes an edit the platform made; returns whether the editor now holds
  /// [next].
  bool applyPlatformValue(EditingValue next);

  void move(TextUnit unit, {required bool forward, bool extend = false});

  void moveVertically({required bool down, bool extend = false});

  void delete(TextUnit unit, {required bool forward});

  void insert(String text, {String inputType = 'insertText'});

  void selectAll();

  String get selectedText;

  /// Takes the selection out and returns it, or `null` when nothing was
  /// cut.
  String? cut();

  void paste(String text);

  void step({required bool up});

  bool undo();

  bool redo();
}
