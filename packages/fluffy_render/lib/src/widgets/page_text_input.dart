import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:flutter/services.dart';

/// Connects the focused text field of a page to the platform's text input,
/// so typing comes through the input method: accents from dead keys and
/// press-and-hold, composition for Chinese, Japanese and Korean, the emoji
/// picker and dictation all arrive as edits of the field.
///
/// The field's own state is the truth: every change the page makes is sent
/// to the platform, and every change the platform makes goes through the
/// field's editor, which may refuse it.
final class PageTextInput with TextInputClient {
  PageTextInput({required this.onSelector, required this.geometry});

  /// Called with a macOS key binding selector, such as `moveWordLeft:`.
  final void Function(String selector) onSelector;

  /// Where the field and its caret are on screen, for the platform to put
  /// its candidate window and accent menu next to the caret: the size of
  /// the field, its transform to the view, and the caret within it.
  final (Size, Matrix4, Rect)? Function() geometry;

  TextInputConnection? _connection;
  TextFieldEditor? _editor;
  TextEditingValue? _sent;
  (Size, Matrix4, Rect)? _sentGeometry;
  var _configuration = const TextInputConfiguration();

  /// Whether a field is connected to the platform now.
  bool get isAttached => _connection?.attached ?? false;

  /// Connects [editor]'s field, or keeps the connection when it is the
  /// same kind of field; disconnects when the editor is idle.
  void sync(TextFieldEditor editor) {
    if (!editor.isEditing) {
      close();
      return;
    }
    _editor = editor;
    final configuration = _configurationFor(editor);
    final reconnect =
        !isAttached ||
        configuration.inputType != _configuration.inputType ||
        configuration.obscureText != _configuration.obscureText;
    if (reconnect) {
      _connection?.close();
      _configuration = configuration;
      _sent = null;
      _sentGeometry = null;
      _connection = TextInput.attach(this, configuration)..show();
    }
    _push();
  }

  void close() {
    _connection?.close();
    _connection = null;
    _editor = null;
    _sent = null;
    _sentGeometry = null;
  }

  TextInputConfiguration _configurationFor(TextFieldEditor editor) {
    final multiline = editor.isMultiline;
    return TextInputConfiguration(
      inputType: switch (multiline) {
        true => TextInputType.multiline,
        false => TextInputType.text,
      },
      obscureText: editor.isObscured,
      autocorrect: false,
      enableSuggestions: !editor.isObscured,
      inputAction: switch (multiline) {
        true => TextInputAction.newline,
        false => TextInputAction.done,
      },
      readOnly: editor.isReadOnly,
    );
  }

  /// Tells the platform the field's state and where it is, when either
  /// changed since it last heard.
  void _push() {
    final connection = _connection;
    final editor = _editor;
    if (connection == null || editor == null) return;
    final value = _toFlutter(editor.editingValue);
    if (value != _sent) {
      _sent = value;
      connection.setEditingState(value);
    }
    final placed = geometry();
    if (placed == null || placed == _sentGeometry) return;
    _sentGeometry = placed;
    final (size, transform, caret) = placed;
    connection
      ..setEditableSizeAndTransform(size, transform)
      ..setCaretRect(caret)
      ..setComposingRect(caret);
  }

  static TextEditingValue _toFlutter(EditingValue value) => TextEditingValue(
    text: value.text,
    selection: TextSelection(
      baseOffset: value.selectionBase,
      extentOffset: value.selectionExtent,
    ),
    composing: switch (value.composingStart >= 0) {
      true => TextRange(start: value.composingStart, end: value.composingEnd),
      false => TextRange.empty,
    },
  );

  @override
  TextEditingValue? get currentTextEditingValue => switch (_editor) {
    final editor? => _toFlutter(editor.editingValue),
    null => null,
  };

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    final editor = _editor;
    if (editor == null || !editor.isEditing) return;
    _sent = value;
    final selection = value.selection;
    final valid = selection.isValid;
    final composing = value.composing;
    editor.applyPlatformValue(
      EditingValue(
        value.text,
        switch (valid) {
          true => selection.baseOffset,
          false => value.text.length,
        },
        switch (valid) {
          true => selection.extentOffset,
          false => value.text.length,
        },
        composingStart: switch (composing.isValid && !composing.isCollapsed) {
          true => composing.start,
          false => -1,
        },
        composingEnd: switch (composing.isValid && !composing.isCollapsed) {
          true => composing.end,
          false => -1,
        },
      ),
    );
    // A refused or filtered change leaves the field apart from what the
    // platform thinks it holds.
    _push();
  }

  @override
  void performSelector(String selectorName) => onSelector(selectorName);

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _connection = null;
    _sent = null;
  }

  /// Sends the field's state again after the page changed it.
  void refresh() {
    if (_editor?.isEditing ?? false) _push();
  }
}
