import 'dart:async';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/widgets/dom_keys.dart';
import 'package:fluffy_render/src/widgets/field_commands.dart';
import 'package:fluffy_render/src/widgets/page_clipboard.dart';
import 'package:fluffy_render/src/widgets/page_text_input.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Turns key events into what a browser does with them: the page sees each
/// one first as `keydown` and `keyup` with the DOM's key, code and
/// modifiers; then a focused text field edits with the platform's keys, Tab
/// moves focus, Enter and Space press, and the rest scrolls the page or
/// goes back to the host for its shortcuts.
final class PageKeyboard {
  PageKeyboard({
    required this.interaction,
    required this.textInput,
    required this.scrollKey,
    this.copyPage,
    this.copyPageHtml,
    this.selectAllPage,
    PageClipboard Function()? clipboard,
  }) : clipboard = clipboard ?? _plainText;

  static PageClipboard _plainText() => const PlainTextClipboard();

  /// The clipboard copies go to.
  final PageClipboard Function() clipboard;

  final InteractionController Function() interaction;
  final PageTextInput textInput;

  /// Scrolls for a key the page did not use; returns whether it did.
  final bool Function(LogicalKeyboardKey key, int modifiers) scrollKey;

  /// The page's selected text for a copy outside a field, or `null`.
  final String? Function()? copyPage;

  /// The page's selection as an HTML fragment, for a clipboard that keeps
  /// `text/html` beside the text.
  final String Function()? copyPageHtml;

  /// Selects the whole page, as Cmd or Ctrl+A outside a field does.
  final void Function()? selectAllPage;

  TargetPlatform get _platform => defaultTargetPlatform;

  bool get _isMac =>
      _platform == TargetPlatform.macOS || _platform == TargetPlatform.iOS;

  static final Set<LogicalKeyboardKey> _functionKeys = {
    LogicalKeyboardKey.f1,
    LogicalKeyboardKey.f2,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f4,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f8,
    LogicalKeyboardKey.f9,
    LogicalKeyboardKey.f10,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.f12,
  };

  /// Keys a browser keeps for its tabs and windows and never shows a page.
  static final Set<LogicalKeyboardKey> _hostKeys = {
    LogicalKeyboardKey.keyT,
    LogicalKeyboardKey.keyW,
    LogicalKeyboardKey.keyN,
    LogicalKeyboardKey.keyQ,
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.pageUp,
    LogicalKeyboardKey.pageDown,
  };

