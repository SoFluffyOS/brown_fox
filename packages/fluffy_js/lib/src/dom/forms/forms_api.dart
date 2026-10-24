import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/forms/form_element_api.dart';
import 'package:fluffy_js/src/dom/forms/form_state.dart';
import 'package:fluffy_js/src/dom/forms/input_api.dart';
import 'package:fluffy_js/src/dom/forms/select_api.dart';
import 'package:fluffy_js/src/dom/forms/validity_api.dart';
import 'package:fluffy_js/src/dom/forms/value_elements_api.dart';

/// Installs the form element interfaces on their element prototypes.
final class FormsApi {
  FormsApi(this.ctx, this.targets, this.dispatch);

  final DomContext ctx;
  final EventTargets targets;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  late final FormState state = FormState(ctx);

  void install() {
    SelectApi(ctx, state).install();
    final inputs = InputApi(ctx, state)..install();
    final validity = ValidityApi(ctx, state, inputs, targets, dispatch)
      ..install();
    FormElementApi(
      ctx,
      state,
      targets,
      dispatch,
      validity.validateForm,
    ).install();
    ValueElementsApi(ctx, state).install();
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
