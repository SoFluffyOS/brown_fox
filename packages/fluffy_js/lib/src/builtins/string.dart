import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/regexp.dart';
import 'package:fluffy_js/src/builtins/string_case.dart';
import 'package:fluffy_js/src/builtins/unicode_normalization.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension StringBuiltins on Interpreter {
  void installString() {
    final constructor = defineConstructor(
      'String',
      stringProto,
      (_, args) {
        if (args.isEmpty) return '';
        final value = args.first;
        // `String(symbol)` is the one conversion of a symbol that is allowed.
        if (value is JsSymbol) return value.toString();
        return toStringValue(value);
      },
      (args, target) => JsHostObject(
        prototypeFor(target, stringProto),
        switch (args.isEmpty) {
          true => '',
          false => toStringValue(args.first),
        },
        kind: 'String',
      ),
      arity: 1,
      call1: (_, value) => switch (value) {
        final JsSymbol symbol => symbol.toString(),
        _ => toStringValue(value),
      },
    );
    method(stringProto, '@@iterator', (thisValue, _) {
      final text = toStringValue(thisValue);
      final iterator = listIterator(
        text.runes.map(String.fromCharCode).toList(),
      );
      iterator.put('@@toStringTag', 'String Iterator');
      return iterator;
    });
    method(
      constructor,
      'fromCharCode',
      (_, args) => String.fromCharCodes([
        for (final code in args) toUint32(code) & 0xFFFF,
      ]),
      arity: 1,
    );
    method(
      constructor,
      'fromCodePoint',
      (_, args) =>
          String.fromCharCodes([for (final code in args) toInteger(code)]),
      arity: 1,
    );
    method(constructor, 'raw', (_, args) {
      final strings = argAt(args, 0);
      final raw = getProp(strings, 'raw');
      final parts = listFrom(raw);
      final buffer = StringBuffer();
      for (var index = 0; index < parts.length; index++) {
        buffer.write(toStringValue(parts[index]));
        if (index + 1 < parts.length && index + 1 < args.length) {
          buffer.write(toStringValue(args[index + 1]));
        }
      }
      return buffer.toString();
    });

    final proto = stringProto;
    String text(Object? thisValue) {
      if (thisValue is String) return thisValue;
      if (thisValue is JsHostObject && thisValue.data is String) {
        return thisValue.data as String;
      }
      if (isNullish(thisValue)) {
        throwError(
          'TypeError',
          'String.prototype method called on null or undefined',
        );
      }
      return toStringValue(thisValue);
    }

    method(proto, 'toString', (thisValue, _) => text(thisValue));
    method(proto, 'valueOf', (thisValue, _) => text(thisValue));
    method1(proto, 'charAt', (thisValue, first) {
      final value = text(thisValue);
      final index = toInteger(first);
      if (index < 0 || index >= value.length) return '';
      return value[index];
    }, arity: 1);
    method1(proto, 'charCodeAt', (thisValue, first) {
      final value = text(thisValue);
      final index = toInteger(first);
      if (index < 0 || index >= value.length) return double.nan;
      return value.codeUnitAt(index);
    }, arity: 1);
    method(proto, 'codePointAt', (thisValue, args) {
      final value = text(thisValue);
      final index = toInteger(argAt(args, 0));
      if (index < 0 || index >= value.length) return undefined;
      return value.runes.length == value.length
          ? value.codeUnitAt(index)
          : String.fromCharCodes(value.codeUnits.sublist(index)).runes.first;
    }, arity: 1);
    method1(proto, 'at', (thisValue, first) {
      final value = text(thisValue);
      var index = toInteger(first);
      if (index < 0) index += value.length;
      if (index < 0 || index >= value.length) return undefined;
      return value[index];
    }, arity: 1);
    method2(proto, 'indexOf', (thisValue, first, second) {
      final value = text(thisValue);
      final start = toInteger(second).clamp(0, value.length);
      return value.indexOf(toStringValue(first), start);
    }, arity: 1);
    method2(proto, 'lastIndexOf', (thisValue, first, second) {
      final value = text(thisValue);
      final position = toNumber(second);
      final start = switch (position.isNaN) {
        true => value.length,
        false => position.clamp(0, value.length).toInt(),
      };
      return value.lastIndexOf(toStringValue(first), start);
    }, arity: 1);
    method2(proto, 'includes', (thisValue, first, second) {
      final value = text(thisValue);
      final needle = first;
      if (needle is JsRegExp) {
        throwError(
          'TypeError',
          'First argument to String.prototype.includes must not be a regular expression',
        );
      }
      return value.indexOf(
            toStringValue(needle),
            toInteger(second).clamp(0, value.length),
          ) >=
          0;
    }, arity: 1);
    method2(proto, 'startsWith', (thisValue, first, second) {
      final value = text(thisValue);
      return value.startsWith(
        toStringValue(first),
        toInteger(second).clamp(0, value.length),
      );
    }, arity: 1);
    method2(proto, 'endsWith', (thisValue, first, second) {
      final value = text(thisValue);
      final end = relativeIndex(second, value.length, value.length);
      return value.substring(0, end).endsWith(toStringValue(first));
    }, arity: 1);
    method2(proto, 'slice', (thisValue, first, second) {
      final value = text(thisValue);
      final start = relativeIndex(first, value.length, 0);
      final end = relativeIndex(second, value.length, value.length);
      if (start >= end) return '';
      return value.substring(start, end);
    }, arity: 2);
    method2(proto, 'substring', (thisValue, first, second) {
      final value = text(thisValue);
      var start = toInteger(first).clamp(0, value.length);
      var end = switch (second) {
        final Object? v when identical(v, undefined) => value.length,
        final v => toInteger(v).clamp(0, value.length),
      };
      if (start > end) {
        final swap = start;
        start = end;
        end = swap;
      }
      return value.substring(start, end);
    }, arity: 2);
    method2(proto, 'substr', (thisValue, first, second) {
      final value = text(thisValue);
      final start = relativeIndex(first, value.length, 0);
      final length = switch (second) {
        final Object? v when identical(v, undefined) => value.length - start,
        final v => toInteger(v).clamp(0, value.length - start),
      };
      return value.substring(start, start + length);
    }, arity: 2);
    method(proto, 'toUpperCase', (thisValue, _) => upperCase(text(thisValue)));
    method(proto, 'toLowerCase', (thisValue, _) => lowerCase(text(thisValue)));
    String? localeOf(List<Object?> args) {
      final requested = argAt(args, 0);
      return switch (requested) {
        final String tag => tag,
        final JsArray list when list.list.isNotEmpty => toStringValue(
          list.list.first,
        ),
        _ => null,
      };
    }

    method(
      proto,
      'toLocaleUpperCase',
      (thisValue, args) => upperCase(text(thisValue), locale: localeOf(args)),
    );
    method(
      proto,
      'toLocaleLowerCase',
      (thisValue, args) => lowerCase(text(thisValue), locale: localeOf(args)),
    );
    method(proto, 'trim', (thisValue, _) => text(thisValue).trim());
    method(proto, 'trimStart', (thisValue, _) => text(thisValue).trimLeft());
    method(proto, 'trimEnd', (thisValue, _) => text(thisValue).trimRight());
    alias(proto, 'trimLeft', 'trimStart');
    alias(proto, 'trimRight', 'trimEnd');
    method(proto, 'isWellFormed', (thisValue, _) {
      final units = text(thisValue).codeUnits;
      return _firstLoneSurrogate(units, 0) < 0;
    });
    method(proto, 'toWellFormed', (thisValue, _) {
      final units = List<int>.of(text(thisValue).codeUnits);
      var at = _firstLoneSurrogate(units, 0);
      while (at >= 0) {
        units[at] = 0xFFFD;
        at = _firstLoneSurrogate(units, at + 1);
      }
      return String.fromCharCodes(units);
    });
    for (final (name, tag, attribute) in const [
      ('anchor', 'a', 'name'),
      ('big', 'big', ''),
      ('blink', 'blink', ''),
      ('bold', 'b', ''),
      ('fixed', 'tt', ''),
      ('fontcolor', 'font', 'color'),
      ('fontsize', 'font', 'size'),
      ('italics', 'i', ''),
      ('link', 'a', 'href'),
      ('small', 'small', ''),
      ('strike', 'strike', ''),
      ('sub', 'sub', ''),
      ('sup', 'sup', ''),
    ]) {
      method(
        proto,
        name,
        (thisValue, args) {
          final value = text(thisValue);
          if (attribute.isEmpty) return '<$tag>$value</$tag>';
          final raw = toStringValue(argAt(args, 0)).replaceAll('"', '&quot;');
          return '<$tag $attribute="$raw">$value</$tag>';
        },
        arity: switch (attribute.isEmpty) {
          true => 0,
          false => 1,
        },
      );
    }
    method(
      proto,
      'padStart',
      (thisValue, args) => _pad(text(thisValue), args, atStart: true),
      arity: 2,
    );
    method(
      proto,
      'padEnd',
      (thisValue, args) => _pad(text(thisValue), args, atStart: false),
      arity: 2,
    );
    method1(proto, 'repeat', (thisValue, first) {
      final count = toInteger(first);
      if (count < 0) throwError('RangeError', 'Invalid count value');
      final unit = text(thisValue);
      if (unit.isEmpty) return '';
      // Checked before the string is made, which is the whole point: a count
      // of a billion would otherwise be allocated first.
      if (count > maxStringLength ~/ unit.length) {
        throwError('RangeError', 'Invalid string length');
      }
      final length = unit.length * count;
      chargeString(length, length);
      return unit * count;
    }, arity: 1);
    method(
      proto,
      'concat',
      (thisValue, args) {
        final joined = text(thisValue) + args.map(toStringValue).join();
        chargeString(joined.length, joined.length);
        return joined;
      },
      arity: 1,
    );
    method1(proto, 'localeCompare', (thisValue, first) {
      final result = text(thisValue).compareTo(toStringValue(first));
      return result.sign;
    }, arity: 1);
    method1(proto, 'normalize', (thisValue, first) {
      final value = text(thisValue);
      final requested = switch (first) {
        final Object? v when identical(v, undefined) => 'NFC',
        final v => toStringValue(v),
      };
      final form = switch (requested) {
        'NFC' => NormalizationForm.nfc,
        'NFD' => NormalizationForm.nfd,
        'NFKC' => NormalizationForm.nfkc,
        'NFKD' => NormalizationForm.nfkd,
        _ => throwError(
          'RangeError',
          'The normalization form should be one of NFC, NFD, NFKC, NFKD.',
        ),
      };
      return UnicodeNormalizer.instance.normalize(value, form);
    });
    method2(proto, 'split', (thisValue, first, second) {
      final value = text(thisValue);
      final separator = first;
      final custom = _protocol(separator, '@@split', [value, second]);
      if (!identical(custom, missing)) return custom;
      final limit = switch (second) {
        final Object? v when identical(v, undefined) => 0x7FFFFFFF,
        final v => toUint32(v),
      };
      List<String> parts;
      if (identical(separator, undefined)) {
        parts = [value];
      } else if (separator is JsRegExp) {
        parts = _splitRegExp(value, separator);
      } else {
        final text = toStringValue(separator);
        parts = switch (text.isEmpty) {
          true => value.split(''),
          false => value.split(text),
        };
      }
      if (parts.length > limit) parts = parts.sublist(0, limit);
      return newArray(List<Object?>.of(parts));
    }, arity: 2);
    method2(
      proto,
      'replace',
      (thisValue, first, second) {
        final value = text(thisValue);
        final custom = _protocol(first, '@@replace', [
          value,
          second,
        ]);
        if (!identical(custom, missing)) return custom;
        return _replace(value, first, second, all: false);
      },
      arity: 2,
    );
    method2(
      proto,
      'replaceAll',
      (thisValue, first, second) {
        final value = text(thisValue);
        final pattern = first;
        if (pattern is JsRegExp && !pattern.isGlobal) {
          throwError(
            'TypeError',
            'replaceAll must be called with a global RegExp',
          );
        }
        final custom = _protocol(pattern, '@@replace', [
          value,
          second,
        ]);
        if (!identical(custom, missing)) return custom;
        return _replace(value, pattern, second, all: true);
      },
      arity: 2,
    );
    method1(proto, 'match', (thisValue, first) {
      final value = text(thisValue);
      final pattern = first;
      final custom = _protocol(pattern, '@@match', [value]);
      if (!identical(custom, missing)) return custom;
      final regexp = switch (pattern) {
        final JsRegExp existing => existing,
        _ => makeRegExp(toStringValue(pattern), ''),
      };
      if (regexp.isGlobal) {
        final matches = regexp.regExp
            .allMatches(value)
            .map((match) => match.group(0))
            .toList();
        if (matches.isEmpty) return null;
        lastRegExpMatch = regexp.regExp.allMatches(value).last;
        return newArray(List<Object?>.of(matches));
      }
      final match = regexp.regExp.firstMatch(value);
      if (match == null) return null;
      lastRegExpMatch = match;
      return matchResult(
        match,
        value,
        indices: regexp.flags.contains('d'),
      );
    }, arity: 1);
    method1(proto, 'matchAll', (thisValue, first) {
      final value = text(thisValue);
      final pattern = first;
      if (pattern is JsRegExp && !pattern.isGlobal) {
        throwError(
          'TypeError',
          'String.prototype.matchAll called with a non-global RegExp argument',
        );
      }
      final custom = _protocol(pattern, '@@matchAll', [value]);
      if (!identical(custom, missing)) return custom;
      final regexp = switch (pattern) {
        final JsRegExp existing => existing,
        _ => makeRegExp(toStringValue(pattern), 'g'),
      };
      final iterator = listIterator([
        for (final match in regexp.regExp.allMatches(value))
          matchResult(match, value, indices: regexp.flags.contains('d')),
      ]);
      iterator.put('@@toStringTag', 'RegExp String Iterator');
      return iterator;
    }, arity: 1);
    method1(proto, 'search', (thisValue, first) {
      final value = text(thisValue);
      final pattern = first;
      final custom = _protocol(pattern, '@@search', [value]);
      if (!identical(custom, missing)) return custom;
      final regexp = switch (pattern) {
        final JsRegExp existing => existing,
        _ => makeRegExp(toStringValue(pattern), ''),
      };
      final match = regexp.regExp.firstMatch(value);
      return match?.start ?? -1;
    }, arity: 1);
    _installRegExpSymbols();
  }

  /// `RegExp.prototype[Symbol.match]` and the rest: the string methods
  /// already understand a RegExp, so these hand the call back to them. On an
  /// object that is no RegExp they do nothing, which keeps feature tests that
  /// borrow them from recursing.
  void _installRegExpSymbols() =>
      fillOnFirstUse([regExpProto], _regExpSymbolMethods);

  void _regExpSymbolMethods() {
    final fallbacks = <String, Object?>{
      'match': null,
      'matchAll': null,
      'replace': null,
      'search': -1,
      'split': null,
    };
    for (final name in fallbacks.keys) {
      final stringMethod = stringProto.lookup(name);
      if (stringMethod is! JsFunction) continue;
      method(regExpProto, '@@$name', (thisValue, args) {
        final input = toStringValue(argAt(args, 0));
        if (thisValue is! JsRegExp) {
          return switch (name) {
            'replace' => input,
            'split' => newArray([input]),
            'matchAll' => listIterator(const []),
            _ => fallbacks[name],
          };
        }
        return callFunction(stringMethod, input, [
          thisValue,
          ...args.skip(1),
        ]);
      }, arity: 1);
    }
  }

  /// Calls `pattern[Symbol.x](...)` when [pattern] is an object other than a
  /// RegExp that defines it; [missing] otherwise.
  Object? _protocol(Object? pattern, String key, List<Object?> arguments) {
    if (pattern is! JsObject || pattern is JsRegExp) return missing;
    final handler = getProp(pattern, key);
    if (handler is! JsFunction) return missing;
    return callFunction(handler, pattern, arguments);
  }

  int _firstLoneSurrogate(List<int> units, int from) {
    for (var index = from; index < units.length; index++) {
      final unit = units[index];
      final isHigh = unit >= 0xD800 && unit <= 0xDBFF;
      final isLow = unit >= 0xDC00 && unit <= 0xDFFF;
      if (isLow) return index;
      if (!isHigh) continue;
      final next = switch (index + 1 < units.length) {
        true => units[index + 1],
        false => 0,
      };
      final paired = next >= 0xDC00 && next <= 0xDFFF;
      if (!paired) return index;
      index++;
    }
    return -1;
  }

  String _pad(String value, List<Object?> args, {required bool atStart}) {
    final length = toInteger(argAt(args, 0));
    final filler = switch (argAt(args, 1)) {
      final Object? v when identical(v, undefined) => ' ',
      final v => toStringValue(v),
    };
    if (length <= value.length || filler.isEmpty) return value;
    final needed = length - value.length;
    chargeString(length, needed);
    final repeated = filler * (needed ~/ filler.length + 1);
    final padding = repeated.substring(0, needed);
    return switch (atStart) {
      true => '$padding$value',
      false => '$value$padding',
    };
  }

  List<String> _splitRegExp(String value, JsRegExp regexp) {
    if (value.isEmpty) {
      return switch (regexp.regExp.hasMatch(value)) {
        true => <String>[],
        false => [value],
      };
    }
    final parts = <String>[];
    var last = 0;
    for (final match in regexp.regExp.allMatches(value)) {
      if (match.end == match.start &&
          (match.start == 0 || match.start >= value.length)) {
        continue;
      }
      if (match.end == last && match.start == last && match.start == 0) {
        continue;
      }
      parts.add(value.substring(last, match.start));
      final groupCount = match.groupCount;
      for (var group = 1; group <= groupCount; group++) {
        parts.add(match.group(group) ?? '');
      }
      last = match.end;
    }
    parts.add(value.substring(last));
    return parts;
  }

  String _replace(
    String value,
    Object? pattern,
    Object? replacement, {
    required bool all,
  }) {
    if (pattern is JsRegExp) {
      if (!pattern.isGlobal) {
        final match = pattern.regExp.firstMatch(value);
        if (match == null) return value;
        lastRegExpMatch = match;
        final replaced = _replacement(match, value, replacement);
        return '${value.substring(0, match.start)}$replaced'
            '${value.substring(match.end)}';
      }
      return value.replaceAllMapped(pattern.regExp, (match) {
        lastRegExpMatch = match;
        return _replacement(match, value, replacement);
      });
    }
    final needle = toStringValue(pattern);
    final buffer = StringBuffer();
    var cursor = 0;
    while (true) {
      final index = value.indexOf(needle, cursor);
      if (index < 0 || (needle.isEmpty && index > value.length)) break;
      buffer.write(value.substring(cursor, index));
      buffer.write(_literalReplacement(value, needle, index, replacement));
      cursor = index + needle.length;
      if (!all) break;
      if (needle.isEmpty) {
        if (cursor >= value.length) {
          cursor = value.length + 1;
          break;
        }
        buffer.write(value[cursor]);
        cursor++;
      }
    }
    if (cursor <= value.length) buffer.write(value.substring(cursor));
    return buffer.toString();
  }

  String _literalReplacement(
    String value,
    String needle,
    int index,
    Object? replacement,
  ) {
    if (replacement is JsFunction) {
      return toStringValue(
        call3(replacement, undefined, needle, index, value),
      );
    }
    return _expand(toStringValue(replacement), needle, value, index, const []);
  }

  String _replacement(Match match, String value, Object? replacement) {
    // Each read of a match's group count asks the regex engine again.
    final groupCount = match.groupCount;
    if (replacement is JsFunction) {
      final groups = [
        for (var group = 0; group <= groupCount; group++)
          match.group(group) ?? undefined,
      ];
      final arguments = [...groups, match.start, value];
      if (match is RegExpMatch && match.groupNames.isNotEmpty) {
        final named = newObject();
        for (final name in match.groupNames) {
          named.put(name, match.namedGroup(name) ?? undefined);
        }
        arguments.add(named);
      }
      return toStringValue(callFunction(replacement, undefined, arguments));
    }
    return _expand(
      toStringValue(replacement),
      match.group(0) ?? '',
      value,
      match.start,
      [
        for (var group = 1; group <= groupCount; group++) match.group(group),
      ],
      match: match,
    );
  }

  String _expand(
    String template,
    String matched,
    String value,
    int position,
    List<String?> groups, {
    Match? match,
  }) {
    if (!template.contains(r'$')) return template;
    final buffer = StringBuffer();
    for (var index = 0; index < template.length; index++) {
      final char = template[index];
      if (char != r'$' || index + 1 >= template.length) {
        buffer.write(char);
        continue;
      }
      final next = template[index + 1];
      if (next == r'$') {
        buffer.write(r'$');
        index++;
      } else if (next == '&') {
        buffer.write(matched);
        index++;
      } else if (next == '`') {
        buffer.write(value.substring(0, position));
        index++;
      } else if (next == "'") {
        buffer.write(value.substring(position + matched.length));
        index++;
      } else if (next.codeUnitAt(0) >= 0x31 && next.codeUnitAt(0) <= 0x39) {
        var number = next.codeUnitAt(0) - 0x30;
        var consumed = 1;
        if (index + 2 < template.length) {
          final second = template.codeUnitAt(index + 2);
          if (second >= 0x30 &&
              second <= 0x39 &&
              number * 10 + (second - 0x30) <= groups.length) {
            number = number * 10 + (second - 0x30);
            consumed = 2;
          }
        }
        if (number <= groups.length) {
          buffer.write(groups[number - 1] ?? '');
          index += consumed;
        } else {
          buffer.write(char);
        }
      } else if (next == '<' && match is RegExpMatch) {
        final close = template.indexOf('>', index);
        if (close > 0) {
          buffer.write(
            match.namedGroup(template.substring(index + 2, close)) ?? '',
          );
          index = close;
        } else {
          buffer.write(char);
        }
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  /// The array `exec` and `match` return for a regex match.
  JsArray matchResult(Match match, String input, {bool indices = false}) {
    // Each read of a match's group count asks the regex engine again.
    final groupCount = match.groupCount;
    final items = <Object?>[
      for (var group = 0; group <= groupCount; group++)
        match.group(group) ?? undefined,
    ];
    final result = JsArray.wide(arrayProto, items);
    result.put('index', match.start);
    result.put('input', input);
    if (match is RegExpMatch && match.groupNames.isNotEmpty) {
      final groups = newObject();
      for (final name in match.groupNames) {
        groups.put(name, match.namedGroup(name) ?? undefined);
      }
      result.put('groups', groups);
    } else {
      result.put('groups', undefined);
    }
    if (indices) {
      // Dart reports only the whole match's position, so a group's range is
      // found by searching for its text from where the previous one began.
      final ranges = <(int, int)?>[];
      var from = match.start;
      for (var group = 0; group <= groupCount; group++) {
        final text = match.group(group);
        if (text == null) {
          ranges.add(null);
          continue;
        }
        final found = switch (group) {
          0 => match.start,
          _ => input.indexOf(text, from),
        };
        final start = switch (found < 0) {
          true => match.start,
          false => found,
        };
        ranges.add((start, start + text.length));
        from = start;
      }
      final list = newArray([
        for (final range in ranges)
          switch (range) {
            null => undefined,
            (final start, final end) => newArray([start, end]),
          },
      ]);
      if (match is RegExpMatch && match.groupNames.isNotEmpty) {
        final named = newObject();
        final taken = <int>{};
        for (final name in match.groupNames) {
          final text = match.namedGroup(name);
          (int, int)? range;
          for (var group = 1; group < ranges.length; group++) {
            if (taken.contains(group) || match.group(group) != text) continue;
            taken.add(group);
            range = ranges[group];
            break;
          }
          named.put(name, switch (range) {
            null => undefined,
            (final start, final end) => newArray([start, end]),
          });
        }
        list.put('groups', named);
      } else {
        list.put('groups', undefined);
      }
      result.put('indices', list);
    }
    return result;
  }
}
