import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('setting document.body appends a body to a document without one and '
      'replaces the body of one that has it', () {
    final dom = DomHarness(
      '<html><head></head><body><p id="p">x</p></body></html>',
    )..load();
    expect(
      dom.run('''
        var log = [];
        document.documentElement.removeChild(document.body);
        log.push(document.body === null);
        var made = document.createElement("body");
        document.body = made;
        log.push(document.body === made, made.parentNode.nodeName,
          document.documentElement.children.length);
        try { document.body = document.createElement("div"); log.push("set"); }
        catch (e) { log.push(e.name); }
        var other = document.createElement("body");
        document.body = other;
        log.push(document.body === other, made.parentNode === null,
          document.documentElement.children.length);
        result = log.join(" ");
      '''),
      'true true HTML 2 HierarchyRequestError true true 2',
    );
  });
}
