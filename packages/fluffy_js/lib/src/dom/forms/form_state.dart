import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';

/// A text control's selection: offsets into its value and a direction.
typedef TextSelection = ({int start, int end, String direction});

/// What form controls know beyond their attributes, and the tree questions
/// every form API asks: which form owns a control, whether it is disabled,
/// what its value and type are.
///
/// The `value` and `checked` attributes and the `selected` attribute of an
/// option hold the current state, which layout, painting and submission
/// read. Once script changes one, the attribute's original value is kept
/// here as the default that `defaultValue` reports and `reset()` restores.
final class FormState {
  FormState(this.ctx);

  final DomContext ctx;

  DocumentArena get arena => ctx.arena;

  late final int nameAtom = arena.atoms.intern('name');
  late final int selectedAtom = arena.atoms.intern('selected');
  late final int formAtom = arena.atoms.intern('form');
  late final int forAtom = arena.atoms.intern('for');
  late final int readonlyAtom = arena.atoms.intern('readonly');
  late final int requiredAtom = arena.atoms.intern('required');
  late final int multipleAtom = arena.atoms.intern('multiple');
  late final int labelAtom = arena.atoms.intern('label');
  late final int optionAtom = arena.atoms.intern('option');
  late final int optgroupAtom = arena.atoms.intern('optgroup');
  late final int datalistAtom = arena.atoms.intern('datalist');
  late final int outputAtom = arena.atoms.intern('output');
  late final int objectAtom = arena.atoms.intern('object');
  late final int legendAtom = arena.atoms.intern('legend');
  late final int meterAtom = arena.atoms.intern('meter');
  late final int progressAtom = arena.atoms.intern('progress');
  late final int listAtom = arena.atoms.intern('list');
  late final int sizeAtom = arena.atoms.intern('size');

  /// The `value` attribute (or text, for a textarea) before script changed
  /// the value, by control.
  final Map<int, String?> defaultValues = {};

  /// Whether the control had a `checked` attribute before script changed it.
  final Map<int, bool> defaultChecked = {};

  /// Whether the option had a `selected` attribute before script changed it.
  final Map<int, bool> defaultSelected = {};

  /// Drop-downs script left with no option selected, which then show none
  /// instead of falling back to the first.
  final Set<int> emptiedSelects = {};

  /// Messages from `setCustomValidity`.
  final Map<int, String> customValidity = {};

  /// Checkboxes whose `indeterminate` is set.
  final Set<int> indeterminate = {};

  /// Text control selections script set or caused.
  final Map<int, TextSelection> selections = {};

  /// Media element state that has no attribute: paused, muted, volume and
  /// the playback position.
  final Map<int, Map<String, Object?>> media = {};

  int tag(int node) => arena.tagAtom[node];

  String attribute(int node, int name) => arena.attribute(node, name) ?? '';

  bool has(int node, int name) => arena.hasAttribute(node, name);

  /// The input types browsers know; anything else is `text`.
  static const inputTypes = {
    'hidden',
    'text',
    'search',
    'tel',
    'url',
    'email',
    'password',
    'date',
    'month',
    'week',
    'time',
    'datetime-local',
    'number',
    'range',
    'color',
    'checkbox',
    'radio',
    'file',
    'submit',
    'image',
    'reset',
    'button',
  };

  /// The input's type as the `type` property reports it.
  String inputType(int node) {
    final raw = attribute(node, Atoms.typeAttr).toLowerCase();
    if (inputTypes.contains(raw)) return raw;
    return 'text';
  }

  /// The button's type: `submit`, `reset` or `button`.
  String buttonType(int node) =>
      switch (attribute(node, Atoms.typeAttr).toLowerCase()) {
        'reset' => 'reset',
        'button' => 'button',
        _ => 'submit',
      };

  bool isCheckable(int node) =>
      tag(node) == Atoms.input &&
      switch (inputType(node)) {
        'checkbox' || 'radio' => true,
        _ => false,
      };

