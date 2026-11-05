import 'package:fluffy_core/src/arena/document_arena.dart';

/// The constraint flags `ElementInternals.setValidity` takes, as bits of
/// [InternalsState.validityFlags].
abstract final class ValidityFlag {
  static const int valueMissing = 1;
  static const int typeMismatch = 2;
  static const int patternMismatch = 4;
  static const int tooLong = 8;
  static const int tooShort = 16;
  static const int rangeUnderflow = 32;
  static const int rangeOverflow = 64;
  static const int stepMismatch = 128;
  static const int badInput = 256;
  static const int customError = 512;
}

/// What `attachInternals()` keeps for custom elements: whether the element
/// takes part in forms, its custom states, its validity and the value it
/// submits. Selectors, constraint validation and submission read it with the
/// rest of the form state.
final class InternalsState {
  InternalsState(this._arena);

  final DocumentArena _arena;

  final Set<int> _formAssociated = {};
  final Map<int, Set<String>> _states = {};
  final Map<int, int> _flags = {};
  final Map<int, String> _messages = {};
  final Map<int, Object> _values = {};

  /// Whether any custom element is form-associated.
  bool get hasFormAssociated => _formAssociated.isNotEmpty;

  /// The form-associated custom elements, in the order they were made.
  Iterable<int> get formAssociated => _formAssociated;

  /// Whether [node] is a form-associated custom element.
  bool isFormAssociated(int node) =>
      _formAssociated.isNotEmpty && _formAssociated.contains(node);

  void markFormAssociated(int node) => _formAssociated.add(node);

  /// The custom states of [node] in the order they were added, or `null`.
  Set<String>? statesOf(int node) => _states[node];

  /// Whether [node] has the custom state [name], which `:state()` asks.
  bool hasState(int node, String name) =>
      _states.isNotEmpty && (_states[node]?.contains(name) ?? false);

  /// The custom states of [node], created when it has none yet.
  Set<String> statesFor(int node) => _states[node] ??= <String>{};

  /// Restyles [node] after one of its states changed.
  void statesChanged(int node) => _arena.controls.touch(node);

  /// The `ValidityFlag` bits `setValidity` set on [node].
  int validityFlags(int node) => _flags[node] ?? 0;

  /// The message `setValidity` gave [node].
  String validityMessage(int node) => _messages[node] ?? '';

  /// Replaces the validity of [node]: no flags clear it.
  void setValidity(int node, int flags, String message) {
    final changed = validityFlags(node) != flags;
    if (flags == 0) {
      _flags.remove(node);
      _messages.remove(node);
    } else {
      _flags[node] = flags;
      _messages[node] = message;
    }
    if (changed) _arena.controls.touch(node);
  }

  /// The value [node] submits: a `String`, a list of name and value pairs
  /// (from a `FormData`), or `null` for none.
  Object? formValue(int node) => _values[node];

  void setFormValue(int node, Object? value) {
    switch (value) {
      case final Object present:
        _values[node] = present;
      case null:
        _values.remove(node);
    }
  }

  /// Forgets everything kept for [node].
  void forget(int node) {
    _formAssociated.remove(node);
    _states.remove(node);
    _flags.remove(node);
    _messages.remove(node);
    _values.remove(node);
  }

  /// Forgets what the nodes from [first] on kept, which
  /// [DocumentArena.truncate] dropped.
  void forgetFrom(int first) {
    bool dropped(int node) => node >= first;
    _formAssociated.removeWhere(dropped);
    _states.removeWhere((node, _) => dropped(node));
    _flags.removeWhere((node, _) => dropped(node));
    _messages.removeWhere((node, _) => dropped(node));
    _values.removeWhere((node, _) => dropped(node));
  }

  void clear() {
    _formAssociated.clear();
    _states.clear();
    _flags.clear();
    _messages.clear();
    _values.clear();
  }
}
