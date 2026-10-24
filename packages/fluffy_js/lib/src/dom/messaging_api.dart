import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// One end of a `MessageChannel`.
final class JsMessagePort extends JsEventTarget {
  JsMessagePort(super.proto);

  JsMessagePort? other;
  var closed = false;

  @override
  String get className => 'MessagePort';
}

/// A `BroadcastChannel`.
final class JsBroadcastChannel extends JsEventTarget {
  JsBroadcastChannel(super.proto, this.name);

  final String name;
  var closed = false;

  @override
  String get className => 'BroadcastChannel';
}

/// `window.postMessage`, `MessageChannel` and `BroadcastChannel`: messages
/// between parts of one page.
final class MessagingApi {
  MessagingApi(this.ctx, this.targets, this.dispatchWindow);

  final DomContext ctx;
  final EventTargets targets;
  final void Function(JsEvent event) dispatchWindow;

  late final JsObject portProto;
  late final JsObject channelProto;
  late final JsObject broadcastProto;
  final Map<String, List<JsBroadcastChannel>> _channels = {};

  Interpreter get vm => ctx.vm;

  Object? _clone(Object? value) {
    final clone = vm.globalObject.lookup('structuredClone');
    if (clone is! JsFunction) return value;
    return vm.callFunction(clone, undefined, [value]);
  }

  String _origin() {
    final uri = Uri.tryParse(ctx.baseUrl);
    if (uri == null || !uri.hasAuthority) return 'null';
    return '${uri.scheme}://${uri.authority}';
  }

  void install() {
    _installWindow();
    _installPorts();
    _installBroadcast();
  }

  void _installWindow() {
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

  void _installPorts() {
    portProto = JsObject(targets.proto)
      ..hidesFromEnumeration = true
      ..put('onmessage', null)
      ..put('onmessageerror', null);
    channelProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'MessagePort',
      portProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.defineConstructor(
      'MessageChannel',
      channelProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'MessageChannel': Please use the 'new' operator.",
      ),
      (_, target) {
        final channel = JsObject(vm.prototypeFor(target, channelProto));
        final one = JsMessagePort(portProto);
        final two = JsMessagePort(portProto)..other = one;
        one.other = two;
        channel
          ..put('port1', one)
          ..put('port2', two);
        return channel;
      },
    );
    JsMessagePort self(Object? value) {
      if (value is JsMessagePort) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(portProto, 'postMessage', (thisValue, args) {
      final port = self(thisValue);
      final target = port.other;
      if (port.closed || target == null || target.closed) return undefined;
      final data = _clone(argAt(args, 0));
      ctx.schedule?.call(() {
        if (target.closed) return;
        targets.fire(
          target,
          'message',
          eventClass: 'MessageEvent',
          properties: {
            'data': data,
            'origin': '',
            'lastEventId': '',
            'source': null,
            'ports': vm.newArray(),
          },
        );
      }, 0);
      return undefined;
    }, arity: 1);
    vm.method(portProto, 'start', (_, _) => undefined);
    vm.method(portProto, 'close', (thisValue, _) {
      self(thisValue).closed = true;
      return undefined;
    });
  }

  void _installBroadcast() {
    broadcastProto = JsObject(targets.proto)
      ..hidesFromEnumeration = true
      ..put('onmessage', null)
      ..put('onmessageerror', null);
    vm.defineConstructor(
      'BroadcastChannel',
      broadcastProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'BroadcastChannel': Please use the 'new' operator.",
      ),
      (args, target) {
        if (args.isEmpty) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'BroadcastChannel': 1 argument required, but only 0 present.",
          );
        }
        final channel = JsBroadcastChannel(
          vm.prototypeFor(target, broadcastProto),
          vm.toStringValue(args[0]),
        );
        _channels.putIfAbsent(channel.name, () => []).add(channel);
        return channel;
      },
      arity: 1,
    );
    JsBroadcastChannel self(Object? value) {
      if (value is JsBroadcastChannel) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(broadcastProto, 'name', (thisValue, _) => self(thisValue).name);
    vm.method(broadcastProto, 'postMessage', (thisValue, args) {
      final channel = self(thisValue);
      if (channel.closed) {
        vm.throwError(
          'InvalidStateError',
          "Failed to execute 'postMessage' on 'BroadcastChannel': Channel is closed",
        );
      }
      final data = _clone(argAt(args, 0));
      for (final other in List.of(
        _channels[channel.name] ?? const <JsBroadcastChannel>[],
      )) {
        if (identical(other, channel) || other.closed) continue;
        ctx.schedule?.call(() {
          if (other.closed) return;
          targets.fire(
            other,
            'message',
            eventClass: 'MessageEvent',
            properties: {
              'data': data,
              'origin': _origin(),
              'lastEventId': '',
              'source': null,
              'ports': vm.newArray(),
            },
          );
        }, 0);
      }
      return undefined;
    }, arity: 1);
    vm.method(broadcastProto, 'close', (thisValue, _) {
      final channel = self(thisValue);
      channel.closed = true;
      _channels[channel.name]?.remove(channel);
      return undefined;
    });
  }
}
