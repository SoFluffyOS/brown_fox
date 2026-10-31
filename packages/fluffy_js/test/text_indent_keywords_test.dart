import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from headless Chrome 155: getComputedStyle writes
// the keywords of text-indent after its length, in the order Chrome does.
void main() {
  test('text-indent keywords are read back after the length', () {
    final dom = DomHarness(
      '<div id=a style="text-indent:each-line 2em hanging;font-size:10px">'
      '</div><div id=b></div>',
    );
    final shown = dom.run(r'''
      const a = document.getElementById('a');
      const b = document.getElementById('b');
      b.style.textIndent = 'hanging 5%';
      var result = [
        getComputedStyle(a).textIndent,
        getComputedStyle(b).textIndent,
      ].join('|');
    ''');
    expect(shown, '20px hanging each-line|5% hanging');
  });

  test('element.style writes text-indent keywords after the length', () {
    final dom = DomHarness(
      '<div id=a style="text-indent:each-line 2em hanging"></div>'
      '<div id=b></div>'
      '<div id=c style="text-indent: hanging   each-line 10px"></div>',
    );
    final shown = dom.run(r'''
      const a = document.getElementById('a');
      const b = document.getElementById('b');
      const c = document.getElementById('c');
      b.style.textIndent = 'each-line hanging 5%';
      const out = [
        a.style.textIndent,
        b.style.textIndent,
        c.style.textIndent,
        a.style.cssText,
        b.getAttribute('style'),
        c.style.cssText,
      ];
      b.style.textIndent = 'hanging 3px';
      out.push(b.style.textIndent);
      var result = out.join('|');
    ''');
    expect(
      shown,
      '2em hanging each-line|5% hanging each-line|10px hanging each-line|'
      'text-indent: 2em hanging each-line;|'
      'text-indent: 5% hanging each-line;|'
      'text-indent: 10px hanging each-line;|3px hanging',
    );
  });
}