  /// Elements a form lists in `form.elements`.
  bool isListed(int node) {
    final element = tag(node);
    return element == Atoms.input ||
        element == Atoms.select ||
        element == Atoms.textarea ||
        element == Atoms.button ||
        element == Atoms.fieldset ||
        element == outputAtom ||
        element == objectAtom;
  }

  /// Elements a `<label>` can name.
  bool isLabelable(int node) {
    final element = tag(node);
    if (element == Atoms.input) return inputType(node) != 'hidden';
    return element == Atoms.select ||
        element == Atoms.textarea ||
        element == Atoms.button ||
        element == outputAtom ||
        element == meterAtom ||
        element == progressAtom;
  }

  /// The form that owns [node]: the one its `form` attribute names, else
  /// the nearest form around it.
  int formOwner(int node) {
    final named = arena.attribute(node, formAtom);
    if (named != null && isListed(node)) {
      final target = arena.elementById(arena.atoms.intern(named));
      if (target != DocumentArena.noNode && tag(target) == Atoms.form) {
        return target;
      }
      return DocumentArena.noNode;
    }
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (tag(cursor) == Atoms.form) return cursor;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }

  /// Whether [node] is disabled itself or by a disabled fieldset around it
  /// (except inside that fieldset's first legend).
  bool isDisabled(int node) {
    if (has(node, Atoms.disabled)) return true;
    if (tag(node) == Atoms.option) {
      final parent = arena.parentIdx[node];
      return parent != DocumentArena.noNode &&
          tag(parent) == optgroupAtom &&
          has(parent, Atoms.disabled);
    }
    var child = node;
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      final disabledFieldset =
          tag(cursor) == Atoms.fieldset && has(cursor, Atoms.disabled);
      if (disabledFieldset && child != _firstLegend(cursor)) return true;
      child = cursor;
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  int _firstLegend(int fieldset) {
    var child = arena.firstChildIdx[fieldset];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) && tag(child) == legendAtom) return child;
      child = arena.nextSiblingIdx[child];
    }
    return DocumentArena.noNode;
  }

  /// The listed elements of [form] in tree order, those with a `form`
  /// attribute naming it included.
  List<int> listedElements(int form) {
    final found = <int>[];
    final id = arena.attribute(form, Atoms.idAttr);
    final root = switch (id == null) {
      true => form,
      false => _root(form),
    };
    for (final node in ctx.elementsUnder(root)) {
      if (!isListed(node)) continue;
      if (formOwner(node) == form) found.add(node);
    }
    return found;
  }

  int _root(int node) {
    var cursor = node;
    while (arena.parentIdx[cursor] != DocumentArena.noNode) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  /// The options of a `<select>`: its option children and those of its
  /// optgroup children.
  List<int> options(int select) {
    final found = <int>[];
    var child = arena.firstChildIdx[select];
    while (child != DocumentArena.noNode) {
      final element = switch (arena.isElement(child)) {
        true => tag(child),
        false => -1,
      };
      if (element == Atoms.option) found.add(child);
      if (element == optgroupAtom) {
        var inner = arena.firstChildIdx[child];
        while (inner != DocumentArena.noNode) {
          if (arena.isElement(inner) && tag(inner) == Atoms.option) {
            found.add(inner);
          }
          inner = arena.nextSiblingIdx[inner];
        }
      }
      child = arena.nextSiblingIdx[child];
    }
    return found;
  }

  /// The select an option belongs to, or `noNode`.
  int selectOf(int option) {
    var parent = arena.parentIdx[option];
    if (parent == DocumentArena.noNode) return parent;
    if (tag(parent) == optgroupAtom) parent = arena.parentIdx[parent];
    if (parent == DocumentArena.noNode || tag(parent) != Atoms.select) {
      return DocumentArena.noNode;
    }
    return parent;
  }

  bool isMultiple(int select) => has(select, multipleAtom);

  /// The size a select shows: its `size`, else 4 for a list box and 1 for a
  /// drop-down.
  int displaySize(int select) {
    final size = int.tryParse(attribute(select, sizeAtom));
    if (size != null && size > 0) return size;
    return switch (isMultiple(select)) {
      true => 4,
      false => 1,
    };
  }

  /// The option text with whitespace collapsed, as `option.text` reads it.
  String optionText(int option) =>
      arena.textContent(option).trim().replaceAll(RegExp(r'[ \t\n\f\r]+'), ' ');

  String optionValue(int option) =>
      arena.attribute(option, Atoms.valueAttr) ?? optionText(option);

  bool isSelected(int option) => has(option, selectedAtom);

  /// The options of [select] that are selected. A drop-down with none
  /// marked shows its first enabled option, which counts as selected.
  List<int> selectedOptions(int select) {
    final all = options(select);
    final marked = [
      for (final option in all)
        if (isSelected(option)) option,
    ];
    if (isMultiple(select) || displaySize(select) > 1) return marked;
    if (marked.isNotEmpty) return [marked.last];
    if (emptiedSelects.contains(select)) return const [];
    for (final option in all) {
      if (!isDisabled(option)) return [option];
    }
    return const [];
  }

  int selectedIndex(int select) {
    final chosen = selectedOptions(select);
    if (chosen.isEmpty) return -1;
    return options(select).indexOf(chosen.first);
  }

  /// Marks [option] selected or not, keeping its default the first time.
  void setSelected(int option, bool selected) {
    defaultSelected.putIfAbsent(option, () => isSelected(option));
    final has = isSelected(option);
    if (selected && !has) arena.setAttribute(option, selectedAtom, '');
    if (!selected && has) arena.removeAttribute(option, selectedAtom);
  }

  /// Selects exactly [index] of [select]'s options; -1 selects none.
  void selectIndex(int select, int index) {
    final all = options(select);
    for (var position = 0; position < all.length; position++) {
      setSelected(all[position], position == index);
    }
    noteSelection(select);
    ctx.changed();
  }

  /// Remembers whether script left [select] with nothing selected.
  void noteSelection(int select) {
    final none = !options(select).any(isSelected);
    switch (none) {
      case true:
        emptiedSelects.add(select);
      case false:
        emptiedSelects.remove(select);
    }
  }

  /// Marks [option] selected; in a single select the others are cleared.
  void selectOption(int option, bool selected) {
    final select = selectOf(option);
    if (selected && select != DocumentArena.noNode && !isMultiple(select)) {
      for (final other in options(select)) {
        if (other != option) setSelected(other, false);
      }
    }
    setSelected(option, selected);
    if (select != DocumentArena.noNode) noteSelection(select);
    ctx.changed();
  }

  /// Sets the checked state, keeping the default the first time. Checking a
  /// radio unchecks the others of its group.
  void setChecked(int node, bool checked) {
    defaultChecked.putIfAbsent(node, () => has(node, Atoms.checked));
    if (checked && tag(node) == Atoms.input && inputType(node) == 'radio') {
      for (final other in radioGroup(node)) {
        if (other == node || !has(other, Atoms.checked)) continue;
        defaultChecked.putIfAbsent(other, () => true);
        arena.removeAttribute(other, Atoms.checked);
      }
    }
    final present = has(node, Atoms.checked);
    if (checked && !present) arena.setAttribute(node, Atoms.checked, '');
    if (!checked && present) arena.removeAttribute(node, Atoms.checked);
    ctx.changed();
  }

  /// The radios in [radio]'s group: same name, same form owner, same tree.
  List<int> radioGroup(int radio) {
    final name = attribute(radio, nameAtom);
    if (name.isEmpty) return [radio];
    final form = formOwner(radio);
    final root = switch (form == DocumentArena.noNode) {
      true => _root(radio),
      false => _root(form),
    };
    return [
      for (final node in ctx.elementsUnder(root))
        if (tag(node) == Atoms.input &&
            inputType(node) == 'radio' &&
            attribute(node, nameAtom) == name &&
            formOwner(node) == form)
          node,
    ];
  }

  /// The current value of a text-like control, before sanitizing.
  String rawValue(int node) {
    if (tag(node) == Atoms.textarea) {
      return arena.textContent(node).replaceAll('\r\n', '\n');
    }
    return attribute(node, Atoms.valueAttr);
  }

  /// Sets a control's current value, keeping its default the first time.
  void setRawValue(int node, String value) {
    if (tag(node) == Atoms.textarea) {
      defaultValues.putIfAbsent(node, () => arena.textContent(node));
      ctx.setText(node, value);
      return;
    }
    defaultValues.putIfAbsent(
      node,
      () => arena.attribute(node, Atoms.valueAttr),
    );
    arena.setAttribute(node, Atoms.valueAttr, value);
    ctx.changed();
  }

  /// Whether script changed the value since the last reset.
  bool isDirty(int node) => defaultValues.containsKey(node);

  /// The value the control falls back to on reset.
  String? defaultValue(int node) {
    if (defaultValues.containsKey(node)) return defaultValues[node];
    if (tag(node) == Atoms.textarea) return arena.textContent(node);
    return arena.attribute(node, Atoms.valueAttr);
  }

  /// Puts every control of [form] back to its default.
  void reset(int form) {
    for (final node in listedElements(form)) {
      resetControl(node);
    }
    ctx.changed();
  }

  void resetControl(int node) {
    final element = tag(node);
    if (element == Atoms.select) {
      emptiedSelects.remove(node);
      for (final option in options(node)) {
        final wanted = defaultSelected.remove(option);
        if (wanted == null) continue;
        final present = isSelected(option);
        if (wanted && !present) arena.setAttribute(option, selectedAtom, '');
        if (!wanted && present) arena.removeAttribute(option, selectedAtom);
      }
      return;
    }
    if (element == outputAtom) {
      if (defaultValues.containsKey(node)) {
        ctx.setText(node, defaultValues.remove(node) ?? '');
      }
      return;
    }
    if (element != Atoms.input && element != Atoms.textarea) return;
    selections.remove(node);
    indeterminate.remove(node);
    final checked = defaultChecked.remove(node);
    if (checked != null) {
      final present = has(node, Atoms.checked);
      if (checked && !present) arena.setAttribute(node, Atoms.checked, '');
      if (!checked && present) arena.removeAttribute(node, Atoms.checked);
    }
    if (!defaultValues.containsKey(node)) return;
    final original = defaultValues.remove(node);
    if (element == Atoms.textarea) {
      ctx.setText(node, original ?? '');
      return;
    }
    switch (original) {
      case final String value:
        arena.setAttribute(node, Atoms.valueAttr, value);
      case null:
        arena.removeAttribute(node, Atoms.valueAttr);
    }
  }

  /// The `<label>` elements that name [node], in tree order.
  List<int> labelsOf(int node) {
    if (!isLabelable(node)) return const [];
    return [
      for (final label in ctx.elementsUnder(_root(node)))
        if (tag(label) == Atoms.label && labelControl(label) == node) label,
    ];
  }

  /// The control a label names: its `for` target, else the first labelable
  /// element inside it.
  int labelControl(int label) {
    final target = arena.attribute(label, forAtom);
    if (target != null) {
      final node = arena.elementById(arena.atoms.intern(target));
      if (node != DocumentArena.noNode && isLabelable(node)) return node;
      return DocumentArena.noNode;
    }
    for (final node in ctx.elementsUnder(label)) {
      if (isLabelable(node)) return node;
    }
    return DocumentArena.noNode;
  }
}
