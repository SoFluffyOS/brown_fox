import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page(
  Map<String, String> files, {
  String main = 'main.js',
  String extra = '',
}) {
  final dom = DomHarness(
    '<html><head>$extra<script type="module" src="$main"></script></head><body></body></html>',
    scripts: files,
  );
  return dom.load();
}

void main() {
  group('ES modules', () {
    test('named and default imports run after their dependencies', () {
      final dom = page({
        'main.js':
            'import add, { PI, double as dbl } from "./math.js"; console.log("main", add(1, 2), PI, dbl(4));',
        'math.js':
            'console.log("math loaded"); export default function add(a, b) { return a + b } export const PI = 3; export function double(x) { return x * 2 }',
      });
      expect(dom.logs, ['math loaded', 'main 3 3 8']);
      expect(dom.reports, isEmpty);
    });

    test('imports are live bindings', () {
      final dom = page({
        'main.js':
            'import { count, inc } from "./counter.js"; console.log(count); inc(); inc(); console.log(count);',
        'counter.js': 'export let count = 0; export function inc() { count++ }',
      });
      expect(dom.logs, ['0', '2']);
    });

    test('namespace imports and re-exports', () {
      final dom = page({
        'main.js':
            'import * as ns from "./index.js"; console.log(Object.keys(ns).join(), ns.a, ns.b, ns.c, typeof ns.default);',
        'index.js':
            'export { a } from "./a.js"; export * from "./b.js"; export { x as c } from "./a.js"; export default 1;',
        'a.js': 'export const a = "A"; export const x = "X";',
        'b.js': 'export const b = "B"; export default "ignored";',
      });
      expect(dom.logs, ['a,b,c,default A B X number']);
      expect(dom.reports, isEmpty);
    });

    test('export forms: declarations, lists, classes and anonymous defaults', () {
      final dom = page({
        'main.js':
            'import K, { k1, k2 as two, C, f } from "./e.js"; console.log(K(), k1, two, new C().v, f());',
        'e.js':
            'const k1 = 1, k2 = 2; export { k1, k2 }; export class C { get v() { return "c" } } export function f() { return "f" } export default () => "dflt";',
      });
      expect(dom.logs, ['dflt 1 2 c f']);
      expect(dom.reports, isEmpty);
    });

    test('a module runs once however often it is imported', () {
      final dom = page({
        'main.js': 'import "./a.js"; import "./b.js"; import "./shared.js";',
        'a.js': 'import "./shared.js"; console.log("a");',
        'b.js': 'import "./shared.js"; console.log("b");',
        'shared.js': 'console.log("shared");',
      });
      expect(dom.logs, ['shared', 'a', 'b']);
    });

    test('cycles see hoisted functions of the other side', () {
      final dom = page({
        'main.js': 'import { ping } from "./a.js"; console.log(ping(3));',
        'a.js':
            'import { pong } from "./b.js"; export function ping(n) { return n <= 0 ? "done" : pong(n - 1) }',
        'b.js':
            'import { ping } from "./a.js"; export function pong(n) { return ping(n) }',
      });
      expect(dom.logs, ['done']);
      expect(dom.reports, isEmpty);
    });

    test('import.meta.url and module scope', () {
      final dom = page({
        'main.js':
            'var hidden = 1; console.log(import.meta.url.endsWith("main.js"), typeof window.hidden, typeof this);',
      });
      expect(dom.logs.single, startsWith('true undefined'));
    });

    test('dynamic import returns a promise of the namespace', () {
      final dom = page({
        'main.js':
            'import("./lazy.js").then(m => console.log("lazy", m.value, m.default));',
        'lazy.js': 'export const value = 5; export default "d";',
      });
      dom.advance(10);
      expect(dom.logs, ['lazy 5 d']);
    });

    test('dynamic import of a missing module rejects', () {
      final dom = page({
        'main.js':
            'import("./nope.js").catch(e => console.log("failed", e.name));',
      });
      dom.advance(10);
      expect(dom.logs, ['failed TypeError']);
    });

    test('top-level await', () {
      final dom = page({
        'main.js': 'import { v } from "./slow.js"; console.log("main", v);',
        'slow.js':
            'export const v = await Promise.resolve(42); console.log("slow done");',
      });
      dom.advance(10);
      expect(dom.logs, ['slow done', 'main 42']);
      expect(dom.reports, isEmpty);
    });

    test('inline modules and import maps', () {
      final dom = DomHarness(
        '<html><head><script type="importmap">{"imports":{"lib":"./lib.js"}}</script>'
        '<script type="module">import { n } from "lib"; console.log("inline", n);</script></head><body></body></html>',
        scripts: {
          './lib.js': 'export const n = 7;',
          'lib.js': 'export const n = 7;',
        },
      ).load();
      dom.advance(10);
      expect(dom.logs, ['inline 7']);
      expect(dom.reports, isEmpty);
    });

    test('modules run after classic scripts and before load events', () {
      final dom = DomHarness(
        '<html><head><script type="module" src="m.js"></script><script>console.log("classic");</script></head><body></body></html>',
        scripts: {
          'm.js':
              'console.log("module"); document.addEventListener("DOMContentLoaded", () => console.log("dcl"));',
        },
      ).load();
      expect(dom.logs, ['classic', 'module', 'dcl']);
    });

    test('errors are reported and do not stop other scripts', () {
      final dom = page({
        'main.js': 'import { missing } from "./gone.js"; console.log("never");',
      });
      expect(dom.logs.where((line) => line == 'never'), isEmpty);
      expect(dom.reports, isNotEmpty);
    });

    test('assigning to an import is an error', () {
      final dom = page({
        'main.js':
            'import { x } from "./x.js"; try { x = 2 } catch (e) { console.log(e.name) }',
        'x.js': 'export let x = 1;',
      });
      expect(dom.logs, ['TypeError']);
    });

    test('bare specifiers without an import map fail clearly', () {
      final dom = page({'main.js': 'import "lodash";'});
      expect(
        dom.reports.single,
        contains('Failed to resolve module specifier'),
      );
    });
  });
}
