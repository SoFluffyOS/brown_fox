import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

/// Best of a few runs of [source] on a fresh page, in milliseconds.
double _best(String source) {
  var fastest = double.infinity;
  for (var round = 0; round < 4; round++) {
    final dom = DomHarness('<html><body></body></html>');
    dom.vm.fuel = 1 << 60;
    final watch = Stopwatch()..start();
    dom.run(source);
    watch.stop();
    final ms = watch.elapsedMicroseconds / 1000;
    if (ms < fastest) fastest = ms;
  }
  return fastest;
}

void main() {
  const page = '''
<html><body>
<div id="a">text<!-- note --><p class="x">one<b>bold</b></p><p>two</p></div>
<div id="empty"></div>
<div id="texts">only text</div>
<ul id="list"><li><span><i>deep</i></span></li><li></li></ul>
</body></html>''';

  test('queries visit elements in document order at every depth', () {
    final dom = DomHarness(page);
    expect(
      dom.run('''
        const tags = (root) => Array.from(root.querySelectorAll('*')).map(e => e.tagName).join();
        result = [
          tags(document),
          tags(document.getElementById('a')),
          tags(document.getElementById('empty')),
          tags(document.getElementById('texts')),
          tags(document.getElementById('list')),
          document.getElementById('list').querySelector('i').tagName,
          document.getElementsByTagName('li').length,
          document.getElementById('a').getElementsByClassName('x').length,
        ].join('|');'''),
      'HTML,BODY,DIV,P,B,P,DIV,DIV,UL,LI,SPAN,I,LI|P,B,P|||LI,SPAN,I,LI|I|2|1',
    );
  });

  test('a walk started below the root stops at the root', () {
    final dom = DomHarness(page);
    expect(
      dom.run(
        '''
        const li = document.querySelector('#list li');
        result = [li.querySelectorAll('*').length, document.querySelectorAll('#list li ~ li').length].join();''',
      ),
      '2,1',
    );
  });

  test('queries over a large page stay quick', () {
    final ms = _best('''
      var list = document.createElement('ul');
      document.body.appendChild(list);
      var html = '';
      for (var i = 0; i < 4000; i++) html += '<li class="r' + (i % 10) + '"><span>x</span></li>';
      list.innerHTML = html;
      var s = 0;
      for (var k = 0; k < 30; k++) {
        s += document.querySelectorAll('li.r3').length + document.getElementsByTagName('span').length;
      }
      result = s;''');
    speed.report('60 queries over 8000 elements', ms);
    expect(ms, lessThan(1500));
  });
}
