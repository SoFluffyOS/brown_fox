import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness _judged() {
  final harness = DomHarness(
    '<html><body><div id="a" style="color: red">a</div>'
    '<div id="b" style="color: green">b</div></body></html>',
  );
  harness.styles.styleAttributes.judge = (text) => text.contains('green');
  harness.styles.resolveAll();
  return harness..load();
}

void main() {
  test('a refused style attribute neither applies nor reads in the CSSOM', () {
    final harness = _judged();
    expect(
      harness.show(
        'const a = document.getElementById("a");'
        'result = [a.style.color, a.getAttribute("style"),'
        ' getComputedStyle(a).color].join("|")',
      ),
      "'|color: red|rgb(0, 0, 0)'",
    );
    expect(
      harness.show(
        'result = getComputedStyle(document.getElementById("b")).color',
      ),
      "'rgb(0, 128, 0)'",
    );
  });

  test('styles script sets through element.style apply', () {
    final harness = _judged();
    expect(
      harness.show(
        'const a = document.getElementById("a");'
        'a.style.background = "blue";'
        'const first = [a.getAttribute("style"), getComputedStyle(a).color,'
        ' getComputedStyle(a).backgroundColor].join("|");'
        'const b = document.getElementById("b");'
        'b.style.cssText = "color: red";'
        'const second = getComputedStyle(b).color;'
        'a.style = "color: red";'
        'result = [first, second, getComputedStyle(a).color].join(" ")',
      ),
      "'background: blue;|rgb(0, 0, 0)|rgb(0, 0, 255) rgb(255, 0, 0) "
      "rgb(255, 0, 0)'",
    );
  });

  test('setAttribute("style") is judged', () {
    final harness = _judged();
    expect(
      harness.show(
        'const b = document.getElementById("b");'
        'b.setAttribute("style", "color: blue");'
        'result = getComputedStyle(b).color',
      ),
      "'rgb(0, 0, 0)'",
    );
  });
}
