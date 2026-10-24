import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/proxy.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension JsonBuiltins on Interpreter {
  void installJson() {
    final json = newObject();
    globalObject.put('JSON', json);
    json.put('@@toStringTag', 'JSON');
    method(json, 'parse', (_, args) {
      final text = toStringValue(argAt(args, 0));
      final reviver = argAt(args, 1);
      final parser = _JsonParser(this, text);
      final value = parser.parse();
      if (reviver is JsFunction) {
        final holder = newObject();
        holder.put('', value);
        return _revive(holder, '', reviver);
      }
      return value;
    }, arity: 2);
    method(json, 'stringify', (_, args) {
      final value = argAt(args, 0);
      final replacer = argAt(args, 1);
      final space = argAt(args, 2);
      final indent = switch (space) {
        final num count => ' ' * count.toInt().clamp(0, 10),
        final String text => text.length > 10 ? text.substring(0, 10) : text,
        _ => '',
      };
      final allowed = switch (replacer) {
        final JsArray list => list.list.map(toStringValue).toSet(),
        _ => null,
      };
      final function = switch (replacer) {
        final JsFunction callback => callback,
        _ => null,
      };
      final holder = newObject();
      holder.put('', value);
      final result = _stringify(
        holder,
        '',
        value,
        indent,
        '',
        allowed,
        function,
        <JsObject>[],
      );
      return result ?? undefined;
    }, arity: 3);
  }

  Object? _revive(JsObject holder, String key, JsFunction reviver) {
    final value = getProp(holder, key);
    if (value is JsArray) {
      for (var index = 0; index < value.list.length; index++) {
        final revived = _revive(value, '$index', reviver);
        if (identical(revived, undefined)) {
          value.list[index] = undefined;
        } else {
          value.list[index] = revived;
        }
      }
    } else if (value is JsObject) {
      for (final name in value.ownKeys()) {
        final revived = _revive(value, name, reviver);
        if (identical(revived, undefined)) {
          value.delete(name);
        } else {
          value.put(name, revived);
        }
      }
    }
    return callFunction(reviver, holder, [key, value]);
  }

  String? _stringify(
    JsObject holder,
    String key,
    Object? initial,
    String indent,
    String current,
    Set<String>? allowed,
    JsFunction? replacer,
    List<JsObject> stack,
  ) {
    var value = initial;
    if (value is JsObject) {
      final toJson = value.lookup('toJSON');
      if (toJson is JsFunction) value = callFunction(toJson, value, [key]);
    }
    if (replacer != null) value = callFunction(replacer, holder, [key, value]);
    if (value is JsHostObject && value.data != null) value = value.data;
    if (value == null) return 'null';
    if (value is bool) return '$value';
    if (value is num) {
      return switch (value.isNaN || value.isInfinite) {
        true => 'null',
        false => numberToString(value),
      };
    }
    if (value is String) return _quote(value);
    if (value is BigInt) {
      throwError('TypeError', 'Do not know how to serialize a BigInt');
    }
    if (identical(value, undefined) || value is JsFunction) return null;
    if (value is! JsObject) return null;
    if (stack.contains(value)) {
      throwError('TypeError', 'Converting circular structure to JSON');
    }
    stack.add(value);
    final inner = '$current$indent';
    final parts = <String>[];
    String result;
    if (value is JsArray || unwrapProxy(value) is JsArray) {
      final length = switch (value) {
        final JsArray array => array.list.length,
        _ => toInteger(getProp(value, 'length')),
      };
      for (var index = 0; index < length; index++) {
        parts.add(
          _stringify(
                value,
                '$index',
                getElem(value, index),
                indent,
                inner,
                allowed,
                replacer,
                stack,
              ) ??
              'null',
        );
      }
      if (parts.isEmpty) {
        result = '[]';
      } else if (indent.isEmpty) {
        result = '[${parts.join(',')}]';
      } else {
        result = '[\n$inner${parts.join(',\n$inner')}\n$current]';
      }
    } else if (value is JsMap || value is JsSet) {
      result = '{}';
    } else {
      for (final name in value.ownKeys()) {
        if (allowed != null && !allowed.contains(name)) continue;
        final text = _stringify(
          value,
          name,
          getProp(value, name),
          indent,
          inner,
          allowed,
          replacer,
          stack,
        );
        if (text == null) continue;
        parts.add('${_quote(name)}:${indent.isEmpty ? '' : ' '}$text');
      }
      if (parts.isEmpty) {
        result = '{}';
      } else if (indent.isEmpty) {
        result = '{${parts.join(',')}}';
      } else {
        result = '{\n$inner${parts.join(',\n$inner')}\n$current}';
      }
    }
    stack.removeLast();
    return result;
  }

  String _quote(String text) {
    final buffer = StringBuffer('"');
    final units = text.codeUnits;
    for (var index = 0; index < units.length; index++) {
      final unit = units[index];
      switch (unit) {
        case 0x22:
          buffer.write(r'\"');
        case 0x5C:
          buffer.write(r'\\');
        case 0x08:
          buffer.write(r'\b');
        case 0x0C:
          buffer.write(r'\f');
        case 0x0A:
          buffer.write(r'\n');
        case 0x0D:
          buffer.write(r'\r');
        case 0x09:
          buffer.write(r'\t');
        case >= 0xD800 && <= 0xDBFF:
          // A lone surrogate is written as an escape so the output stays
          // well-formed; a pair is copied through.
          final next = switch (index + 1 < units.length) {
            true => units[index + 1],
            false => 0,
          };
          final paired = next >= 0xDC00 && next <= 0xDFFF;
          if (paired) {
            buffer
              ..writeCharCode(unit)
              ..writeCharCode(next);
            index++;
            continue;
          }
          buffer.write('\\u${unit.toRadixString(16)}');
        case >= 0xDC00 && <= 0xDFFF:
          buffer.write('\\u${unit.toRadixString(16)}');
        default:
          if (unit < 0x20) {
            buffer.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
          } else {
            buffer.writeCharCode(unit);
          }
      }
    }
    buffer.write('"');
    return buffer.toString();
  }
}

