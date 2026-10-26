import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness _judged() {
  final harness = DomHarness(
    '<html><body><div id="a" style="color: red">a</div>'
    '<div id="b" style="color: green">b</div></body></html>',
  );
  harness.styles.styleAttributes.judge = (_, text) => text.contains('green');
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

  test('a refused setAttribute("style") keeps the style that applied', () {
    final harness = _judged();
    expect(
      harness.show(
        'const a = document.getElementById("a");'
        'const b = document.getElementById("b");'
        'b.setAttribute("style", "color: blue");'
        'a.setAttribute("style", "color: blue");'
        'result = [getComputedStyle(b).color, b.style.cssText,'
        ' b.getAttribute("style"), getComputedStyle(a).color].join("|")',
      ),
      "'rgb(0, 128, 0)|color: green;|color: blue|rgb(0, 0, 0)'",
    );
  });

  test(
    'what script wrote through the CSSOM stays when a refused text comes',
    () {
      final harness = _judged();
      expect(
        harness.show(
          'const b = document.getElementById("b");'
          'b.style.color = "blue";'
          'b.setAttribute("style", "color: purple");'
          'result = [getComputedStyle(b).color, b.style.cssText].join("|")',
        ),
        "'rgb(0, 0, 255)|color: blue;'",
      );
    },
  );
}
