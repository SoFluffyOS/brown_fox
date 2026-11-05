import 'package:fluffy_core/src/arena/document_arena.dart';
import 'package:fluffy_core/src/arena/text_control_selection.dart';
import 'package:fluffy_core/src/atoms/atoms.dart';
import 'package:fluffy_core/src/flags/flags.dart';

/// What form controls hold apart from their attributes.
///
/// A control reads its `value` attribute (a textarea its text), its
/// `checked` attribute and an option its `selected` attribute until script
/// or the user changes the live value, checkedness or selectedness. From then
/// on the live state stands on its own, as the dirty flags of HTML say, and
/// the attributes are only the defaults that a form reset restores.
final class ControlState {
  ControlState(this._arena);

  final DocumentArena _arena;

  final Map<int, String> _values = {};
  final Map<int, bool> _checkedness = {};
  final Map<int, bool> _selectedness = {};
  final Set<int> _indeterminate = {};
  final Map<int, String> _customValidity = {};
  final Set<int> _interacted = {};
  final Map<int, TextControlSelection> _selections = {};

  late final int _selectedAtom = _arena.atoms.intern('selected');

  /// Whether a change of state must restyle the forms and fieldsets around
  /// a control, whose `:valid` and `:invalid` follow it. The style engine
  /// sets it from the sheets in use.
  bool restylesAncestors = false;

  /// The `select` whose choices are showing, or `-1`: what `:open` asks of
  /// a select.
  int openPicker = -1;

  /// The live value of a text-like control.
  String value(int node) {
    if (_values[node] case final live?) return live;
    if (_arena.tagAtom[node] == Atoms.textarea) {
      return _arena.textContent(node).replaceAll('\r\n', '\n');
    }
    return _arena.attribute(node, Atoms.valueAttr) ?? '';
  }

  /// Whether the value was set apart from the default.
  bool hasDirtyValue(int node) => _values.containsKey(node);

  void setValue(int node, String value) {
    if (_values[node] == value) return;
    _values[node] = value;
    _changed(node);
  }

  /// The checkedness of a checkbox or radio.
  bool isChecked(int node) =>
      _checkedness[node] ?? _arena.hasAttribute(node, Atoms.checked);

  /// Whether the checkedness was set apart from the `checked` attribute.
  bool hasDirtyCheckedness(int node) => _checkedness.containsKey(node);

  void setChecked(int node, bool checked) {
    final was = isChecked(node);
    _checkedness[node] = checked;
    if (was != checked) _changed(node);
  }

  /// The selectedness of an option.
  bool isSelected(int option) =>
      _selectedness[option] ?? _arena.hasAttribute(option, _selectedAtom);

  /// Whether the selectedness was set apart from the `selected` attribute.
  bool hasDirtySelectedness(int option) => _selectedness.containsKey(option);

  void setSelected(int option, bool selected) {
    final was = isSelected(option);
    _selectedness[option] = selected;
    if (was != selected) _changed(option);
  }

  bool isIndeterminate(int node) => _indeterminate.contains(node);

  void setIndeterminate(int node, bool indeterminate) {
    final changed = switch (indeterminate) {
      true => _indeterminate.add(node),
      false => _indeterminate.remove(node),
    };
    if (changed) _changed(node);
  }

  /// The message `setCustomValidity` left, or `null`.
  String? customValidity(int node) => _customValidity[node];

  /// Sets the custom validity message; an empty one clears it.
  void setCustomValidity(int node, String message) {
    final changed = switch (message.isEmpty) {
      true => _customValidity.remove(node) != null,
      false => _customValidity[node] != message,
    };
    if (message.isNotEmpty) _customValidity[node] = message;
    if (changed) _changed(node);
  }

  /// Whether the user changed the control or tried to submit its form, which
  /// `:user-invalid` and `:user-valid` wait for.
  bool isInteracted(int node) => _interacted.contains(node);

  void markInteracted(int node) {
    if (_interacted.add(node)) _changed(node);
  }

  /// The selection of a text control, as offsets into its value, or `null`
  /// when neither the user nor script placed one.
  TextControlSelection? selectionOf(int node) => _selections[node];

  /// Places the selection of a text control: [start] up to [end], with the
  /// caret at [end] unless [backward]. Only repaints: a selection moves no
  /// box.
  void setSelection(int node, int start, int end, {bool backward = false}) {
    final next = TextControlSelection(start, end, backward: backward);
    if (_selections[node] == next) return;
    _selections[node] = next;
    _arena.markDirty(node, DirtyFlags.paint);
  }

  /// Forgets the selection of [node].
  void clearSelection(int node) {
    if (_selections.remove(node) != null) {
      _arena.markDirty(node, DirtyFlags.paint);
    }
  }

  /// Drops the live state of [node], so it reads its attributes again.
  void reset(int node) {
    _selections.remove(node);
    final hadState =
        _values.containsKey(node) ||
        _checkedness.containsKey(node) ||
        _selectedness.containsKey(node) ||
        _indeterminate.contains(node) ||
        _interacted.contains(node);
    if (!hadState) return;
    final wasChecked = isChecked(node);
    final wasSelected = isSelected(node);
    final oldValue = _values.remove(node);
    _checkedness.remove(node);
    _selectedness.remove(node);
    final wasIndeterminate = _indeterminate.remove(node);
    final wasInteracted = _interacted.remove(node);
    final differs =
        wasIndeterminate ||
        wasInteracted ||
        wasChecked != isChecked(node) ||
        wasSelected != isSelected(node) ||
        (oldValue != null && oldValue != value(node));
    if (differs) _changed(node);
  }

  /// Copies the live state of [source] onto [copy], as cloning a control
  /// does.
  void copy(int source, int copy) {
    if (_values[source] case final live?) _values[copy] = live;
    if (_checkedness[source] case final checked?) _checkedness[copy] = checked;
    if (_selectedness[source] case final chosen?) _selectedness[copy] = chosen;
    if (_indeterminate.contains(source)) _indeterminate.add(copy);
  }

  /// Forgets the state of the nodes from [first] on, which
  /// [DocumentArena.truncate] dropped.
  void forgetFrom(int first) {
    bool dropped(int node) => node >= first;
    _values.removeWhere((node, _) => dropped(node));
    _checkedness.removeWhere((node, _) => dropped(node));
    _selectedness.removeWhere((node, _) => dropped(node));
    _indeterminate.removeWhere(dropped);
    _customValidity.removeWhere((node, _) => dropped(node));
    _interacted.removeWhere(dropped);
    _selections.removeWhere((node, _) => dropped(node));
  }

  void clear() {
    _values.clear();
    _checkedness.clear();
    _selectedness.clear();
    _indeterminate.clear();
    _customValidity.clear();
    _interacted.clear();
    _selections.clear();
  }

  /// Restyles [node] and the forms around it after state kept elsewhere
  /// changed.
  void touch(int node) => _changed(node);

  void _changed(int node) {
    _arena.markDirty(node, DirtyFlags.all);
    if (!restylesAncestors) return;
    var cursor = _arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      final tag = _arena.tagAtom[cursor];
      if (tag == Atoms.form || tag == Atoms.fieldset) {
        _arena.markDirty(cursor, DirtyFlags.style);
      }
      cursor = _arena.parentIdx[cursor];
    }
  }
}
