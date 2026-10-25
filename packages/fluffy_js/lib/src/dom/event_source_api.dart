import 'dart:convert';

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/network_fetch.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A server-sent events connection.
final class JsEventSource extends JsEventTarget {
  JsEventSource(super.proto, this.url, this.withCredentials);

  final String url;
  final bool withCredentials;

  /// 0 connecting, 1 open, 2 closed.
  var readyState = 0;
  var lastEventId = '';
  var retry = 3000;

  /// Bumped when the connection restarts or closes, so a task that belongs to
  /// an earlier attempt knows to stop.
  var attempt = 0;

  @override
  String get className => 'EventSource';
}

/// `EventSource`. The connection reads one response at a time through the
/// page's `fetch` handler, delivers its events one task apiece, then
/// reconnects after the stream's `retry` delay, as a browser does when a
/// server closes the stream.
final class EventSourceApi {
  EventSourceApi(this.ctx, this.targets, this.fetch);

  final DomContext ctx;
  final EventTargets targets;
  final FetchApi fetch;

  late final JsObject proto;

  Interpreter get vm => ctx.vm;

  void install() {
    proto = JsObject(targets.proto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'EventSource',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'EventSource': Please use the 'new' operator, this DOM object constructor cannot be called as a function.",
      ),
      _construct,
      arity: 1,
    );
    vm.fillOnFirstUse([proto, constructor], () {
      constructor.nonEnumerable = {...?constructor.nonEnumerable, 'prototype'};
      const states = {'CONNECTING': 0, 'OPEN': 1, 'CLOSED': 2};
      states.forEach((name, value) {
        constructor.put(name, value);
        proto.put(name, value);
      });
      proto.nonEnumerable = {...?proto.nonEnumerable, ...states.keys};
      JsEventSource self(Object? value) {
        if (value is JsEventSource) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      vm.accessor(proto, 'url', (thisValue, _) => self(thisValue).url);
      vm.accessor(
        proto,
        'withCredentials',
        (thisValue, _) => self(thisValue).withCredentials,
      );
      vm.accessor(
        proto,
        'readyState',
        (thisValue, _) => self(thisValue).readyState,
      );
      vm.method(proto, 'close', (thisValue, _) {
        final source = self(thisValue);
        source.readyState = 2;
        source.attempt++;
        return undefined;
      });
      proto.put('@@toStringTag', 'EventSource');
      proto.nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
    });
  }

  Object? _construct(List<Object?> args, JsObject target) {
    if (args.isEmpty) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'EventSource': 1 argument required, but only 0 present.",
      );
    }
    final options = argAt(args, 1);
    final withCredentials = switch (options) {
      final JsObject object => vm.toBoolean(
        vm.getProp(object, 'withCredentials'),
      ),
      _ => false,
    };
    final source = JsEventSource(
      vm.prototypeFor(target, proto),
      _resolve(vm.toStringValue(args[0])),
      withCredentials,
    );
    ctx.schedule?.call(() => _connect(source), 0);
    return source;
  }

  // ───────────── connection ─────────────

  void _connect(JsEventSource source) {
    if (source.readyState == 2) return;
    final attempt = ++source.attempt;
    source.readyState = 0;
    final headers = vm.newObject()
      ..put('Accept', 'text/event-stream')
      ..put('Cache-Control', 'no-cache');
    if (source.lastEventId.isNotEmpty) {
      headers.put('Last-Event-ID', source.lastEventId);
    }
    final init = vm.newObject()..put('headers', headers);
    final promise = fetch.fetch(source.url, init);
    vm.promiseThen(
      promise,
      vm.makeNative('', (_, values) {
        if (attempt != source.attempt) return undefined;
        final response = argAt(values, 0);
        if (response is JsResponse) _open(source, response, attempt);
        return undefined;
      }),
      vm.makeNative('', (_, _) {
        if (attempt == source.attempt) _drop(source, attempt);
        return undefined;
      }),
    );
  }

  void _fail(JsEventSource source) {
    source.readyState = 2;
    source.attempt++;
    targets.fire(source, 'error');
  }

  /// The connection ended without being closed: report it and try again.
  void _drop(JsEventSource source, int attempt) {
    if (source.readyState == 2 || attempt != source.attempt) return;
    source.readyState = 0;
    targets.fire(source, 'error');
    if (source.readyState == 2) return;
    ctx.schedule?.call(() {
      if (attempt == source.attempt) _connect(source);
    }, source.retry);
  }

  void _open(JsEventSource source, JsResponse response, int attempt) {
    final type = (response.headers.get('content-type') ?? '').toLowerCase();
    final accepted =
        response.status == 200 && type.startsWith('text/event-stream');
    if (!accepted) {
      _fail(source);
      return;
    }
    source.readyState = 1;
    targets.fire(source, 'open');
    final events = _parse(
      source,
      utf8.decode(response.bytes, allowMalformed: true),
    );
    _deliver(source, events, 0, attempt);
  }

  /// Hands out the parsed events one task at a time, then ends the stream.
  void _deliver(
    JsEventSource source,
    List<({String type, String data, String id})> events,
    int index,
    int attempt,
  ) {
    ctx.schedule?.call(() {
      if (attempt != source.attempt || source.readyState == 2) return;
      if (index >= events.length) {
        _drop(source, attempt);
        return;
      }
      final event = events[index];
      if (event.id.isNotEmpty) source.lastEventId = event.id;
      targets.fire(
        source,
        event.type,
        eventClass: 'MessageEvent',
        properties: {
          'data': event.data,
          'origin': _origin(source.url),
          'lastEventId': source.lastEventId,
          'source': null,
          'ports': vm.newArray(),
        },
      );
      _deliver(source, events, index + 1, attempt);
    }, 0);
  }

  /// [url] made absolute against the page's address.
  String _resolve(String url) {
    final base = Uri.tryParse(ctx.baseUrl);
    final target = Uri.tryParse(url);
    if (base == null || target == null || !base.hasAuthority) return url;
    return base.resolveUri(target).toString();
  }

  String _origin(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) return '';
    return '${uri.scheme}://${uri.authority}';
  }

  /// The events of an event stream, applying `retry` and `id` fields to
  /// [source] as they are met.
  List<({String type, String data, String id})> _parse(
    JsEventSource source,
    String text,
  ) {
    final events = <({String type, String data, String id})>[];
    final body = switch (text.startsWith('﻿')) {
      true => text.substring(1),
      false => text,
    };
    var data = <String>[];
    var type = '';
    var id = '';
    var sawData = false;
    for (final line in body.split(RegExp(r'\r\n|\n|\r'))) {
      if (line.isEmpty) {
        if (sawData) {
          events.add((
            type: switch (type.isEmpty) {
              true => 'message',
              false => type,
            },
            data: data.join('\n'),
            id: id,
          ));
        }
        data = [];
        type = '';
        sawData = false;
        continue;
      }
      if (line.startsWith(':')) continue;
      final colon = line.indexOf(':');
      final field = switch (colon < 0) {
        true => line,
        false => line.substring(0, colon),
      };
      var value = switch (colon < 0) {
        true => '',
        false => line.substring(colon + 1),
      };
      if (value.startsWith(' ')) value = value.substring(1);
      switch (field) {
        case 'data':
          data.add(value);
          sawData = true;
        case 'event':
          type = value;
        case 'id':
          if (!value.contains('\u0000')) id = value;
        case 'retry':
          final milliseconds = int.tryParse(value);
          if (milliseconds != null) source.retry = milliseconds;
      }
    }
    return events;
  }
}
