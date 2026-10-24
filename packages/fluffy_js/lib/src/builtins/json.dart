import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/json_text.dart';
import 'package:fluffy_js/src/builtins/proxy.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension JsonBuiltins on Interpreter {
  void installJson() {
    final json = newObject();
    globalObject.put('JSON', json);
    json.put('@@toStringTag', 'JSON');
    method2(json, 'parse', (_, first, second) {
      final text = toStringValue(first);
      final reviver = second;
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
      final holder = switch (function) {
        null => null,
        _ => (newObject()..put('', value)),
      };
      final writer = _JsonWriter(this, indent, allowed, function);
      final prepared = writer.prepare(holder, '', value);
      if (!writer.isWritable(prepared)) return undefined;
      writer.write(prepared, '');
      return writer.out.toString();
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
    return call2(reviver, holder, key, value);
  }
}

/// Writes the JSON text of a value into one buffer.
final class _JsonWriter {
  _JsonWriter(this.vm, this.indent, this.allowed, this.replacer);

  final Interpreter vm;
  final String indent;
  final Set<String>? allowed;
  final JsFunction? replacer;
  final JsonText out = JsonText();
  final List<JsObject> _open = [];

  /// The value of [holder]'s property [key] after `toJSON` and the replacer
  /// had their say. [key] is an index or a name; it becomes a string only
  /// when one of them needs it.
  Object? prepare(JsObject? holder, Object key, Object? initial) {
    var value = initial;
    if (value is JsObject) {
      final toJson = value.lookup('toJSON');
      if (toJson is JsFunction) value = vm.call1(toJson, value, '$key');
    }
    final callback = replacer;
    if (callback != null) value = vm.call2(callback, holder, '$key', value);
    if (value is JsHostObject && value.data != null) return value.data;
    return value;
  }

  /// Whether [value], once prepared, has a JSON form: `undefined`, functions
  /// and symbols have none.
  bool isWritable(Object? value) {
    if (identical(value, undefined) || value is JsFunction) return false;
    return value == null ||
        value is bool ||
        value is num ||
        value is String ||
        value is BigInt ||
        value is JsObject;
  }

  void write(Object? value, String current) {
    switch (value) {
      case null:
        out.write('null');
      case final bool flag:
        out.write(switch (flag) {
          true => 'true',
          false => 'false',
        });
      case final num number:
        switch (number.isNaN || number.isInfinite) {
          case true:
            out.write('null');
          case false:
            out.write(numberToString(number));
        }
      case final String text:
        _quote(text);
      case BigInt():
        vm.throwError('TypeError', 'Do not know how to serialize a BigInt');
      case final JsObject object:
        _writeObject(object, current);
    }
  }

  void _line(String indentation) {
    out
      ..write('\n')
      ..write(indentation);
  }

  void _writeObject(JsObject value, String current) {
    for (var index = 0; index < _open.length; index++) {
      if (identical(_open[index], value)) {
        vm.throwError('TypeError', 'Converting circular structure to JSON');
      }
    }
    _open.add(value);
    final pretty = indent.isNotEmpty;
    final inner = switch (pretty) {
      true => '$current$indent',
      false => current,
    };
    if (value is JsArray || vm.unwrapProxy(value) is JsArray) {
      final length = switch (value) {
        final JsArray array => array.list.length,
        _ => vm.toInteger(vm.getProp(value, 'length')),
      };
      out.write('[');
      for (var index = 0; index < length; index++) {
        if (index > 0) out.write(',');
        if (pretty) _line(inner);
        final element = prepare(value, index, vm.getElem(value, index));
        switch (isWritable(element)) {
          case true:
            write(element, inner);
          case false:
            out.write('null');
        }
      }
      if (pretty && length > 0) _line(current);
      out.write(']');
    } else if (value is JsMap || value is JsSet) {
      out.write('{}');
    } else {
      out.write('{');
      var any = false;
      for (final name in value.ownKeys()) {
        final filter = allowed;
        if (filter != null && !filter.contains(name)) continue;
        final property = prepare(value, name, vm.getProp(value, name));
        if (!isWritable(property)) continue;
        if (any) out.write(',');
        any = true;
        if (pretty) _line(inner);
        _quote(name);
        out.write(':');
        if (pretty) out.write(' ');
        write(property, inner);
      }
      if (pretty && any) _line(current);
      out.write('}');
    }
    _open.removeLast();
  }

  void _quote(String text) {
    final length = text.length;
    var plain = true;
    for (var index = 0; index < length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit < 0x20 ||
          unit == 0x22 ||
          unit == 0x5C ||
          unit >= 0xD800 && unit <= 0xDFFF) {
        plain = false;
        break;
      }
    }
    out.writeCharCode(0x22);
    if (plain) {
      out
        ..write(text)
        ..writeCharCode(0x22);
      return;
    }
    for (var index = 0; index < length; index++) {
      final unit = text.codeUnitAt(index);
      switch (unit) {
        case 0x22:
          out.write(r'\"');
        case 0x5C:
          out.write(r'\\');
        case 0x08:
          out.write(r'\b');
        case 0x0C:
          out.write(r'\f');
        case 0x0A:
          out.write(r'\n');
        case 0x0D:
          out.write(r'\r');
        case 0x09:
          out.write(r'\t');
        case >= 0xD800 && <= 0xDBFF:
          // A lone surrogate is written as an escape so the output stays
          // well-formed; a pair is copied through.
          final next = switch (index + 1 < length) {
            true => text.codeUnitAt(index + 1),
            false => 0,
          };
          final paired = next >= 0xDC00 && next <= 0xDFFF;
          if (paired) {
            out
              ..writeCharCode(unit)
              ..writeCharCode(next);
            index++;
            continue;
          }
          out.write('\\u${unit.toRadixString(16)}');
        case >= 0xDC00 && <= 0xDFFF:
          out.write('\\u${unit.toRadixString(16)}');
        default:
          if (unit < 0x20) {
            out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
          } else {
            out.writeCharCode(unit);
          }
      }
    }
    out.write('"');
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
    switch (text.codeUnitAt(_index)) {
      case 0x7B:
        return _object();
      case 0x5B:
        return _array();
      case 0x22:
        return _string();
      case 0x74:
        return _literal('true', true);
      case 0x66:
        return _literal('false', false);
      case 0x6E:
        return _literal('null', null);
      case 0x2D || >= 0x30 && <= 0x39:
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
    final start = _index;
    var index = start;
    final length = text.length;
    final negative = text.codeUnitAt(index) == 0x2D;
    if (negative) index++;
    final digitsFrom = index;
    var whole = 0;
    if (index < length && text.codeUnitAt(index) == 0x30) {
      index++;
    } else {
      while (index < length) {
        final unit = text.codeUnitAt(index);
        if (unit < 0x30 || unit > 0x39) break;
        whole = whole * 10 + (unit - 0x30);
        index++;
      }
    }
    if (index == digitsFrom) _fail();
    final digits = index - digitsFrom;
    var simple = true;
    if (index + 1 < length &&
        text.codeUnitAt(index) == 0x2E &&
        _isDigit(text.codeUnitAt(index + 1))) {
      simple = false;
      index += 2;
      while (index < length && _isDigit(text.codeUnitAt(index))) {
        index++;
      }
    }
    if (index < length && (text.codeUnitAt(index) | 0x20) == 0x65) {
      var probe = index + 1;
      if (probe < length &&
          (text.codeUnitAt(probe) == 0x2B || text.codeUnitAt(probe) == 0x2D)) {
        probe++;
      }
      if (probe < length && _isDigit(text.codeUnitAt(probe))) {
        simple = false;
        index = probe + 1;
        while (index < length && _isDigit(text.codeUnitAt(index))) {
          index++;
        }
      }
    }
    _index = index;
    if (simple && digits <= 15) {
      if (negative && whole == 0) return -0.0;
      return switch (negative) {
        true => -whole,
        false => whole,
      };
    }
    final parsed = vm.stringToNumber(text.substring(start, index));
    // Past 2^53 a number is a double, which whole digits do not say.
    if (parsed is int && parsed.abs() > 0x20000000000000) {
      return parsed.toDouble();
    }
    return parsed;
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  /// The code unit at [index], or -1 past the end.
  int _at(int index) => switch (index < text.length) {
    true => text.codeUnitAt(index),
    false => -1,
  };

  /// Keys seen so far by a hash of their text, so the objects of an array
  /// share their key strings, whose hash codes are then computed once.
  final List<String?> _keys = List<String?>.filled(64, null);

  /// An object key, the same string as an earlier equal key when there was
  /// one.
  String _key() {
    final start = _index + 1;
    final length = text.length;
    var hash = 0;
    var scan = start;
    while (scan < length) {
      final unit = text.codeUnitAt(scan);
      if (unit == 0x22 || unit == 0x5C || unit < 0x20) break;
      hash = (hash * 31 + unit) & 0x3FFFFFFF;
      scan++;
    }
    final plain = scan < length && text.codeUnitAt(scan) == 0x22;
    if (!plain) return _string();
    final slot = (hash ^ (hash >> 7)) & 63;
    final known = _keys[slot];
    final size = scan - start;
    if (known != null &&
        known.length == size &&
        text.startsWith(known, start)) {
      _index = scan + 1;
      return known;
    }
    final key = text.substring(start, scan);
    _keys[slot] = key;
    _index = scan + 1;
    return key;
  }

  String _string() {
    _index++;
    final start = _index;
    final length = text.length;
    var scan = start;
    while (scan < length) {
      final unit = text.codeUnitAt(scan);
      if (unit == 0x22) {
        _index = scan + 1;
        return text.substring(start, scan);
      }
      if (unit == 0x5C || unit < 0x20) break;
      scan++;
    }
    _index = scan;
    if (scan >= length || text.codeUnitAt(scan) < 0x20) _fail();
    return _escapedString(start);
  }

  /// The slow path of [_string] for text with escapes, from the code unit
  /// [start] after the opening quote.
  String _escapedString(int start) {
    final buffer = StringBuffer(text.substring(start, _index));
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
    if (_at(_index) == 0x5D) {
      _index++;
      return JsArray.wide(vm.arrayProto, items);
    }
    while (true) {
      items.add(_value());
      _space();
      switch (_at(_index)) {
        case 0x2C:
          _index++;
        case 0x5D:
          _index++;
          return JsArray.wide(vm.arrayProto, items);
        default:
          _fail();
      }
    }
  }

  Object? _object() {
    _index++;
    final object = vm.newObject();
    _space();
    if (_at(_index) == 0x7D) {
      _index++;
      return object;
    }
    while (true) {
      _space();
      if (_at(_index) != 0x22) _fail();
      final key = _key();
      _space();
      if (_at(_index) != 0x3A) _fail();
      _index++;
      object.putComputed(key, _value());
      _space();
      switch (_at(_index)) {
        case 0x2C:
          _index++;
        case 0x7D:
          _index++;
          return object;
        default:
          _fail();
      }
    }
  }
}
