import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/regexp_sets.dart';
import 'package:fluffy_js/src/builtins/string.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Patterns already compiled, by flags and source. A literal in a loop makes
/// a new object each time but compiles once.
final Map<String, (String, String, RegExp)> _compiled = {};

const int _compiledLimit = 512;

const Set<String> _lastIndexOnly = {'lastIndex'};

extension RegExpBuiltins on Interpreter {
  /// A new regular expression object, or a `SyntaxError` for a bad pattern.
  JsRegExp makeRegExp(String pattern, String requestedFlags) {
    final key = '$requestedFlags/$pattern';
    var known = _compiled[key];
    if (known == null) {
      final flags = _canonicalFlags(requestedFlags);
      try {
        final regExp = RegExp(
          _translate(pattern, unicodeSets: flags.contains('v')),
          caseSensitive: !flags.contains('i'),
          multiLine: flags.contains('m'),
          dotAll: flags.contains('s'),
          unicode: flags.contains('u') || flags.contains('v'),
        );
        known = (flags, _escapedSource(pattern), regExp);
      } on FormatException catch (error) {
        throwError(
          'SyntaxError',
          'Invalid regular expression: /$pattern/: ${error.message}',
        );
      }
      if (_compiled.length >= _compiledLimit) _compiled.clear();
      _compiled[key] = known;
    }
    final (flags, source, regExp) = known;
    final object = JsRegExp(regExpProto, source, flags, regExp);
    object.put('lastIndex', 0);
    object.nonEnumerable = _lastIndexOnly;
    return object;
  }

  /// The flags in the order `RegExp.prototype.flags` reports them, or a
  /// `SyntaxError` for an unknown or repeated one.
  String _canonicalFlags(String flags) {
    const order = 'dgimsuvy';
    final seen = <String>{};
    final both = flags.contains('u') && flags.contains('v');
    for (final flag in flags.split('')) {
      if (!order.contains(flag) || !seen.add(flag) || both) {
        throwError(
          'SyntaxError',
          "Invalid flags supplied to RegExp constructor '$flags'",
        );
      }
    }
    return order.split('').where(seen.contains).join();
  }

  /// `RegExp.prototype.source`: slashes outside a class and line terminators
  /// are escaped so the text can sit between two slashes.
  String _escapedSource(String pattern) {
    if (pattern.isEmpty) return '(?:)';
    final buffer = StringBuffer();
    var inClass = false;
    for (var index = 0; index < pattern.length; index++) {
      final char = pattern[index];
      switch (char) {
        case r'\':
          buffer.write(char);
          if (index + 1 < pattern.length) {
            index++;
            buffer.write(switch (pattern[index]) {
              '\n' => 'n',
              '\r' => 'r',
              final other => other,
            });
          }
        case '[':
          inClass = true;
          buffer.write(char);
        case ']':
          inClass = false;
          buffer.write(char);
        case '/' when !inClass:
          buffer.write(r'\/');
        case '\n':
          buffer.write(r'\n');
        case '\r':
          buffer.write(r'\r');
        case '\u2028':
          buffer.write(r'\u2028');
        case '\u2029':
          buffer.write(r'\u2029');
        default:
          buffer.write(char);
      }
    }
    return buffer.toString();
  }

  /// Adapts JavaScript-only syntax to Dart's engine.
  String _translate(String pattern, {required bool unicodeSets}) {
    final text = pattern.replaceAll(r'\/', '/');
    return switch (unicodeSets) {
      true => translateUnicodeSets(text),
      false => text,
    };
  }

