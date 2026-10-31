import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';

/// A text control's selection: offsets into its value and a direction.
typedef TextSelection = ({int start, int end, String direction});

/// What form controls know beyond their attributes, and the tree questions
/// every form API asks: which form owns a control, whether it is disabled,
/// what its value and type are.
///
/// The live value, checkedness and selectedness live in the arena's
/// [ControlState], which layout, painting, selectors and submission read; the
/// `value`, `checked` and `selected` attributes are the defaults that
/// `defaultValue` reports and `reset()` restores.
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
  late final int meterAtom = arena.atoms.intern('meter');
  late final int progressAtom = arena.atoms.intern('progress');
  late final int listAtom = arena.atoms.intern('list');

  ControlState get controls => arena.controls;

  /// The text of an `<output>` before script set its value, which its
  /// `defaultValue` reports and a reset restores.
  final Map<int, String> outputDefaults = {};

  /// The tree questions selectors share with script.
  late final FormControls forms = FormControls(arena);

  /// Text control selections script set or caused, kept in the arena's
  /// [ControlState] so the caret the user moves and the one script reads are
  /// the same.
  late final TextSelections selections = TextSelections(controls);

  int tag(int node) => arena.tagAtom[node];

  String attribute(int node, int name) => arena.attribute(node, name) ?? '';

  bool has(int node, int name) => arena.hasAttribute(node, name);

  /// The input's type as the `type` property reports it.
  String inputType(int node) => forms.inputType(node);

  /// The button's type: `submit`, `reset` or `button`.
  String buttonType(int node) => forms.buttonType(node);

  bool isCheckable(int node) =>
      tag(node) == Atoms.input &&
      switch (inputType(node)) {
        'checkbox' || 'radio' => true,
        _ => false,
      };

  /// Elements a form lists in `form.elements`.
  bool isListed(int node) => forms.isListed(node);

  /// Elements a `<label>` can name.
  bool isLabelable(int node) {
    final element = tag(node);
    if (arena.internals.isFormAssociated(node)) return true;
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
  bool isDisabled(int node) => forms.isDisabled(node);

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
  List<int> options(int select) => forms.options(select);

  /// The select an option belongs to, or `noNode`.
  int selectOf(int option) => forms.selectOf(option);

  bool isMultiple(int select) => forms.isMultiple(select);

  /// The option text with whitespace collapsed, as `option.text` reads it.
  String optionText(int option) => forms.optionText(option);

  String optionValue(int option) => forms.optionValue(option);

  bool isSelected(int option) => controls.isSelected(option);

  /// Sets the selectedness of [option].
  void setSelected(int option, bool selected) =>
      controls.setSelected(option, selected);

  /// The options of [select] that are selected: the marked ones of a list
  /// box, or the one a drop-down shows.
  List<int> selectedOptions(int select) => forms.selectedOptions(select);

  int selectedIndex(int select) {
    final chosen = selectedOptions(select);
    if (chosen.isEmpty) return -1;
    return options(select).indexOf(chosen.first);
  }

  /// Selects exactly [index] of [select]'s options; -1 selects none.
  void selectIndex(int select, int index) {
    final all = options(select);
    for (var position = 0; position < all.length; position++) {
      setSelected(all[position], position == index);
    }
    ctx.changed();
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
    ctx.changed();
  }

  /// A drop-down that shows no option after options were added selects its
  /// first enabled one, as browsers do.
  void reselect(int select) {
    final isListBox = isMultiple(select) || forms.displaySize(select) > 1;
    if (isListBox || forms.shownOption(select) != DocumentArena.noNode) return;
    for (final option in options(select)) {
      if (isDisabled(option)) continue;
      setSelected(option, true);
      return;
    }
  }

  /// Sets the checkedness. Checking a radio unchecks the others of its
  /// group.
  void setChecked(int node, bool checked) {
    if (checked && tag(node) == Atoms.input && inputType(node) == 'radio') {
      for (final other in radioGroup(node)) {
        if (other == node || !controls.isChecked(other)) continue;
        controls.setChecked(other, false);
      }
    }
    controls.setChecked(node, checked);
    ctx.changed();
  }

  /// A radio that follows its `checked` attribute becomes checked when the
  /// attribute is added, which unchecks the rest of its group.
  void followCheckedAttribute(int node) {
    if (controls.hasDirtyCheckedness(node) || !isCheckable(node)) return;
    if (inputType(node) != 'radio') return;
    for (final other in radioGroup(node)) {
      if (other != node && controls.isChecked(other)) {
        controls.setChecked(other, false);
      }
    }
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
  String rawValue(int node) => controls.value(node);

  /// Sets a control's current value, which leaves its default as it is.
  void setRawValue(int node, String value) {
    controls.setValue(node, value);
    ctx.changed();
  }

  /// Whether script or the user changed the value since the last reset.
  bool isDirty(int node) => controls.hasDirtyValue(node);

  /// The value the control falls back to on reset.
  String? defaultValue(int node) {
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
    if (arena.internals.isFormAssociated(node)) {
      ctx.onCustomControlReset?.call(node);
      return;
    }
    if (element == Atoms.select) {
      options(node).forEach(controls.reset);
      return;
    }
    if (element == outputAtom) {
      if (outputDefaults.remove(node) case final original?) {
        ctx.setText(node, original);
      }
      return;
    }
    if (element != Atoms.input && element != Atoms.textarea) return;
    selections.remove(node);
    controls.reset(node);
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

/// The text control selections of a [ControlState], seen as script sees
/// them.
final class TextSelections {
  const TextSelections(this.controls);

  final ControlState controls;

  TextSelection? operator [](int node) => switch (controls.selectionOf(node)) {
    final selection? => (
      start: selection.start,
      end: selection.end,
      direction: switch (selection.backward) {
        true => 'backward',
        false => 'none',
      },
    ),
    null => null,
  };

  void operator []=(int node, TextSelection selection) => controls.setSelection(
    node,
    selection.start,
    selection.end,
    backward: selection.direction == 'backward',
  );

  void remove(int node) => controls.clearSelection(node);
}
