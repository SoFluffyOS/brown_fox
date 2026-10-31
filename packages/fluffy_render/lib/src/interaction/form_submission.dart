import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// What submitting a `<form>` sends: where, how and the successful controls
/// in document order.
final class FormSubmission {
  const FormSubmission({
    required this.action,
    required this.method,
    required this.target,
    required this.fields,
  });

  /// The `action` attribute as written, empty when the form has none.
  final String action;

  /// `get` or `post`; anything else counts as `get`.
  final String method;

  /// The form's `target`, or `null`.
  final String? target;

  /// Names and values of the controls that take part, in document order.
  final List<(String name, String value)> fields;

  bool get isPost => method == 'post';

  /// [fields] as `application/x-www-form-urlencoded`.
  String get urlEncoded => fields
      .map(
        (field) => '${_encode(field.$1)}=${_encode(field.$2)}',
      )
      .join('&');

  static String _encode(String value) =>
      Uri.encodeQueryComponent(value.replaceAll(RegExp(r'\r?\n'), '\r\n'));

  /// Reads [form] as the browser would on submit. [submitter] is the button
  /// that was pressed, or [DocumentArena.noNode]; its `formaction` and
  /// `formmethod` win over the form's, and its own name and value are sent.
  static FormSubmission collect(
    DocumentArena arena,
    int form, {
    int submitter = DocumentArena.noNode,
  }) {
    final atoms = arena.atoms;
    final nameAtom = atoms.intern('name');
    final actionAtom = atoms.intern('action');
    final methodAtom = atoms.intern('method');
    final targetAtom = atoms.intern('target');
    final formAction = atoms.intern('formaction');
    final formMethod = atoms.intern('formmethod');
    final formTarget = atoms.intern('formtarget');
    final hasSubmitter = submitter != DocumentArena.noNode;

    String? own(int attribute, int override) {
      if (hasSubmitter) {
        final value = arena.attribute(submitter, override);
        if (value != null) return value;
      }
      return arena.attribute(form, attribute);
    }

    final fields = <(String, String)>[];
    final forms = FormControls(arena);
    for (final control in arena.descendants(form)) {
      if (!arena.isElement(control)) continue;
      if (arena.internals.isFormAssociated(control)) {
        if (forms.isDisabled(control) || forms.formOwner(control) != form) {
          continue;
        }
        switch (arena.internals.formValue(control)) {
          case final List<(String, Object)> pairs:
            for (final (key, value) in pairs) {
              if (value is String) fields.add((key, value));
            }
          case final String value:
            final own = arena.attribute(control, nameAtom) ?? '';
            if (own.isNotEmpty) fields.add((own, value));
          case _:
            break;
        }
        continue;
      }
      final name = arena.attribute(control, nameAtom) ?? '';
      if (name.isEmpty || arena.hasAttribute(control, Atoms.disabled)) continue;
      final tag = arena.tagAtom[control];
      final type = (arena.attribute(control, Atoms.typeAttr) ?? '')
          .toLowerCase();
      switch (tag) {
        case Atoms.textarea:
          fields.add((name, arena.controls.value(control)));
        case Atoms.select:
          for (final option in arena.descendants(control)) {
            if (arena.tagAtom[option] != Atoms.option) continue;
            if (!arena.controls.isSelected(option)) continue;
            fields.add((name, _optionValue(arena, option)));
          }
          if (!fields.any((field) => field.$1 == name)) {
            for (final option in arena.descendants(control)) {
              if (arena.tagAtom[option] != Atoms.option) continue;
              fields.add((name, _optionValue(arena, option)));
              break;
            }
          }
        case Atoms.button:
          if (control != submitter) continue;
          fields.add((name, arena.attribute(control, Atoms.valueAttr) ?? ''));
        case Atoms.input:
          switch (type) {
            case 'submit' || 'image':
              if (control != submitter) continue;
              fields.add((
                name,
                arena.attribute(control, Atoms.valueAttr) ?? '',
              ));
            case 'button' || 'reset' || 'file':
              continue;
            case 'checkbox' || 'radio':
              if (!arena.controls.isChecked(control)) continue;
              fields.add((
                name,
                arena.attribute(control, Atoms.valueAttr) ?? 'on',
              ));
            default:
              fields.add((name, arena.controls.value(control)));
          }
      }
    }
    final method = (own(methodAtom, formMethod) ?? 'get').toLowerCase();
    return FormSubmission(
      action: own(actionAtom, formAction) ?? '',
      method: switch (method) {
        'post' => 'post',
        _ => 'get',
      },
      target: own(targetAtom, formTarget),
      fields: fields,
    );
  }

  static String _optionValue(DocumentArena arena, int option) =>
      arena.attribute(option, Atoms.valueAttr) ??
      arena.textContent(option).trim();
}