  void installRegExp() {
    final constructor = defineConstructor(
      'RegExp',
      regExpProto,
      (_, args) => _construct(args),
      (args, _) => _construct(args),
      arity: 2,
    );
    constructor.proto = functionProto;
    method1(regExpProto, 'test', (thisValue, first) {
      final regexp = _regexp(thisValue);
      final text = toStringValue(first);
      return _exec(regexp, text) != null;
    }, arity: 1);
    method1(regExpProto, 'exec', (thisValue, first) {
      final regexp = _regexp(thisValue);
      final text = toStringValue(first);
      final match = _exec(regexp, text);
      if (match == null) return null;
      return matchResult(match, text, indices: regexp.flags.contains('d'));
    }, arity: 1);
    method(regExpProto, 'toString', (thisValue, _) {
      if (thisValue is! JsObject) {
        throwError('TypeError', 'RegExp.prototype.toString requires an object');
      }
      final source = toStringValue(getProp(thisValue, 'source'));
      final flags = toStringValue(getProp(thisValue, 'flags'));
      return '/$source/$flags';
    });
    accessor(regExpProto, 'source', (thisValue, _) {
      if (identical(thisValue, regExpProto)) return '(?:)';
      return _regexp(thisValue).source;
    });
    accessor(regExpProto, 'flags', (thisValue, _) {
      if (identical(thisValue, regExpProto)) return '';
      return _regexp(thisValue).flags;
    });
    for (final (name, flag) in const [
      ('global', 'g'),
      ('ignoreCase', 'i'),
      ('multiline', 'm'),
      ('dotAll', 's'),
      ('unicode', 'u'),
      ('sticky', 'y'),
      ('hasIndices', 'd'),
      ('unicodeSets', 'v'),
    ]) {
      accessor(regExpProto, name, (thisValue, _) {
        if (identical(thisValue, regExpProto)) return undefined;
        return _regexp(thisValue).flags.contains(flag);
      });
    }
    _installLegacyStatics(constructor);
    method(constructor, 'escape', (_, args) {
      final value = argAt(args, 0);
      if (value is! String) {
        throwError('TypeError', 'RegExp.escape requires a string');
      }
      final buffer = StringBuffer();
      for (final (index, char) in value.split('').indexed) {
        final first = index == 0 && RegExp(r'[0-9A-Za-z]').hasMatch(char);
        if (first) {
          buffer.write('\\x${char.codeUnitAt(0).toRadixString(16)}');
          continue;
        }
        if (r'^$\.*+?()[]{}|/'.contains(char)) {
          buffer.write('\\$char');
          continue;
        }
        buffer.write(switch (char) {
          ',' ||
          '-' ||
          '=' ||
          '<' ||
          '>' ||
          '#' ||
          '&' ||
          '!' ||
          '%' ||
          ':' ||
          ';' ||
          '@' ||
          '~' ||
          "'" ||
          '`' ||
          '"' => '\\x${char.codeUnitAt(0).toRadixString(16).padLeft(2, '0')}',
          ' ' => r'\x20',
          '\t' => r'\t',
          '\n' => r'\n',
          '\v' => r'\v',
          '\f' => r'\f',
          '\r' => r'\r',
          _ => char,
        });
      }
      return buffer.toString();
    }, arity: 1);
  }

  /// `RegExp.$1` to `$9`, `lastMatch` and `input`, which old scripts read.
  void _installLegacyStatics(JsObject constructor) {
    for (var group = 1; group <= 9; group++) {
      accessor(constructor, '\$$group', (_, _) {
        final match = lastRegExpMatch;
        if (match == null || group > match.groupCount) return '';
        return match.group(group) ?? '';
      });
    }
    accessor(
      constructor,
      'lastMatch',
      (_, _) => lastRegExpMatch?.group(0) ?? '',
    );
    accessor(constructor, r'$&', (_, _) => lastRegExpMatch?.group(0) ?? '');
    accessor(constructor, 'input', (_, _) => lastRegExpMatch?.input ?? '');
    accessor(constructor, r'$_', (_, _) => lastRegExpMatch?.input ?? '');
  }

  JsRegExp _regexp(Object? value) {
    if (value is JsRegExp) return value;
    throwError('TypeError', 'Receiver is not a RegExp');
  }

  JsRegExp _construct(List<Object?> args) {
    final pattern = argAt(args, 0);
    final flags = argAt(args, 1);
    if (pattern is JsRegExp) {
      return makeRegExp(
        pattern.source,
        switch (flags) {
          final Object? v when identical(v, undefined) => pattern.flags,
          final v => toStringValue(v),
        },
      );
    }
    return makeRegExp(
      switch (pattern) {
        final Object? v when identical(v, undefined) => '(?:)',
        final v => toStringValue(v),
      },
      switch (flags) {
        final Object? v when identical(v, undefined) => '',
        final v => toStringValue(v),
      },
    );
  }

  Match? _exec(JsRegExp regexp, String text) {
    final useLastIndex = regexp.isGlobal || regexp.isSticky;
    var start = 0;
    if (useLastIndex) {
      start = toInteger(regexp.lookup('lastIndex'));
      if (start > text.length || start < 0) {
        regexp.put('lastIndex', 0);
        return null;
      }
    }
    final Match? match;
    if (regexp.isSticky) {
      match = regexp.regExp.matchAsPrefix(text, start);
    } else if (start == 0) {
      match = regexp.regExp.firstMatch(text);
    } else {
      // Searching from `start` in place keeps `^` and lookbehind honest and
      // avoids copying the rest of the text on every step of an exec loop.
      final found = regexp.regExp.allMatches(text, start).iterator;
      match = switch (found.moveNext()) {
        true => found.current,
        false => null,
      };
    }
    if (match == null) {
      if (useLastIndex) regexp.put('lastIndex', 0);
      return null;
    }
    if (useLastIndex) {
      final end = match.end;
      regexp.put('lastIndex', switch (match.end == match.start) {
        true => end + 1 > text.length ? text.length + 1 : end + 1,
        false => end,
      });
    }
    lastRegExpMatch = match;
    return match;
  }
}
