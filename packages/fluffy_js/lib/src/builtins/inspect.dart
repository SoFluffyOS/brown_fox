import 'package:fluffy_js/src/builtins/proxy.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/rope.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Hook for host objects (DOM nodes) to describe themselves.
typedef HostInspector = String? Function(JsObject object);

extension Inspect on Interpreter {
  /// Formats [value] like a developer console does.
  String inspect(
    Object? value, {
    int depth = 2,
    bool top = true,
    HostInspector? host,
  }) {
    return _inspect(value, depth, top, <JsObject>[], host ?? hostInspector);
  }

  String _inspect(
    Object? value,
    int depth,
    bool top,
    List<JsObject> seen,
    HostInspector? host,
  ) {
    if (value is String) {
      if (top) return value;
      return _quote(value);
    }
    if (value is num) return numberToString(value);
    if (value == null) return 'null';
    if (value is bool) return '$value';
    if (value is BigInt) return '${value}n';
    if (identical(value, undefined)) return 'undefined';
    if (value is JsProxy) {
      return _inspect(value.target, depth, top, seen, host);
    }
    if (value is! JsObject) return '$value';
    if (seen.contains(value)) return '[Circular]';
    if (value is JsFunction) {
      final name = value.name;
      final prefix = switch (value is JsClosure &&
          value.template.kind.name == 'constructor') {
        true => '[class $name]',
        false => '[Function${name.isEmpty ? ' (anonymous)' : ': $name'}]',
      };
      return prefix;
    }
    final custom = host?.call(value);
    if (custom != null) return custom;
    if (value is JsErrorObject) {
      final stack = value.lookup('stack');
      if (stack is String && stack.isNotEmpty) return stack;
      return '${toStringValue(getProp(value, 'name'))}: ${toStringValue(getProp(value, 'message'))}';
    }
    if (value is JsRegExp) return '/${value.source}/${value.flags}';
    if (value is JsDate) {
      return DateTime.fromMillisecondsSinceEpoch(
        value.millis.toInt(),
        isUtc: true,
      ).toIso8601String();
    }
    if (value is JsPromise) {
      final state = switch (value.state) {
        0 => '<pending>',
        1 => _inspect(value.value, depth - 1, false, seen, host),
        _ =>
          '<rejected> ${_inspect(value.value, depth - 1, false, seen, host)}',
      };
      return 'Promise { $state }';
    }
    if (depth < 0) {
      return switch (value) {
        JsArray() => '[Array]',
        _ => '[Object]',
      };
    }
    seen.add(value);
    final String result;
    if (value is JsArray) {
      final items = <String>[];
      var emptyRun = 0;
      void flushEmpty() {
        if (emptyRun == 0) return;
        items.add(
          '<$emptyRun empty ${emptyRun == 1 ? 'item' : 'items'}>',
        );
        emptyRun = 0;
      }

      for (final item in value.list) {
        if (identical(item, hole)) {
          emptyRun++;
          continue;
        }
        flushEmpty();
        items.add(_inspect(item, depth - 1, false, seen, host));
      }
      flushEmpty();
      result = _wrap('[', ']', items, value.list.length > 6);
    } else if (value is JsTypedArray) {
      final items = [
        for (final item in value.values)
          switch (item) {
            final BigInt big => '${big}n',
            final num number => numberToString(number),
            _ => '$item',
          },
      ];
      result =
          '${value.kind.jsName}(${value.length}) '
          '${_wrap('[', ']', items, value.length > 6)}';
    } else if (value is JsArrayBuffer) {
      result = 'ArrayBuffer { byteLength: ${value.data.length} }';
    } else if (value is JsMap) {
      final items = [
        for (final entry in value.entries.entries)
          '${_inspect(entry.key, depth - 1, false, seen, host)} => ${_inspect(entry.value, depth - 1, false, seen, host)}',
      ];
      result = 'Map(${value.entries.length}) ${_wrap('{', '}', items, false)}';
    } else if (value is JsSet) {
      final items = [
        for (final item in value.items)
          _inspect(item, depth - 1, false, seen, host),
      ];
      result = 'Set(${value.items.length}) ${_wrap('{', '}', items, false)}';
    } else {
      final keys = value.ownKeys();
      final items = <String>[];
      for (final key in keys) {
        final raw = switch (value.rawOwn(key)) {
          final JsRope rope => rope.flatten(),
          final RopeProperty held => held.rope.flatten(),
          final stored => stored,
        };
        final shown = switch (raw) {
          final Accessor accessor => switch ((
            accessor.getter,
            accessor.setter,
          )) {
            (null, _) => '[Setter]',
            (_, null) => '[Getter]',
            _ => '[Getter/Setter]',
          },
          _ => _inspect(raw, depth - 1, false, seen, host),
        };
        items.add('${_key(key)}: $shown');
      }
      final constructorName = _constructorName(value);
      final prefix = switch (constructorName) {
        'Object' || '' => '',
        final name => '$name ',
      };
      result = switch (items.isEmpty) {
        true => '$prefix{}',
        false => '$prefix${_wrap('{', '}', items, false)}',
      };
    }
    seen.removeLast();
    return result;
  }

