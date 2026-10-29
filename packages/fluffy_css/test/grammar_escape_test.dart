import 'dart:async';
import 'dart:isolate';

import 'package:fluffy_css/src/grammar/css_token.dart';
import 'package:fluffy_css/src/grammar/grammar.dart';
import 'package:test/test.dart';

/// Runs [work] in an isolate of its own and kills it after [limit], so a
/// tokenizer that stops advancing fails here, with a few hundred megabytes
/// at most, instead of growing its token list until the machine runs out of
/// memory. A record with `finished` false is the answer of such a run.
Future<({bool finished, R? value})> _bounded<R>(
  R Function() work, {
  Duration limit = const Duration(milliseconds: 400),
}) async {
  final port = ReceivePort();
  final isolate = await Isolate.spawn<(SendPort, R Function())>(
    (message) {
      final (reply, run) = message;
      reply.send(run());
    },
    (port.sendPort, work),
    errorsAreFatal: true,
  );
  try {
    final value = await port.first.timeout(limit) as R;
    return (finished: true, value: value);
  } on TimeoutException {
    return (finished: false, value: null);
  } finally {
    isolate.kill(priority: Isolate.immediate);
    port.close();
  }
}

/// [_bounded] that fails the test when [work] does not finish.
Future<R?> _finishes<R>(R Function() work, String what) async {
  final outcome = await _bounded(work);
  expect(outcome.finished, isTrue, reason: '$what ran on');
  return outcome.value;
}

void main() {
  group('a backslash outside a string', () {
    // The IE hack `\9` in the inline style of a Bootstrap 3 caret
    // (fontawesome.io) and an escaped quote in a MediaWiki sheet (Arch
    // wiki) each held the tokenizer in place, adding an empty word per turn
    // until the page took 28 GB.
    for (final value in [
      r'4px solid \9',
      r'\"#000\"',
      r'\',
      'a \\\nb',
      r'10px\9',
      r'-\31 x',
    ]) {
      test('ends the tokens of $value', () async {
        final count = await _finishes(
          () => CssTokenizer.tokenize(value)?.length,
          'tokenizing $value',
        );
        if (count == null) return;
        expect(count, lessThanOrEqualTo(value.length));
      });
    }

    test('starts a word with the character it escapes', () async {
      final words = await _finishes(
        () => [
          for (final token
              in CssTokenizer.tokenize(r'\75 nderline \6E one') ??
                  const <CssToken>[])
            '${token.kind.name} ${token.name}',
        ],
        'tokenizing escaped words',
      );
      expect(words, ['ident underline', 'ident none']);
    });

    test('that escapes nothing is a delimiter of its own', () async {
      final kinds = await _finishes(
        () => [
          for (final token
              in CssTokenizer.tokenize('a \\') ?? const <CssToken>[])
            token.kind.name,
        ],
        'tokenizing a trailing backslash',
      );
      expect(kinds, ['ident', 'delim']);
    });

    test('drops the IE hacks Chrome drops', () async {
      final verdicts = await _finishes(
        () => [
          PropertyGrammar.accepts('border-top', r'4px solid \9'),
          PropertyGrammar.accepts('fill', r'\"#000\"'),
        ],
        'checking IE hacks',
      );
      expect(verdicts, [false, false]);
    });

    test('keeps a keyword written with an escape, as Chrome does', () async {
      final verdict = await _finishes(
        () => PropertyGrammar.accepts('text-decoration-line', r'\75 nderline'),
        'checking an escaped keyword',
      );
      expect(verdict, isTrue);
    });
  });
}
