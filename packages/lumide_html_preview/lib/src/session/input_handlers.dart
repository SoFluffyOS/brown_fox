import 'package:fluffy_core/fluffy_core.dart';

/// Inline handlers that only input runs: a page whose handlers are all
/// of these has nothing for a script engine to do until the user acts.
abstract final class InputHandlers {
  static const Set<String> _names = {
    'onclick',
    'ondblclick',
    'onauxclick',
    'oncontextmenu',
    'onmousedown',
    'onmouseup',
    'onmousemove',
    'onmouseover',
    'onmouseout',
    'onmouseenter',
    'onmouseleave',
    'onpointerdown',
    'onpointerup',
    'onpointermove',
    'onpointerover',
    'onpointerout',
    'onpointerenter',
    'onpointerleave',
    'onpointercancel',
    'onkeydown',
    'onkeyup',
    'onkeypress',
    'onfocus',
    'onblur',
    'onfocusin',
    'onfocusout',
    'onbeforeinput',
    'oninput',
    'onchange',
    'onsubmit',
    'onreset',
    'onwheel',
  };

  /// Whether the handler attribute [name] runs only for input.
  static bool waitsForInput(String name) => _names.contains(name);

  /// Whether [event] meets a handler attribute for its type on its target
  /// or an element above it.
  static bool reached(DocumentArena arena, DomEvent event) {
    final atoms = arena.atoms;
    final name = atoms.lookup('on${atoms.resolve(event.type)}');
    if (name < 0) return false;
    var cursor = event.target;
    while (cursor != DocumentArena.noNode) {
      if (arena.attribute(cursor, name) != null) return true;
      cursor = arena.eventParent(cursor);
    }
    return false;
  }
}
