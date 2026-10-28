import 'package:fluffy_core/src/events/pointer_data.dart';

/// The pointers a page can see: which are down, and which element holds
/// each one's capture. Scripts set the capture and the host's input reads
/// it, so it sits beside the document rather than in either.
final class PointerRegistry {
  /// Whether any script listens for a pointer event. Never reset: a page
  /// that listens once is assumed to again, and one that never does pays
  /// nothing for its input.
  bool listened = false;

  /// Marks the page as listening when [type] is a pointer event.
  void noteListener(String type) {
    if (type.startsWith('touch')) touchListened = true;
    if (type == 'pointerrawupdate') rawListened = true;
    if (type.startsWith('pointer') || type.endsWith('pointercapture')) {
      listened = true;
    }
  }

  /// Whether every kind of listener has been seen, so nothing more is learnt
  /// from the next one.
  bool get listenedToAll => listened && touchListened && rawListened;

  /// Whether any script listens for a touch event.
  bool touchListened = false;

  /// Whether any script listens for `pointerrawupdate`, which a browser
  /// makes only for a page that asks.
  bool rawListened = false;

  /// Whether the page is a secure context, the only kind that is sent
  /// `pointerrawupdate`.
  bool Function() isSecure = _always;

  static bool _always() => true;

  /// Whether `pointerrawupdate` is worth making.
  bool get wantsRawUpdates => rawListened && isSecure();

  /// The mouse is a pointer from the start: scripts can ask for its capture
  /// before it moves.
  final Map<int, _Contact> _contacts = {1: _Contact(PointerKind.mouse)};

  /// The contact [id] now exists, held down or not.
  void activate(int id, PointerKind kind, {required bool down}) {
    final contact = _contacts.putIfAbsent(id, () => _Contact(kind));
    contact.down = down;
  }

  /// The touch or pen [id] left. The mouse never does.
  void deactivate(int id) {
    if (id == 1) return;
    if (_contacts.remove(id) case final contact? when contact.pending != -1) {
      _pending--;
    }
  }

  bool isActive(int id) => _contacts.containsKey(id);

  /// Whether the buttons or the finger of [id] are down.
  bool isDown(int id) => _contacts[id]?.down ?? false;

  /// Marks [id] as pressed or released.
  void setDown(int id, {required bool down}) {
    _contacts[id]?.down = down;
  }

  /// The capture [id] has now, or `noNode` (`-1`).
  int captureOf(int id) => _contacts[id]?.captured ?? -1;

  /// Whether any pointer has a capture pending or held, so the host can
  /// leave its hit tests alone when none does.
  bool get hasCapture => _pending > 0;

  var _pending = 0;

  void _hold(_Contact contact, int node) {
    final had = contact.pending != -1;
    contact.pending = node;
    final has = node != -1;
    if (had && !has) _pending--;
    if (!had && has) _pending++;
  }

  /// The capture [id] is about to have: what script asked for.
  int pendingOf(int id) => _contacts[id]?.pending ?? -1;

  /// `setPointerCapture`: returns `false` when [id] is not a pointer that
  /// exists. A pointer with nothing down ignores the request.
  bool requestCapture(int id, int node) {
    final contact = _contacts[id];
    if (contact == null) return false;
    if (contact.down) _hold(contact, node);
    return true;
  }

  /// `releasePointerCapture` by [node].
  void release(int id, int node) {
    final contact = _contacts[id];
    if (contact == null) return;
    if (contact.pending == node) _hold(contact, -1);
  }

  /// The element a touch is held to from the moment it lands.
  void captureImplicitly(int id, int node) {
    if (_contacts[id] case final contact?) _hold(contact, node);
  }

  /// Lets go of whatever [id] holds, as the end of a press does.
  void releaseAll(int id) {
    if (_contacts[id] case final contact?) _hold(contact, -1);
  }

  /// Makes the pending capture of [id] the current one and returns the
  /// elements that lost and gained it, `-1` for none, or `null` when
  /// nothing changed.
  ({int lost, int gained})? settle(int id) {
    final contact = _contacts[id];
    if (contact == null || contact.captured == contact.pending) return null;
    final lost = contact.captured;
    contact.captured = contact.pending;
    return (lost: lost, gained: contact.captured);
  }

  void clear() {
    _pending = 0;
    _contacts
      ..clear()
      ..[1] = _Contact(PointerKind.mouse);
  }
}

final class _Contact {
  _Contact(this.kind);

  final PointerKind kind;
  var down = false;
  var captured = -1;
  var pending = -1;
}
