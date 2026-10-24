import 'package:fluffy_core/fluffy_core.dart';
import 'package:flutter/services.dart';

/// The DOM's names for a Flutter key event: `KeyboardEvent.key`, `code`
/// and the modifier bits, as browsers report them.
abstract final class DomKeys {
  static final Map<LogicalKeyboardKey, String> _named = {
    LogicalKeyboardKey.backspace: 'Backspace',
    LogicalKeyboardKey.tab: 'Tab',
    LogicalKeyboardKey.enter: 'Enter',
    LogicalKeyboardKey.numpadEnter: 'Enter',
    LogicalKeyboardKey.escape: 'Escape',
    LogicalKeyboardKey.space: ' ',
    LogicalKeyboardKey.delete: 'Delete',
    LogicalKeyboardKey.insert: 'Insert',
    LogicalKeyboardKey.home: 'Home',
    LogicalKeyboardKey.end: 'End',
    LogicalKeyboardKey.pageUp: 'PageUp',
    LogicalKeyboardKey.pageDown: 'PageDown',
    LogicalKeyboardKey.arrowLeft: 'ArrowLeft',
    LogicalKeyboardKey.arrowRight: 'ArrowRight',
    LogicalKeyboardKey.arrowUp: 'ArrowUp',
    LogicalKeyboardKey.arrowDown: 'ArrowDown',
    LogicalKeyboardKey.shiftLeft: 'Shift',
    LogicalKeyboardKey.shiftRight: 'Shift',
    LogicalKeyboardKey.controlLeft: 'Control',
    LogicalKeyboardKey.controlRight: 'Control',
    LogicalKeyboardKey.altLeft: 'Alt',
    LogicalKeyboardKey.altRight: 'Alt',
    LogicalKeyboardKey.metaLeft: 'Meta',
    LogicalKeyboardKey.metaRight: 'Meta',
    LogicalKeyboardKey.capsLock: 'CapsLock',
    LogicalKeyboardKey.numLock: 'NumLock',
    LogicalKeyboardKey.contextMenu: 'ContextMenu',
    LogicalKeyboardKey.printScreen: 'PrintScreen',
    LogicalKeyboardKey.pause: 'Pause',
    LogicalKeyboardKey.f1: 'F1',
    LogicalKeyboardKey.f2: 'F2',
    LogicalKeyboardKey.f3: 'F3',
    LogicalKeyboardKey.f4: 'F4',
    LogicalKeyboardKey.f5: 'F5',
    LogicalKeyboardKey.f6: 'F6',
    LogicalKeyboardKey.f7: 'F7',
    LogicalKeyboardKey.f8: 'F8',
    LogicalKeyboardKey.f9: 'F9',
    LogicalKeyboardKey.f10: 'F10',
    LogicalKeyboardKey.f11: 'F11',
    LogicalKeyboardKey.f12: 'F12',
  };

  static const Map<int, String> _codes = {
    0x28: 'Enter',
    0x29: 'Escape',
    0x2a: 'Backspace',
    0x2b: 'Tab',
    0x2c: 'Space',
    0x2d: 'Minus',
    0x2e: 'Equal',
    0x2f: 'BracketLeft',
    0x30: 'BracketRight',
    0x31: 'Backslash',
    0x33: 'Semicolon',
    0x34: 'Quote',
    0x35: 'Backquote',
    0x36: 'Comma',
    0x37: 'Period',
    0x38: 'Slash',
    0x39: 'CapsLock',
    0x46: 'PrintScreen',
    0x48: 'Pause',
    0x49: 'Insert',
    0x4a: 'Home',
    0x4b: 'PageUp',
    0x4c: 'Delete',
    0x4d: 'End',
    0x4e: 'PageDown',
    0x4f: 'ArrowRight',
    0x50: 'ArrowLeft',
    0x51: 'ArrowDown',
    0x52: 'ArrowUp',
    0x53: 'NumLock',
    0x54: 'NumpadDivide',
    0x55: 'NumpadMultiply',
    0x56: 'NumpadSubtract',
    0x57: 'NumpadAdd',
    0x58: 'NumpadEnter',
    0x63: 'NumpadDecimal',
    0x64: 'IntlBackslash',
    0x65: 'ContextMenu',
    0x67: 'NumpadEqual',
    0xe0: 'ControlLeft',
    0xe1: 'ShiftLeft',
    0xe2: 'AltLeft',
    0xe3: 'MetaLeft',
    0xe4: 'ControlRight',
    0xe5: 'ShiftRight',
    0xe6: 'AltRight',
    0xe7: 'MetaRight',
  };

  /// `KeyboardEvent.key`: the character typed, or the key's name.
  static String keyOf(KeyEvent event) {
    if (_named[event.logicalKey] case final name?) return name;
    final character = event.character;
    final printable =
        character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20 &&
        character.codeUnitAt(0) != 0x7F;
    if (printable) return character;
    // A chord such as Ctrl+A types nothing, but the page still sees `a`.
    final label = event.logicalKey.keyLabel;
    if (label.length == 1) {
      return switch (HardwareKeyboard.instance.isShiftPressed) {
        true => label.toUpperCase(),
        false => label.toLowerCase(),
      };
    }
    return switch (label.isEmpty) {
      true => 'Unidentified',
      false => label.replaceAll(' ', ''),
    };
  }

  /// `KeyboardEvent.code`: the physical key, whatever the layout.
  static String codeOf(PhysicalKeyboardKey key) {
    final usage = key.usbHidUsage;
    if (usage >> 16 != 0x0007) return '';
    final id = usage & 0xFFFF;
    if (id >= 0x04 && id <= 0x1d) {
      return 'Key${String.fromCharCode(0x41 + id - 0x04)}';
    }
    if (id >= 0x1e && id <= 0x27) return 'Digit${(id - 0x1e + 1) % 10}';
    if (id >= 0x3a && id <= 0x45) return 'F${id - 0x3a + 1}';
    if (id >= 0x59 && id <= 0x62) return 'Numpad${(id - 0x59 + 1) % 10}';
    return _codes[id] ?? '';
  }

  /// The modifier keys held now, as [DomEvent.modifiers] bits.
  static int modifiers() {
    final keyboard = HardwareKeyboard.instance;
    var bits = 0;
    if (keyboard.isShiftPressed) bits |= DomEvent.shiftKey;
    if (keyboard.isControlPressed) bits |= DomEvent.ctrlKey;
    if (keyboard.isAltPressed) bits |= DomEvent.altKey;
    if (keyboard.isMetaPressed) bits |= DomEvent.metaKey;
    return bits;
  }
}
