import 'package:fluffy_core/src/events/pointer_data.dart';
import 'package:fluffy_core/src/events/touch_data.dart';

/// An event travelling through the tree: a pointer, keyboard or form event.
final class DomEvent {
  DomEvent(
    this.type,
    this.target, {
    this.clientX = 0,
    this.clientY = 0,
    this.button = 0,
    this.key = '',
    this.bubbles = true,
    this.code = '',
    this.modifiers = 0,
    this.repeat = false,
    this.isComposing = false,
    this.inputType = '',
    this.data,
    this.detail = 0,
    this.buttons = 0,
    this.cancelable = true,
    this.relatedTarget = -1,
    this.pointer,
    this.touches,
  }) : currentTarget = target;

  /// [modifiers] bits.
  static const int shiftKey = 1;
  static const int ctrlKey = 2;
  static const int altKey = 4;
  static const int metaKey = 8;

  /// The event name as an atom: `click`, `mouseover`, `keydown`, ...
  final int type;

  /// The node the event started at.
  final int target;

  /// The node whose listeners are running now.
  int currentTarget;

  final double clientX;
  final double clientY;
  final int button;
  final String key;
  final bool bubbles;

  /// The physical key of a keyboard event, such as `KeyA` or `ArrowLeft`;
  /// empty to derive it from [key].
  final String code;

  /// The modifier keys held, as [shiftKey], [ctrlKey], [altKey] and
  /// [metaKey] bits.
  final int modifiers;

  /// Whether a keyboard event comes from a key held down.
  final bool repeat;

  /// Whether a keyboard or input event happens during an IME composition.
  final bool isComposing;

  /// What an `input` or `beforeinput` event does, such as `insertText` or
  /// `deleteContentBackward`.
  final String inputType;

  /// The text an input or composition event inserts, or `null`.
  final String? data;

  /// The click count of a mouse event; `0` lets the engine pick its default.
  final int detail;

  /// The mouse buttons held during a mouse event, as the DOM's bit mask.
  final int buttons;

  /// Whether a listener can cancel the event's default action.
  final bool cancelable;

  /// The element a pointer or mouse boundary event comes from or goes to,
  /// or `-1` for none.
  final int relatedTarget;

  /// The pointer data of a pointer event, `null` for any other.
  final PointerData? pointer;

  /// The lists of a touch event, `null` for any other.
  final TouchLists? touches;

  bool get shift => modifiers & shiftKey != 0;
  bool get ctrl => modifiers & ctrlKey != 0;
  bool get alt => modifiers & altKey != 0;
  bool get meta => modifiers & metaKey != 0;

  /// Set by a listener to cancel the browser's default action.
  bool defaultPrevented = false;

  /// Set by a listener to stop the event reaching ancestors.
  bool propagationStopped = false;
}

/// Runs the listeners registered on a node. The script engine implements it.
abstract interface class EventHost {
  /// Calls every listener of [event]'s type on `event.currentTarget`.
  void invokeListeners(DomEvent event);

  /// Calls the listeners registered on `window` for [event]'s type, after
  /// the event bubbled through the document.
  void invokeWindowListeners(DomEvent event);
}

/// A host that walks the whole event path itself, capture phase included.
abstract interface class EventPathHost implements EventHost {
  /// Delivers [event] from its target through the capture, target and
  /// bubble phases, up to the window.
  void dispatchEvent(DomEvent event);
}
