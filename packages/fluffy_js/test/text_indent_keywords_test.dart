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
}