  /// Keys whose macOS key bindings move or delete with Cmd held.
  static final Set<LogicalKeyboardKey> _macEditingKeys = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.delete,
  };

  KeyEventResult handle(KeyEvent event) {
    final page = interaction();
    final key = DomKeys.keyOf(event);
    final code = DomKeys.codeOf(event.physicalKey);
    final modifiers = DomKeys.modifiers();
    final command = modifiers & (DomEvent.ctrlKey | DomEvent.metaKey) != 0;
    final forHost = command && _hostKeys.contains(event.logicalKey);
    // A key that reaches the page while one of its script tasks is stopped
    // waits for the task, then goes through here in order with the rest.
    if (!forHost && page.holdsInput(() => handle(event))) {
      return switch (event) {
        KeyUpEvent() => KeyEventResult.ignored,
        _ => KeyEventResult.handled,
      };
    }
    if (event is KeyUpEvent) {
      page.dispatchKeyUp(key, code: code, modifiers: modifiers);
      return KeyEventResult.ignored;
    }
    final repeat = event is KeyRepeatEvent;
    final editor = page.activeEditor;
    // While an input method composes, every key is its own.
    if (editor.isComposing) {
      page.dispatchKeyDown(
        'Process',
        code: code,
        modifiers: modifiers,
        repeat: repeat,
      );
      return KeyEventResult.skipRemainingHandlers;
    }
    if (forHost) return KeyEventResult.ignored;
    final prevented = page.dispatchKeyDown(
      key,
      code: code,
      modifiers: modifiers,
      repeat: repeat,
      character: event.character,
    );
    if (prevented) return KeyEventResult.handled;
    final result = switch (editor.isEditing) {
      true => _fieldKey(page, event, key, modifiers),
      false => _pageKey(page, event, key, modifiers),
    };
    textInput.sync(page.activeEditor);
    return result;
  }

  KeyEventResult _fieldKey(
    InteractionController page,
    KeyEvent event,
    String key,
    int modifiers,
  ) {
    final command = FieldCommand.forKey(event.logicalKey, modifiers, _platform);
    if (command != null) {
      run(command);
      return KeyEventResult.handled;
    }
    final plain = modifiers & ~DomEvent.shiftKey == 0;
    final defaultKey = key == 'Tab' || key == 'Enter';
    if (defaultKey && plain && page.keyDefault(key, modifiers: modifiers)) {
      return KeyEventResult.handled;
    }
    if (_functionKeys.contains(event.logicalKey) || key == 'Escape') {
      return KeyEventResult.ignored;
    }
    final control = modifiers & DomEvent.ctrlKey != 0;
    final alt = modifiers & DomEvent.altKey != 0;
    final meta = modifiers & DomEvent.metaKey != 0;
    if (_isMac) {
      final bindsWithCommand = _macEditingKeys.contains(event.logicalKey);
      if (meta && !bindsWithCommand) return KeyEventResult.ignored;
      return KeyEventResult.skipRemainingHandlers;
    }
    // AltGr arrives as Ctrl and Alt together with a typed character.
    final isAltGr = control && alt && event.character != null;
    if ((control || alt || meta) && !isAltGr) return KeyEventResult.ignored;
    if (!textInput.isAttached) {
      final character = event.character;
      final printable =
          character != null &&
          character.isNotEmpty &&
          character.codeUnitAt(0) >= 0x20;
      if (printable) {
        page.activeEditor.insert(character);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.skipRemainingHandlers;
  }

  KeyEventResult _pageKey(
    InteractionController page,
    KeyEvent event,
    String key,
    int modifiers,
  ) {
    final control = modifiers & DomEvent.ctrlKey != 0;
    final meta = modifiers & DomEvent.metaKey != 0;
    final command = switch (_isMac) {
      true => meta && !control,
      false => control && !meta,
    };
    if (command && event.logicalKey == LogicalKeyboardKey.keyC) {
      final text = copyPage?.call();
      if (text == null || text.isEmpty) return KeyEventResult.ignored;
      copy();
      return KeyEventResult.handled;
    }
    if (command && event.logicalKey == LogicalKeyboardKey.keyA) {
      final select = selectAllPage;
      if (select == null) return KeyEventResult.ignored;
      select();
      return KeyEventResult.handled;
    }
    final plain = modifiers & ~DomEvent.shiftKey == 0;
    if (plain && page.keyDefault(key, modifiers: modifiers)) {
      return KeyEventResult.handled;
    }
    if (_functionKeys.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (scrollKey(event.logicalKey, modifiers)) return KeyEventResult.handled;
    // The page took a plain key, as a browser does; letting it go on would
    // have macOS sound its alert for each one. Chords, Escape and Tab out of
    // the page still reach the host.
    final chord =
        modifiers & (DomEvent.ctrlKey | DomEvent.metaKey | DomEvent.altKey) !=
        0;
    final forHost = chord || key == 'Escape' || key == 'Tab';
    return switch (forHost) {
      true => KeyEventResult.ignored,
      false => KeyEventResult.handled,
    };
  }

  /// Copies the field's selection, or the page's outside a field.
  void copy() {
    final page = interaction();
    if (page.activeEditor.isEditing) {
      run(const CopyCommand());
      return;
    }
    final text = copyPage?.call();
    if (text == null || text.isEmpty) return;
    if (page.dispatchClipboardEvent('copy')) return;
    final target = clipboard();
    final html = switch (target.acceptsHtml) {
      true => copyPageHtml?.call(),
      false => null,
    };
    unawaited(target.write(text, html: html));
  }

  /// Cuts the field's selection; outside a field there is nothing to cut.
  void cut() {
    if (interaction().activeEditor.isEditing) run(const CutCommand());
  }

  /// Pastes into the focused field.
  void paste() {
    if (interaction().activeEditor.isEditing) run(const PasteCommand());
  }

  /// Selects the whole field, or the whole page outside a field.
  void selectAll() {
    if (interaction().activeEditor.isEditing) {
      run(const SelectAllCommand());
      return;
    }
    selectAllPage?.call();
  }

  void undo() {
    if (interaction().activeEditor.isEditing) run(const UndoCommand());
  }

  void redo() {
    if (interaction().activeEditor.isEditing) run(const RedoCommand());
  }

  /// Runs a macOS key binding selector on the focused field.
  void selector(String name) {
    final command = FieldCommand.forSelector(name);
    if (command == null) return;
    run(command);
    textInput.sync(interaction().activeEditor);
  }

  /// Does [command] in the focused field.
  void run(FieldCommand command) {
    final page = interaction();
    final editor = page.activeEditor;
    switch (command) {
      case MoveCommand(:final unit, :final forward, :final extend):
        editor.move(unit, forward: forward, extend: extend);
      case VerticalCommand(:final down) when editor.isNumber:
        editor.step(up: !down);
      case VerticalCommand(:final down, :final extend):
        editor.moveVertically(down: down, extend: extend);
      case DeleteCommand(:final unit, :final forward):
        editor.delete(unit, forward: forward);
      case SelectAllCommand():
        editor.selectAll();
      case CopyCommand():
        final text = editor.selectedText;
        if (text.isEmpty || page.dispatchClipboardEvent('copy')) return;
        unawaited(clipboard().write(text));
      case CutCommand():
        if (editor.selectedText.isEmpty) return;
        if (page.dispatchClipboardEvent('cut')) return;
        final text = editor.cut();
        if (text != null) unawaited(clipboard().write(text));
      case PasteCommand():
        if (page.dispatchClipboardEvent('paste')) return;
        unawaited(_paste(editor));
      case UndoCommand():
        editor.undo();
      case RedoCommand():
        editor.redo();
      case KeyCommand(:final key, :final shift):
        page.keyDefault(
          key,
          modifiers: switch (shift) {
            true => DomEvent.shiftKey,
            false => 0,
          },
        );
    }
  }

  Future<void> _paste(PageEditor editor) async {
    final field = editor.node;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || editor.node != field) return;
    editor.paste(text);
    textInput.sync(editor);
  }
}
