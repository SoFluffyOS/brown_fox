import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/forms/input_values.dart';

/// The tree questions about form controls that selectors, constraint
/// validation and script ask: types, disabled state, form owners, radio
/// groups, options and the value a control holds.
final class FormControls {
  FormControls(this.arena);

  final DocumentArena arena;

  late final int nameAtom = arena.atoms.intern('name');
  late final int formAtom = arena.atoms.intern('form');
  late final int minAtom = arena.atoms.intern('min');
  late final int maxAtom = arena.atoms.intern('max');
  late final int stepAtom = arena.atoms.intern('step');
  late final int readonlyAtom = arena.atoms.intern('readonly');
  late final int requiredAtom = arena.atoms.intern('required');
  late final int multipleAtom = arena.atoms.intern('multiple');
  late final int sizeAtom = arena.atoms.intern('size');
  late final int selectedAtom = arena.atoms.intern('selected');
  late final int legendAtom = arena.atoms.intern('legend');
  late final int optgroupAtom = arena.atoms.intern('optgroup');
  late final int datalistAtom = arena.atoms.intern('datalist');
  late final int progressAtom = arena.atoms.intern('progress');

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

  /// Input types the `readonly` attribute applies to, which are the ones a
  /// user types into.
  static const editableTypes = {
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
  };

  int _tag(int node) => arena.tagAtom[node];

  /// The input's type as the `type` property reports it.
  String inputType(int node) {
    final raw = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
    if (inputTypes.contains(raw)) return raw;
    return 'text';
  }

