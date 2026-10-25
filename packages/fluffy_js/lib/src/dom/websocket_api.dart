import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A connection a host opened for a script's `WebSocket`.
abstract interface class HostSocket {
  /// The sub-protocol the server chose, or an empty string.
  String get protocol;

  /// Starts delivering what the server sends. Text arrives as a `String`
  /// and binary frames as a `Uint8List`.
  void listen({
    required void Function(Object data) onMessage,
    required void Function(int? code, String? reason) onClose,
    required void Function() onError,
  });

  void send(Object data);

  void close([int? code, String? reason]);
}

/// Opens a [HostSocket] to [url], or throws.
typedef SocketConnector =
    Future<HostSocket> Function(String url, List<String> protocols);

/// A script's `WebSocket`.
final class JsWebSocket extends JsEventTarget {
  JsWebSocket(super.proto, this.url);

  final String url;
  var readyState = 0;
  var binaryType = 'blob';
  var protocol = '';
  HostSocket? socket;

  @override
  String get className => 'WebSocket';
}

/// `WebSocket`, over a host-supplied connector. Without one a connection
/// fails the way an unreachable server would.
final class WebSocketApi {
  WebSocketApi(this.ctx, this.window, this.targets, this.data);

  final DomContext ctx;
  final WindowApi window;
  final EventTargets targets;
  final NetworkData data;

  late final JsObject proto;
  final List<JsWebSocket> _sockets = [];

  /// Whether a socket the page made is connecting or open.
  bool get hasOpenSocket {
    _sockets.removeWhere((socket) => socket.readyState == 3);
    return _sockets.isNotEmpty;
  }

  Interpreter get vm => ctx.vm;

