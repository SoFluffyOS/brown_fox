import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// Script files that arrive when the test says so.
final class _Network {
  _Network(this.files);

  /// What the server has.
  final Map<String, String> files;

  /// What has arrived.
  final Map<String, String> cache = {};
  final Map<String, void Function(String?)> waiting = {};
  final List<String> requested = [];

  void request(String src, void Function(String? text) done) {
    requested.add(src);
    waiting[src] = done;
  }

  void arrive(String src) {
    final text = files[src];
    if (text != null) cache[src] = text;
    waiting.remove(src)?.call(text);
  }
}

(DomHarness, _Network) open(String html, Map<String, String> files) {
  final network = _Network(files);
  final dom = DomHarness(html);
  dom.runtime
    ..resolveScript = ((src) => network.cache[src])
    ..loadScriptAsync = network.request;
  return (dom, network);
}

void main() {
  group('page scripts', () {
    test('classic scripts wait for their files and run in order', () {
      final (dom, network) = open(
        '<script src="a.js"></script><script>console.log("inline")</script>'
        '<script src="b.js"></script>',
        {'a.js': 'console.log("a")', 'b.js': 'console.log("b")'},
      );
      // Nothing is at hand: both files are asked for before any script runs.
      dom.load();
      expect(network.requested, ['a.js', 'b.js']);
      expect(dom.logs, isEmpty);
      network.arrive('b.js');
      expect(dom.logs, isEmpty);
      network.arrive('a.js');
      expect(dom.logs, ['a', 'inline', 'b']);
      expect(dom.runtime.isDocumentComplete, isTrue);
    });

    test('a script runs once however often files arrive', () {
      final (dom, network) = open('<script src="a.js"></script>', {
        'a.js': 'window.n = (window.n || 0) + 1; console.log("n" + window.n)',
      });
      dom.load();
      network.arrive('a.js');
      network.arrive('a.js');
      dom.advance(100);
      expect(dom.logs, ['n1']);
    });

    test('defer scripts run after the others and before DOMContentLoaded', () {
      final (dom, network) = open(
        '<script defer src="d.js"></script><script src="s.js"></script>'
        '<script>document.addEventListener("DOMContentLoaded", () => '
        'console.log("dcl"))</script>'
        '<script>window.addEventListener("load", () => console.log("load"))'
        '</script>',
        {'d.js': 'console.log("defer")', 's.js': 'console.log("sync")'},
      );
      dom.load();
      network.arrive('d.js');
      expect(dom.logs, isEmpty);
      network.arrive('s.js');
      expect(dom.logs, ['sync', 'defer', 'dcl', 'load']);
    });

    test('defer scripts keep document order whichever arrives first', () {
      final (dom, network) = open(
        '<script defer src="one.js"></script>'
        '<script defer src="two.js"></script>',
        {'one.js': 'console.log(1)', 'two.js': 'console.log(2)'},
      );
      dom.load();
      network.arrive('two.js');
      expect(dom.logs, isEmpty);
      network.arrive('one.js');
      expect(dom.logs, ['1', '2']);
    });

    test('async scripts run when they arrive and load waits for them', () {
      final (dom, network) = open(
        '<script async src="x.js"></script>'
        '<script>document.addEventListener("DOMContentLoaded", () => '
        'console.log("dcl"));window.addEventListener("load", () => '
        'console.log("load"))</script>',
        {'x.js': 'console.log("async")'},
      );
      dom.load();
      expect(dom.logs, ['dcl']);
      expect(dom.runtime.isDocumentComplete, isFalse);
      network.arrive('x.js');
      expect(dom.logs, ['dcl', 'async', 'load']);
      expect(dom.runtime.isDocumentComplete, isTrue);
    });

    test('a failed file is reported and the rest of the page goes on', () {
      final (dom, network) = open(
        '<script src="gone.js"></script><script>console.log("after")</script>',
        {},
      );
      dom.load();
      network.arrive('gone.js');
      expect(dom.logs, contains('after'));
      expect(dom.reports.join(), contains('gone.js'));
    });

    test('without a loader a missing file is an error at once', () {
      final dom = DomHarness(
        '<script src="gone.js"></script><script>console.log("after")</script>',
      )..load();
      expect(dom.logs, contains('after'));
      expect(dom.reports.join(), contains('gone.js'));
    });

    test('modules wait for the files they import', () {
      final (dom, network) = open(
        '<script type="module" src="main.js"></script>',
        {
          'main.js':
              'import { dep } from "./dep.js"; console.log("main", dep);',
          'dep.js':
              'import { leaf } from "./leaf.js"; export const dep = "d" + leaf; console.log("dep");',
          'leaf.js': 'export const leaf = "L"; console.log("leaf");',
        },
      );
      dom.load();
      expect(network.requested, ['main.js']);
      network.arrive('main.js');
      expect(network.requested, ['main.js', 'dep.js']);
      network.arrive('dep.js');
      expect(dom.logs, isEmpty);
      expect(network.requested, ['main.js', 'dep.js', 'leaf.js']);
      network.arrive('leaf.js');
      expect(dom.logs, ['leaf', 'dep', 'main dL']);
      expect(dom.reports, isEmpty);
    });

    test('a script element added by script runs when its file arrives', () {
      final (dom, network) = open(
        '<script>var s = document.createElement("script");'
        's.src = "late.js"; document.head.appendChild(s);'
        'console.log("added")</script>',
        {'late.js': 'console.log("late")'},
      );
      dom.load();
      expect(dom.logs, ['added']);
      expect(network.requested, ['late.js']);
      network.arrive('late.js');
      expect(dom.logs, ['added', 'late']);
    });

    test('import() of a module that is not in yet settles when it is', () {
      final (dom, network) = open(
        '<script>import("./chunk.js").then(m => console.log("got", m.v));'
        'console.log("asked")</script>',
        {'chunk.js': 'export const v = 7;'},
      );
      dom.load();
      expect(dom.logs, ['asked']);
      network.arrive('chunk.js');
      expect(dom.logs, ['asked', 'got 7']);
    });

    test('a disposed runtime ignores files that arrive later', () {
      final (dom, network) = open('<script src="a.js"></script>', {
        'a.js': 'console.log("a")',
      });
      dom.load();
      dom.runtime.dispose();
      network.arrive('a.js');
      expect(dom.logs, isEmpty);
    });
  });
}
