import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// The form callbacks a form-associated custom element is owed.
enum FormCallback { associated, disabled }

/// Follows the form owner and the disabled state of the form-associated
/// custom elements, and reports each change once the tree has settled, as
/// `formAssociatedCallback` and `formDisabledCallback` need.
final class CustomFormCallbacks {
  CustomFormCallbacks(this.arena, this.enqueue);

  final DocumentArena arena;

  /// Queues a callback for [node]: the form or `noNode` for
  /// [FormCallback.associated], the new state for [FormCallback.disabled].
  final void Function(int node, FormCallback kind, Object value) enqueue;

  late final FormControls _forms = FormControls(arena);
  late final int _formAtom = arena.atoms.intern('form');

  /// The owner and disabled state each tracked element was last told about.
  final Map<int, (int, bool)> _seen = {};
  var _dirty = false;

  /// Whether the tree changed in a way that may move an element to another
  /// form or disable it.
  bool get isDirty => _dirty && arena.internals.hasFormAssociated;

  /// Starts following [node], which is new: nothing to report.
  void track(int node) => _seen[node] = (DocumentArena.noNode, false);

  /// Starts following an upgraded [node] and reports what it already has: its
  /// form and its disabled state.
  void upgraded(int node) {
    _seen[node] = (DocumentArena.noNode, false);
    _report(node);
  }

  /// Notes a tree or attribute change that [kind] and [name] describe.
  void changed(int kind, int name) {
    if (_seen.isEmpty) return;
    switch (kind) {
      case DocumentArena.mutationAttribute:
        if (name == _formAtom ||
            name == Atoms.idAttr ||
            name == Atoms.disabled) {
          _dirty = true;
        }
      case DocumentArena.mutationChildAdded ||
          DocumentArena.mutationChildRemoved:
        _dirty = true;
    }
  }

  /// Reports every owner and disabled change since the last call.
  void sync() {
    if (!_dirty) return;
    _dirty = false;
    for (final node in _seen.keys.toList()) {
      _report(node);
    }
  }

  void _report(int node) {
    final (owner, wasDisabled) = switch (_seen[node]) {
      final seen? => seen,
      null => (DocumentArena.noNode, false),
    };
    final now = _forms.formOwner(node);
    final disabled = _forms.isDisabled(node);
    _seen[node] = (now, disabled);
    if (now != owner) enqueue(node, FormCallback.associated, now);
    if (disabled != wasDisabled) enqueue(node, FormCallback.disabled, disabled);
  }

  /// The form that last owned [node], as the callbacks saw it.
  int ownerOf(int node) => switch (_seen[node]) {
    (final owner, _) => owner,
    null => DocumentArena.noNode,
  };

  void clear() {
    _seen.clear();
    _dirty = false;
  }
}