final class _JsonParser {
  _JsonParser(this.vm, this.text);

  final Interpreter vm;
  final String text;
  var _index = 0;

  Object? parse() {
    final value = _value();
    _space();
    if (_index < text.length) _fail();
    return value;
  }

  Never _fail() {
    final shown = switch (_index >= text.length) {
      true => 'end of JSON input',
      false => "token '${text[_index]}' at position $_index",
    };
    vm.throwError('SyntaxError', 'Unexpected $shown');
  }

  void _space() {
    while (_index < text.length) {
      final unit = text.codeUnitAt(_index);
      if (unit == 0x20 || unit == 0x0A || unit == 0x0D || unit == 0x09) {
        _index++;
      } else {
        return;
      }
    }
  }

  Object? _value() {
    _space();
    if (_index >= text.length) _fail();
    final char = text[_index];
    switch (char) {
      case '{':
        return _object();
      case '[':
        return _array();
      case '"':
        return _string();
      case 't':
        return _literal('true', true);
      case 'f':
        return _literal('false', false);
      case 'n':
        return _literal('null', null);
    }
    if (char == '-' ||
        (char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39)) {
      return _number();
    }
    _fail();
  }

  Object? _literal(String word, Object? value) {
    if (!text.startsWith(word, _index)) _fail();
    _index += word.length;
    return value;
  }

  Object? _number() {
    final match = RegExp(
      r'-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?',
    ).matchAsPrefix(text, _index);
    if (match == null) _fail();
    _index = match.end;
    return vm.stringToNumber(match.group(0) ?? '0');
  }

  String _string() {
    _index++;
    final buffer = StringBuffer();
    while (_index < text.length) {
      final unit = text.codeUnitAt(_index++);
      if (unit == 0x22) return buffer.toString();
      if (unit < 0x20) {
        _index--;
        _fail();
      }
      if (unit != 0x5C) {
        buffer.writeCharCode(unit);
        continue;
      }
      if (_index >= text.length) _fail();
      final escape = text[_index++];
      switch (escape) {
        case '"' || '\\' || '/':
          buffer.write(escape);
        case 'b':
          buffer.write('\b');
        case 'f':
          buffer.write('\f');
        case 'n':
          buffer.write('\n');
        case 'r':
          buffer.write('\r');
        case 't':
          buffer.write('\t');
        case 'u':
          if (_index + 4 > text.length) _fail();
          final code = int.tryParse(
            text.substring(_index, _index + 4),
            radix: 16,
          );
          if (code == null) _fail();
          buffer.writeCharCode(code);
          _index += 4;
        default:
          _index--;
          _fail();
      }
    }
    _fail();
  }

  Object? _array() {
    _index++;
    final items = <Object?>[];
    _space();
    if (_index < text.length && text[_index] == ']') {
      _index++;
      return vm.newArray(items);
    }
    while (true) {
      items.add(_value());
      _space();
      if (_index >= text.length) _fail();
      if (text[_index] == ',') {
        _index++;
        continue;
      }
      if (text[_index] == ']') {
        _index++;
        return vm.newArray(items);
      }
      _fail();
    }
  }

  Object? _object() {
    _index++;
    final object = vm.newObject();
    _space();
    if (_index < text.length && text[_index] == '}') {
      _index++;
      return object;
    }
    while (true) {
      _space();
      if (_index >= text.length || text[_index] != '"') _fail();
      final key = _string();
      _space();
      if (_index >= text.length || text[_index] != ':') _fail();
      _index++;
      object.put(key, _value());
      _space();
      if (_index >= text.length) _fail();
      if (text[_index] == ',') {
        _index++;
        continue;
      }
      if (text[_index] == '}') {
        _index++;
        return object;
      }
      _fail();
    }
  }
}