  /// The button's type: `submit`, `reset` or `button`.
  String buttonType(int node) =>
      switch ((arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase()) {
        'reset' => 'reset',
        'button' => 'button',
        _ => 'submit',
      };

  /// Whether [node] is disabled itself or by a disabled fieldset around it
  /// (except inside that fieldset's first legend).
  bool isDisabled(int node) {
    if (arena.hasAttribute(node, Atoms.disabled)) return true;
    if (_tag(node) == Atoms.option) {
      final parent = arena.parentIdx[node];
      return parent != DocumentArena.noNode &&
          _tag(parent) == optgroupAtom &&
          arena.hasAttribute(parent, Atoms.disabled);
    }
    var child = node;
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      final disabledFieldset =
          _tag(cursor) == Atoms.fieldset &&
          arena.hasAttribute(cursor, Atoms.disabled);
      if (disabledFieldset && child != _firstLegend(cursor)) return true;
      child = cursor;
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  int _firstLegend(int fieldset) {
    var child = arena.firstChildIdx[fieldset];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) && _tag(child) == legendAtom) return child;
      child = arena.nextSiblingIdx[child];
    }
    return DocumentArena.noNode;
  }

  late final int _outputAtom = arena.atoms.intern('output');
  late final int _objectAtom = arena.atoms.intern('object');

  /// Elements a form lists in `form.elements`.
  bool isListed(int node) => switch (_tag(node)) {
    Atoms.input ||
    Atoms.select ||
    Atoms.textarea ||
    Atoms.button ||
    Atoms.fieldset => true,
    final tag =>
      tag == _outputAtom ||
          tag == _objectAtom ||
          arena.internals.isFormAssociated(node),
  };

  /// The form that owns [node]: the one its `form` attribute names, else
  /// the nearest form around it.
  int formOwner(int node) {
    final named = arena.attribute(node, formAtom);
    if (named != null && isListed(node)) {
      final target = arena.elementById(arena.atoms.intern(named));
      if (target != DocumentArena.noNode && _tag(target) == Atoms.form) {
        return target;
      }
      return DocumentArena.noNode;
    }
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (_tag(cursor) == Atoms.form) return cursor;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }

  int _root(int node) {
    var cursor = node;
    while (arena.parentIdx[cursor] != DocumentArena.noNode) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  /// Calls [visit] on every element below [root] in tree order, until it
  /// returns `false`.
  void _walk(int root, bool Function(int node) visit) {
    var node = arena.firstChildIdx[root];
    while (node != DocumentArena.noNode) {
      if (arena.isElement(node) && !visit(node)) return;
      final child = arena.firstChildIdx[node];
      if (child != DocumentArena.noNode) {
        node = child;
        continue;
      }
      while (node != root &&
          arena.nextSiblingIdx[node] == DocumentArena.noNode) {
        node = arena.parentIdx[node];
      }
      if (node == root) return;
      node = arena.nextSiblingIdx[node];
    }
  }

  /// The radios in [radio]'s group: same name, same form owner, same tree.
  List<int> radioGroup(int radio) {
    final name = arena.attribute(radio, nameAtom) ?? '';
    if (name.isEmpty) return [radio];
    final form = formOwner(radio);
    final root = switch (form == DocumentArena.noNode) {
      true => _root(radio),
      false => _root(form),
    };
    final group = <int>[];
    _walk(root, (node) {
      final sameGroup =
          _tag(node) == Atoms.input &&
          inputType(node) == 'radio' &&
          arena.attribute(node, nameAtom) == name &&
          formOwner(node) == form;
      if (sameGroup) group.add(node);
      return true;
    });
    return group;
  }

  /// A range input's minimum, maximum and step.
  ({double min, double max, double? step}) rangeLimits(int node) {
    double parsed(int name, double fallback) {
      final number = InputValues.toNumber(
        'number',
        arena.attribute(node, name) ?? '',
      );
      return switch (number.isNaN) {
        true => fallback,
        false => number,
      };
    }

    final step = switch ((arena.attribute(node, stepAtom) ?? '')
        .toLowerCase()) {
      'any' => null,
      final raw => switch (InputValues.toNumber('number', raw)) {
        final double value when value > 0 => value,
        _ => 1.0,
      },
    };
    return (min: parsed(minAtom, 0), max: parsed(maxAtom, 100), step: step);
  }

  /// The input's value as script reads it.
  String inputValue(int node) {
    final type = inputType(node);
    switch (type) {
      case 'checkbox' || 'radio':
        return arena.attribute(node, Atoms.valueAttr) ?? 'on';
      case 'file':
        return '';
      case 'hidden' || 'submit' || 'image' || 'reset' || 'button':
        return arena.attribute(node, Atoms.valueAttr) ?? '';
    }
    return InputValues.sanitize(
      type,
      arena.controls.value(node),
      range: switch (type) {
        'range' => rangeLimits(node),
        _ => null,
      },
    );
  }

  /// The options of a `<select>`: its option children and those of its
  /// optgroup children.
  List<int> options(int select) {
    final found = <int>[];
    var child = arena.firstChildIdx[select];
    while (child != DocumentArena.noNode) {
      final element = switch (arena.isElement(child)) {
        true => _tag(child),
        false => -1,
      };
      if (element == Atoms.option) found.add(child);
      if (element == optgroupAtom) {
        var inner = arena.firstChildIdx[child];
        while (inner != DocumentArena.noNode) {
          if (arena.isElement(inner) && _tag(inner) == Atoms.option) {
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
    if (_tag(parent) == optgroupAtom) parent = arena.parentIdx[parent];
    if (parent == DocumentArena.noNode || _tag(parent) != Atoms.select) {
      return DocumentArena.noNode;
    }
    return parent;
  }

  bool isMultiple(int select) => arena.hasAttribute(select, multipleAtom);

  /// The size a select shows: its `size`, else 4 for a list box and 1 for a
  /// drop-down.
  int displaySize(int select) {
    final size = int.tryParse(arena.attribute(select, sizeAtom) ?? '');
    if (size != null && size > 0) return size;
    return switch (isMultiple(select)) {
      true => 4,
      false => 1,
    };
  }

  /// Whether [option] is selected. A drop-down shows one option: the last
  /// one marked, else its first enabled one, unless script deselected them.
  bool isOptionChecked(int option) {
    final select = selectOf(option);
    if (select == DocumentArena.noNode || _isListBox(select)) {
      return arena.controls.isSelected(option);
    }
    return shownOption(select) == option;
  }

  bool _isListBox(int select) => isMultiple(select) || displaySize(select) > 1;

  /// The option a drop-down shows, or `noNode`.
  int shownOption(int select) {
    final controls = arena.controls;
    final all = options(select);
    var marked = DocumentArena.noNode;
    var deselected = false;
    for (final option in all) {
      if (controls.isSelected(option)) marked = option;
      if (controls.hasDirtySelectedness(option)) deselected = true;
    }
    if (marked != DocumentArena.noNode || deselected) return marked;
    for (final option in all) {
      if (!isDisabled(option)) return option;
    }
    return DocumentArena.noNode;
  }

  /// The options [select] submits and validates: the marked ones of a list
  /// box, or the one a drop-down shows.
  List<int> selectedOptions(int select) {
    if (_isListBox(select)) {
      return [
        for (final option in options(select))
          if (arena.controls.isSelected(option)) option,
      ];
    }
    final shown = shownOption(select);
    if (shown == DocumentArena.noNode) return const [];
    return [shown];
  }

  /// The option text with whitespace collapsed, as `option.text` reads it.
  String optionText(int option) =>
      arena.textContent(option).trim().replaceAll(RegExp(r'[ \t\n\f\r]+'), ' ');

  String optionValue(int option) =>
      arena.attribute(option, Atoms.valueAttr) ?? optionText(option);

  /// The submit button a form uses when Enter is pressed in it: the first
  /// in tree order that it owns.
  int defaultButton(int form) {
    var found = DocumentArena.noNode;
    _walk(_root(form), (node) {
      final submits = switch (_tag(node)) {
        Atoms.button => buttonType(node) == 'submit',
        Atoms.input => switch (inputType(node)) {
          'submit' || 'image' => true,
          _ => false,
        },
        _ => false,
      };
      if (!submits || formOwner(node) != form) return true;
      found = node;
      return false;
    });
    return found;
  }

  /// Calls [visit] on every element below [root], for callers that look
  /// through a form or fieldset.
  void forEachUnder(int root, bool Function(int node) visit) =>
      _walk(root, visit);
}