  String _origin(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) return '';
    return '${uri.scheme}://${uri.authority}';
  }

  void _fail(JsWebSocket socket) {
    if (socket.readyState == 3) return;
    socket.readyState = 3;
    targets.fire(socket, 'error');
    targets.fire(
      socket,
      'close',
      eventClass: 'CloseEvent',
      properties: {'wasClean': false, 'code': 1006, 'reason': ''},
    );
  }

  void install() {
    proto = JsObject(targets.proto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'WebSocket',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'WebSocket': Please use the 'new' operator.",
      ),
      (args, target) {
        final raw = vm.toStringValue(argAt(args, 0));
        final resolved = Uri.tryParse(ctx.baseUrl)?.resolve(raw);
        if (resolved == null || !resolved.hasScheme) {
          vm.throwError(
            'SyntaxError',
            "Failed to construct 'WebSocket': The URL '$raw' is invalid.",
          );
        }
        final scheme = resolved.scheme;
        final String normalized;
        switch (scheme) {
          case 'ws' || 'wss':
            normalized = resolved.toString();
          case 'http':
            normalized = resolved.replace(scheme: 'ws').toString();
          case 'https':
            normalized = resolved.replace(scheme: 'wss').toString();
          default:
            vm.throwError(
              'SyntaxError',
              "Failed to construct 'WebSocket': The URL's scheme must be either 'ws' or 'wss'. '$scheme' is not allowed.",
            );
        }
        final protocols = switch (argAt(args, 1)) {
          final String text => [text],
          final JsArray list => [
            for (final item in list.list) vm.toStringValue(item),
          ],
          _ => const <String>[],
        };
        final socket = JsWebSocket(vm.prototypeFor(target, proto), normalized);
        _sockets.add(socket);
        _connect(socket, protocols);
        return socket;
      },
      arity: 1,
    );
    vm.fillOnFirstUse([proto, constructor], () {
      const states = {'CONNECTING': 0, 'OPEN': 1, 'CLOSING': 2, 'CLOSED': 3};
      states.forEach((name, value) {
        constructor.put(name, value);
        proto.put(name, value);
      });
      JsWebSocket self(Object? value) {
        if (value is JsWebSocket) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      vm.accessor(proto, 'url', (thisValue, _) => self(thisValue).url);
      vm.accessor(
        proto,
        'readyState',
        (thisValue, _) => self(thisValue).readyState,
      );
      vm.accessor(proto, 'bufferedAmount', (_, _) => 0);
      vm.accessor(proto, 'extensions', (_, _) => '');
      vm.accessor(
        proto,
        'protocol',
        (thisValue, _) => self(thisValue).protocol,
      );
      vm.accessor(
        proto,
        'binaryType',
        (thisValue, _) => self(thisValue).binaryType,
        (thisValue, args) {
          final value = vm.toStringValue(argAt(args, 0));
          if (value == 'blob' || value == 'arraybuffer') {
            self(thisValue).binaryType = value;
          }
          return undefined;
        },
      );
      vm.method(proto, 'send', (thisValue, args) {
        final socket = self(thisValue);
        if (socket.readyState == 0) {
          vm.throwError(
            'InvalidStateError',
            "Failed to execute 'send' on 'WebSocket': Still in CONNECTING state.",
          );
        }
        if (socket.readyState != 1) return undefined;
        final payload = argAt(args, 0);
        switch (payload) {
          case final String text:
            socket.socket?.send(text);
          case final JsBlob blob:
            socket.socket?.send(blob.bytes);
          default:
            final bytes = vm.bytesOfBinary(payload);
            if (bytes != null) {
              socket.socket?.send(Uint8List.fromList(bytes));
            } else {
              socket.socket?.send(vm.toStringValue(payload));
            }
        }
        return undefined;
      }, arity: 1);
      vm.method(proto, 'close', (thisValue, args) {
        final socket = self(thisValue);
        if (socket.readyState >= 2) return undefined;
        final code = switch (argAt(args, 0)) {
          final num value => value.toInt(),
          _ => null,
        };
        final reason = switch (argAt(args, 1)) {
          final String text => text,
          _ => null,
        };
        if (socket.readyState == 0) {
          socket.readyState = 3;
          targets.fire(socket, 'error');
          targets.fire(
            socket,
            'close',
            eventClass: 'CloseEvent',
            properties: {'wasClean': false, 'code': 1006, 'reason': ''},
          );
          return undefined;
        }
        socket.readyState = 2;
        socket.socket?.close(code, reason);
        return undefined;
      });
      proto.put('@@toStringTag', 'WebSocket');
    });
  }

  void _connect(JsWebSocket socket, List<String> protocols) {
    final connector = window.socketConnector;
    if (connector == null) {
      ctx.schedule?.call(() => _fail(socket), 0);
      return;
    }
    connector(socket.url, protocols).then(
      (host) {
        window.runLater?.call(() {
          if (socket.readyState != 0) {
            host.close();
            return;
          }
          socket
            ..socket = host
            ..readyState = 1
            ..protocol = host.protocol;
          host.listen(
            onMessage: (message) => window.runLater?.call(() {
              if (socket.readyState != 1 && socket.readyState != 2) return;
              final Object? payload;
              if (message is String) {
                payload = message;
              } else if (message is Uint8List) {
                payload = switch (socket.binaryType) {
                  'arraybuffer' => vm.newArrayBuffer(message),
                  _ => data.newBlob(message, ''),
                };
              } else {
                payload = '$message';
              }
              targets.fire(
                socket,
                'message',
                eventClass: 'MessageEvent',
                properties: {
                  'data': payload,
                  'origin': _origin(socket.url),
                  'lastEventId': '',
                  'source': null,
                },
              );
            }),
            onClose: (code, reason) => window.runLater?.call(() {
              if (socket.readyState == 3) return;
              final clean = socket.readyState == 2 || code == 1000;
              socket.readyState = 3;
              targets.fire(
                socket,
                'close',
                eventClass: 'CloseEvent',
                properties: {
                  'wasClean': clean,
                  'code': code ?? 1005,
                  'reason': reason ?? '',
                },
              );
            }),
            onError: () => window.runLater?.call(() => _fail(socket)),
          );
          targets.fire(socket, 'open');
        });
      },
      onError: (Object error) {
        window.runLater?.call(() => _fail(socket));
      },
    );
  }
}
