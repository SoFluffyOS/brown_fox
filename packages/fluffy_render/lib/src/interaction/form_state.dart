import 'package:fluffy_core/fluffy_core.dart';

/// What the user typed and chose in a page's form controls, so it can be put
/// back when the page is loaded again, as a browser does for a tab it
/// discarded. Only state that differs from the markup's defaults is kept,
/// and never a password.
///
/// A control is named by its tag, id, name and type and by how many controls
/// with the same four came before it, so the names hold across loads of the
/// same page even though node numbers do not.
final class FormState {
  const FormState({this.values = const {}, this.checks = const {}});

  /// Read back from [toJson].
  factory FormState.fromJson(Map<String, Object?> json) => FormState(
    values: {
      if (json['values'] case final Map<String, Object?> values)
        for (final MapEntry(:key, :value) in values.entries)
          if (value case final String text) key: text,
    },
    checks: {
      if (json['checks'] case final Map<String, Object?> checks)
        for (final MapEntry(:key, :value) in checks.entries)
          if (value case final bool on) key: on,
    },
  );

  /// Live values of text-like controls, by control name.
  final Map<String, String> values;

  /// Checkedness of checkboxes and radios and selectedness of options.
  final Map<String, bool> checks;

  bool get isEmpty => values.isEmpty && checks.isEmpty;

  Map<String, Object?> toJson() => {
    if (values.isNotEmpty) 'values': values,
    if (checks.isNotEmpty) 'checks': checks,
  };

  /// The state of the controls in [arena] that the user or a script changed.
  static FormState capture(DocumentArena arena) {
    final values = <String, String>{};
    final checks = <String, bool>{};
    final controls = arena.controls;
    _visit(arena, (node, name) {
      if (controls.hasDirtyValue(node)) values[name] = controls.value(node);
      if (controls.hasDirtyCheckedness(node)) {
        checks[name] = controls.isChecked(node);
      }
      if (controls.hasDirtySelectedness(node)) {
        checks[name] = controls.isSelected(node);
      }
    });
    return FormState(values: values, checks: checks);
  }

  /// Puts the state back into the same page loaded in [arena]. Returns how
  /// many controls took a value.
  int applyTo(DocumentArena arena) {
    var applied = 0;
    final controls = arena.controls;
    _visit(arena, (node, name) {
      if (values[name] case final value?) {
        controls.setValue(node, value);
        applied++;
      }
      final checked = checks[name];
      if (checked == null) return;
      applied++;
      switch (arena.tagAtom[node]) {
        case Atoms.option:
          controls.setSelected(node, checked);
        case _:
          controls.setChecked(node, checked);
      }
    });
    return applied;
  }

  static void _visit(
    DocumentArena arena,
    void Function(int node, String name) control,
  ) {
    final atoms = arena.atoms;
    final idAtom = atoms.intern('id');
    final nameAtom = atoms.intern('name');
    final seen = <String, int>{};
    for (final node in arena.descendants(0)) {
      if (!arena.isElement(node)) continue;
      final tag = arena.tagAtom[node];
      final isControl =
          tag == Atoms.input ||
          tag == Atoms.textarea ||
          tag == Atoms.select ||
          tag == Atoms.option;
      if (!isControl) continue;
      final type = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
      final isSecret = tag == Atoms.input && type == 'password';
      if (isSecret) continue;
      final signature =
          '${atoms.resolve(tag)}#${arena.attribute(node, idAtom) ?? ''}'
          '@${arena.attribute(node, nameAtom) ?? ''}:$type';
      final count = seen[signature] ?? 0;
      seen[signature] = count + 1;
      control(node, '$signature~$count');
    }
  }
}
