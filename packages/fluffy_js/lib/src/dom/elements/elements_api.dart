import 'package:fluffy_js/src/dom/custom_elements.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/elements/element_internals_api.dart';
import 'package:fluffy_js/src/dom/elements/form_element_api.dart';
import 'package:fluffy_js/src/dom/elements/form_state.dart';
import 'package:fluffy_js/src/dom/elements/input_api.dart';
import 'package:fluffy_js/src/dom/elements/media_api.dart';
import 'package:fluffy_js/src/dom/elements/select_api.dart';
import 'package:fluffy_js/src/dom/elements/table_api.dart';
import 'package:fluffy_js/src/dom/elements/validity_api.dart';
import 'package:fluffy_js/src/dom/elements/value_elements_api.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';

/// Installs the form, table and media element interfaces on their element
/// prototypes.
final class ElementsApi {
  ElementsApi(
    this.ctx,
    this.targets,
    this.dispatch,
    this.exceptions,
    this.customElements,
  );

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final CustomElementsApi customElements;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  late final FormState state = FormState(ctx);

  void install() {
    SelectApi(ctx, state).install();
    final inputs = InputApi(ctx, state)..install();
    final validity = ValidityApi(ctx, state, inputs, targets, dispatch)
      ..install();
    ElementInternalsApi(
      ctx,
      state,
      exceptions,
      customElements,
      validity,
    ).install();
    ctx.onCustomControlReset = customElements.formReset;
    FormElementApi(
      ctx,
      state,
      targets,
      dispatch,
      validity.validateForm,
    ).install();
    ValueElementsApi(ctx, state).install();
    TableApi(ctx, state).install();
    MediaApi(ctx, state, targets, dispatch).install();
    ctx.onFormData = (form, formData) {
      final event = targets.make(
        'formdata',
        eventClass: 'FormDataEvent',
        bubbles: true,
        properties: {'formData': formData},
      );
      dispatch(event, form);
    };
  }
}
