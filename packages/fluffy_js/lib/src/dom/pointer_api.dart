import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Pointer events as scripts see them: the `PointerEvent` fields the host's
/// input fills in, `getCoalescedEvents()`, and the pointer capture methods
/// of `Element`.
final class PointerApi {
  PointerApi(this.ctx, this.events);

  final DomContext ctx;
  final EventApi events;

  Interpreter get vm => ctx.vm;
  PointerRegistry get pointers => ctx.arena.pointers;

  static const _coalescedKey = '\u0000coalesced';

  void install() {
    final proto = ctx.elementProto;
    vm.method(proto, 'setPointerCapture', (thisValue, args) {
      final node = _self(thisValue);
      final id = _pointerId(args, 'setPointerCapture');
      if (!pointers.isActive(id)) {
        vm.throwDomError(
          'NotFoundError',
          "Failed to execute 'setPointerCapture' on 'Element': "
              'No active pointer with the given id is found.',
        );
      }
      if (!ctx.arena.isConnected(node)) {
        vm.throwDomError(
          'InvalidStateError',
          "Failed to execute 'setPointerCapture' on 'Element': "
              'InvalidStateError',
        );
      }
      pointers.requestCapture(id, node);
      return undefined;
    }, arity: 1);
    vm.method(proto, 'releasePointerCapture', (thisValue, args) {
      final node = _self(thisValue);
      final id = _pointerId(args, 'releasePointerCapture');
      if (!pointers.isActive(id)) {
        vm.throwDomError(
          'NotFoundError',
          "Failed to execute 'releasePointerCapture' on 'Element': "
              'No active pointer with the given id is found.',
        );
      }
      pointers.release(id, node);
      return undefined;
    }, arity: 1);
    vm.method(proto, 'hasPointerCapture', (thisValue, args) {
      final node = _self(thisValue);
      final id = _pointerId(args, 'hasPointerCapture');
      return pointers.pendingOf(id) == node;
    }, arity: 1);
    vm.method(events.pointerProto, 'getCoalescedEvents', (thisValue, _) {
      if (thisValue is! JsEvent) return vm.newArray();
      if (thisValue.getOwn(EventApi.coalescedListKey)
          case final JsArray given) {
        return vm.newArray(given.list);
      }
      if (thisValue.getOwn(_coalescedKey) != true) return vm.newArray();
      return vm.newArray([_copy(thisValue)]);
    });
    vm.method(events.pointerProto, 'getPredictedEvents', (thisValue, _) {
      if (thisValue is! JsEvent) return vm.newArray();
      if (thisValue.getOwn(EventApi.predictedListKey)
          case final JsArray given) {
        return vm.newArray(given.list);
      }
      return vm.newArray();
    });
  }

  int _self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  int _pointerId(List<Object?> args, String method) {
    if (args.isEmpty) {
      vm.throwError(
        'TypeError',
        "Failed to execute '$method' on 'Element': "
            '1 argument required, but only 0 present.',
      );
    }
    return vm.toInteger(args[0]);
  }

  /// A copy of a move for the list `getCoalescedEvents()` returns: it does
  /// not bubble, cannot be cancelled and has no target.
  JsEvent _copy(JsEvent source) {
    final copy = events.stamp(
      JsEvent(events.pointerProto, source.type)..composed = true,
    );
    for (final name in _fields) {
      copy.put(name, source.getOwn(name));
    }
    return copy;
  }

  static const _fields = [
    'screenX',
    'screenY',
    'clientX',
    'clientY',
    'x',
    'y',
    'pageX',
    'pageY',
    'offsetX',
    'offsetY',
    'button',
    'buttons',
    'detail',
    'which',
    'ctrlKey',
    'shiftKey',
    'altKey',
    'metaKey',
    'pointerId',
    'width',
    'height',
    'pressure',
    'tangentialPressure',
    'tiltX',
    'tiltY',
    'twist',
    'altitudeAngle',
    'azimuthAngle',
    'pointerType',
    'isPrimary',
  ];

  /// Sets what a pointer event carries on [event] from [source].
  void fill(JsEvent event, DomEvent source, PointerData data) {
    final (altitude, azimuth) = PenAngles.toSpherical(data.tiltX, data.tiltY);
    event
      ..put('pointerId', data.id)
      ..put('pointerType', data.kind.domName)
      ..put('isPrimary', data.isPrimary)
      ..put('width', data.width)
      ..put('height', data.height)
      ..put('pressure', data.pressure)
      ..put('tangentialPressure', 0)
      ..put('tiltX', data.tiltX)
      ..put('tiltY', data.tiltY)
      ..put('twist', data.twist)
      ..put('altitudeAngle', altitude)
      ..put('azimuthAngle', azimuth)
      ..put('persistentDeviceId', 0);
    event.put(_coalescedKey, data.coalesced);
    event.nonEnumerable = {...?event.nonEnumerable, _coalescedKey};
  }
}
