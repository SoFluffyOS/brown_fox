import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/string.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension RegExpBuiltins on Interpreter {
  /// A new regular expression object, or a `SyntaxError` for a bad pattern.
  JsRegExp makeRegExp(String pattern, String flags) {
    try {
      final regExp = RegExp(
        _translate(pattern),
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        dotAll: flags.contains('s'),
        unicode: flags.contains('u'),
      );
      final object = JsRegExp(regExpProto, pattern, flags, regExp);
      object.put('lastIndex', 0);
      object.nonEnumerable = {'lastIndex'};
      return object;
    } on FormatException catch (error) {
      throwError(
        'SyntaxError',
        'Invalid regular expression: /$pattern/: ${error.message}',
      );
    }
  }

  /// Adapts JavaScript-only syntax to Dart's engine.
  String _translate(String pattern) =>
      pattern.replaceAll(r'\/', '/').replaceAll(r'(?<!\k', r'(?<!\k');

  void installRegExp() {
    final constructor = defineConstructor(
      'RegExp',
      regExpProto,
      (_, args) => _construct(args),
      (args, _) => _construct(args),
      arity: 2,
    );
    constructor.proto = functionProto;
    method(regExpProto, 'test', (thisValue, args) {
      final regexp = _regexp(thisValue);
      final text = toStringValue(argAt(args, 0));
      return _exec(regexp, text) != null;
    }, arity: 1);
    method(regExpProto, 'exec', (thisValue, args) {
      final regexp = _regexp(thisValue);
      final text = toStringValue(argAt(args, 0));
      final match = _exec(regexp, text);
      if (match == null) return null;
      return matchResult(match, text, indices: regexp.flags.contains('d'));
    }, arity: 1);
    method(regExpProto, 'toString', (thisValue, _) {
      final regexp = _regexp(thisValue);
      return '/${regexp.source}/${regexp.flags}';
    });
    accessor(
      regExpProto,
      'source',
      (thisValue, _) => _regexp(thisValue).source,
    );
    accessor(regExpProto, 'flags', (thisValue, _) => _regexp(thisValue).flags);
    accessor(
      regExpProto,
      'global',
      (thisValue, _) => _regexp(thisValue).flags.contains('g'),
    );
    accessor(
      regExpProto,
      'ignoreCase',
      (thisValue, _) => _regexp(thisValue).flags.contains('i'),
    );
    accessor(
      regExpProto,
      'multiline',
      (thisValue, _) => _regexp(thisValue).flags.contains('m'),
    );
    for (final (name, flag) in const [
      ('dotAll', 's'),
      ('unicode', 'u'),
      ('sticky', 'y'),
      ('hasIndices', 'd'),
      ('unicodeSets', 'v'),
    ]) {
      accessor(
        regExpProto,
        name,
        (thisValue, _) => _regexp(thisValue).flags.contains(flag),
      );
    }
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
    final match = switch (regexp.isSticky) {
      true => regexp.regExp.matchAsPrefix(text, start),
      false => regexp.regExp.firstMatch(text.substring(start)),
    };
    if (match == null) {
      if (useLastIndex) regexp.put('lastIndex', 0);
      return null;
    }
    if (useLastIndex) {
      final end = switch (regexp.isSticky) {
        true => match.end,
        false => start + match.end,
      };
      regexp.put('lastIndex', switch (match.end == match.start) {
        true => end + 1 > text.length ? text.length + 1 : end + 1,
        false => end,
      });
    }
    if (useLastIndex && !regexp.isSticky && start > 0) {
      return regexp.regExp.allMatches(text, start).first;
    }
    return match;
  }
}
