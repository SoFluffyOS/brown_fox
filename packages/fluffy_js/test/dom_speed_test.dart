import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page =
    '<html><body><div id="root" class="a b"><ul id="list"></ul></div></body></html>';

/// Best of a few runs of [source] on a fresh page, in milliseconds.
double _best(String source, {int rounds = 4}) {
  var best = double.infinity;
  for (var round = 0; round < rounds; round++) {
    final dom = DomHarness(_page);
    dom.vm.fuel = 1 << 60;
    final watch = Stopwatch()..start();
    dom.run(source);
    watch.stop();
    final ms = watch.elapsedMicroseconds / 1000;
    if (ms < best) best = ms;
  }
  return best;
}

void main() {
  test('classList toggling does not scan with a RegExp', () {
    final ms = _best('''
      var el = document.getElementById('root'), s = 0;
      for (var i = 0; i < 30000; i++) {
        el.classList.toggle('active'); el.classList.add('x');
        s += el.classList.contains('x') ? 1 : 0; el.classList.remove('x');
      }
      result = s;''');
    // ignore: avoid_print
    print('120k classList operations: ${ms.toStringAsFixed(0)} ms');
    expect(ms, lessThan(1000));
  });

  test('inline style writes stay cheap', () {
    final ms = _best('''
      var el = document.getElementById('root');
      for (var i = 0; i < 30000; i++) {
        el.style.width = (i % 100) + 'px';
        el.style.color = i % 2 ? 'red' : 'blue';
        el.style.display = 'block';
      }
      result = el.style.width;''');
    // ignore: avoid_print
    print('90k style writes: ${ms.toStringAsFixed(0)} ms');
    expect(ms, lessThan(1500));
  });
}