  String _constructorName(JsObject value) {
    final constructor = value.proto?.lookup('constructor');
    if (constructor is JsFunction) return constructor.name;
    return '';
  }

  String _wrap(String open, String close, List<String> items, bool multiline) {
    if (items.isEmpty) return '$open$close';
    final single = '$open ${items.join(', ')} $close';
    if (single.length <= 72 && !single.contains('\n') && !multiline) {
      return single;
    }
    if (single.length <= 72 && !single.contains('\n')) return single;
    final indented = items
        .map((item) => '  ${item.replaceAll('\n', '\n  ')}')
        .join(',\n');
    return '$open\n$indented\n$close';
  }

  static final RegExp _identifier = RegExp(r'^[A-Za-z_$][\w$]*$');

  String _key(String key) {
    if (_identifier.hasMatch(key)) return key;
    return _quote(key);
  }

  String _quote(String text) {
    final hasSingle = text.contains("'");
    final quote = switch (hasSingle && !text.contains('"')) {
      true => '"',
      false => "'",
    };
    final escaped = text
        .replaceAll('\\', '\\\\')
        .replaceAll('\n', '\\n')
        .replaceAll(quote, '\\$quote');
    return '$quote$escaped$quote';
  }

  /// Applies `%s`, `%d`, `%i`, `%f`, `%o`, `%O`, `%j` in [args], as `console.log` does.
  String formatLog(List<Object?> args) {
    if (args.isEmpty) return '';
    final first = args.first;
    var index = 1;
    final buffer = StringBuffer();
    if (first is String && first.contains('%') && args.length > 1) {
      var cursor = 0;
      while (cursor < first.length) {
        final char = first[cursor];
        if (char != '%' || cursor + 1 >= first.length) {
          buffer.write(char);
          cursor++;
          continue;
        }
        final spec = first[cursor + 1];
        if (spec == '%') {
          buffer.write('%');
          cursor += 2;
          continue;
        }
        if ('sdifoOjc'.contains(spec) && index < args.length) {
          final argument = args[index++];
          buffer.write(switch (spec) {
            's' =>
              argument is String
                  ? argument
                  : inspect(argument, depth: 1, top: false),
            'd' || 'i' => numberToString(
              spec == 'i' ? toInteger(argument) : toNumber(argument),
            ),
            'f' => numberToString(toNumber(argument)),
            'c' => '',
            _ => inspect(argument, top: false),
          });
          cursor += 2;
          continue;
        }
        buffer.write(char);
        cursor++;
      }
    } else {
      buffer.write(inspect(first));
    }
    for (; index < args.length; index++) {
      buffer.write(' ');
      buffer.write(inspect(args[index]));
    }
    return buffer.toString();
  }
}
