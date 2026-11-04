import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `window.postMessage`: a message from the page to itself, as libraries
/// use to run work in a later task.
final class WindowMessaging {
  WindowMessaging(this.ctx, this.targets, this.dispatchWindow);

  final DomContext ctx;
  final EventTargets targets;
  final void Function(JsEvent event) dispatchWindow;

  Interpreter get vm => ctx.vm;

  Object? _clone(Object? value) {
    final clone = vm.globalObject.lookup('structuredClone');
    if (clone is! JsFunction) return value;
    return vm.call1(clone, undefined, value);
  }

  String _origin() {
    final uri = Uri.tryParse(ctx.baseUrl);
    if (uri == null || !uri.hasAuthority) return 'null';
    return '${uri.scheme}://${uri.authority}';
  }

  void install() {
    vm.method(vm.globalObject, 'postMessage', (_, args) {
      final data = _clone(argAt(args, 0));
      ctx.schedule?.call(() {
        final event = targets.make(
          'message',
          eventClass: 'MessageEvent',
          properties: {
            'data': data,
            'origin': _origin(),
            'lastEventId': '',
            'source': vm.globalObject,
            'ports': vm.newArray(),
          },
        );
        dispatchWindow(event);
      }, 0);
      return undefined;
    }, arity: 1);
    vm.globalObject.nonEnumerable = {
      ...?vm.globalObject.nonEnumerable,
      'postMessage',
    };
  }
}
