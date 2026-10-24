import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the lexer reads punctuation-heavy code at several megabytes a second',
    () {
      const unit =
          'if(a===b&&c!==d||e>=f){x+=y<<2;z=(p,q)=>p**q;o?.m?.(...r)}'
          'for(let i=0;i<n;i++){t[i]=u[i]>>>3|v[i]&&w??k;}\n';
      final source = List.filled(4000, unit).join();
      final length = source.length;
      expect(length, greaterThan(400000));
      for (var warm = 0; warm < 3; warm++) {
        Lexer(source).tokenize();
      }
      var best = double.infinity;
      final watch = Stopwatch();
      for (var run = 0; run < 5; run++) {
        watch
          ..reset()
          ..start();
        final tokens = Lexer(source).tokenize();
        watch.stop();
        expect(tokens.length, greaterThan(100000));
        final ms = watch.elapsedMicroseconds / 1000;
        if (ms < best) best = ms;
      }
      // ignore: avoid_print
      print(
        'lexed ${length ~/ 1024} KiB in ${best.toStringAsFixed(1)} ms '
        '(${(length / 1024 / 1024 / (best / 1000)).toStringAsFixed(1)} MiB/s)',
      );
      expect(best, lessThan(150));
    },
  );
}
