import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

void main() {
  const page =
      '<html><body><div id="a">a</div><div id="b">b</div></body></html>';

  void place(
    DomHarness dom,
    String id,
    double x,
    double y,
    double width,
    double height,
  ) {
    dom.environment.boxes[dom.byId(id)] = (
      x: x,
      y: y,
      width: width,
      height: height,
    );
  }

  group('IntersectionObserver', () {
    test('reports the first state and then changes as the page scrolls', () {
      final dom = DomHarness(page).load();
      dom.environment
        ..viewportWidth = 400
        ..viewportHeight = 300;
      place(dom, 'a', 0, 10, 100, 50);
      place(dom, 'b', 0, 1000, 100, 50);
      dom.runtime.runScript(
        'const seen = [];'
        'const io = new IntersectionObserver((entries) => {'
        '  for (const e of entries) seen.push(e.target.id + ":" + e.isIntersecting + ":" + e.intersectionRatio.toFixed(1));'
        '});'
        'io.observe(document.getElementById("a")); io.observe(document.getElementById("b"));',
      );
      expect(dom.runtime.needsFrame, isTrue);
      dom.advance(16);
      expect(eval(dom, 'seen.join()'), 'a:true:1.0,b:false:0.0');
      dom.environment.scrollY = 900;
      dom.advance(16);
      expect(eval(dom, 'seen.slice(2).join()'), 'a:false:0.0,b:true:1.0');
    });

    test('thresholds fire as more of the element shows', () {
      final dom = DomHarness(page).load();
      dom.environment
        ..viewportWidth = 400
        ..viewportHeight = 300;
      place(dom, 'a', 0, 250, 100, 100);
      dom.runtime.runScript(
        'const ratios = [];'
        'new IntersectionObserver((entries) => entries.forEach(e => ratios.push(e.intersectionRatio.toFixed(2))), '
        '{ threshold: [0, 0.5, 1] }).observe(document.getElementById("a"));',
      );
      dom.advance(16);
      dom.environment.scrollY = 100;
      dom.advance(16);
      dom.environment.scrollY = 150;
      dom.advance(16);
      expect(eval(dom, 'ratios.join()'), '0.50,1.00');
    });

    test('rootMargin widens the root and disconnect stops observing', () {
      final dom = DomHarness(page).load();
      dom.environment
        ..viewportWidth = 400
        ..viewportHeight = 300;
      place(dom, 'a', 0, 340, 100, 50);
      dom.runtime.runScript(
        'let hits = 0;'
        'const io = new IntersectionObserver(e => { hits += e.filter(x => x.isIntersecting).length; }, { rootMargin: "100px" });'
        'io.observe(document.getElementById("a"));',
      );
      dom.advance(16);
      expect(eval(dom, 'hits'), '1');
      dom.runtime.runScript('io.disconnect();');
      expect(dom.runtime.needsFrame, isFalse);
    });
  });

  group('checks while the view owes layout', () {
    test('wait for the frames to lay out, and not for long', () {
      final dom = DomHarness(page).load();
      dom.environment
        ..viewportWidth = 400
        ..viewportHeight = 300;
      place(dom, 'a', 0, 10, 100, 50);
      dom.runtime.runScript(
        'const seen = [];'
        'new IntersectionObserver((entries) => {'
        '  for (const e of entries) seen.push(e.target.id + ":" + e.isIntersecting);'
        '}).observe(document.getElementById("a"));',
      );
      dom.environment.layoutOwed = true;
      final reads = dom.environment.layoutReads;
      dom.advance(16);
      dom.advance(16);
      expect(eval(dom, 'seen.length'), '0');
      expect(dom.environment.layoutReads, reads);
      dom.environment.layoutOwed = false;
      dom.advance(16);
      expect(eval(dom, 'seen.join()'), 'a:true');
      // A check that waited long enough lays out itself.
      dom.environment
        ..layoutOwed = true
        ..scrollY = 900;
      for (var tick = 0; tick <= 30; tick++) {
        dom.advance(16);
      }
      expect(eval(dom, 'seen.join()'), 'a:true,a:false');
    });
  });

  group('ResizeObserver', () {
    test('fires with the first size and again when it changes', () {
      final dom = DomHarness(page).load();
      place(dom, 'a', 0, 0, 120, 40);
      dom.runtime.runScript(
        'const sizes = [];'
        'new ResizeObserver(entries => entries.forEach(e => sizes.push(e.contentRect.width + "x" + e.contentRect.height)))'
        '.observe(document.getElementById("a"));',
      );
      dom.advance(16);
      place(dom, 'a', 0, 0, 200, 40);
      dom.runtime.runScript('document.getElementById("a").className = "wide";');
      dom.advance(16);
      dom.advance(16);
      expect(eval(dom, 'sizes.join()'), '120x40,200x40');
    });
  });

  group('MutationObserver', () {
    test('child list changes are delivered after the script', () {
      final dom = DomHarness(page).load();
      dom.runtime.runScript(
        'const log = [];'
        'const mo = new MutationObserver((records) => records.forEach(r => log.push(r.type + ":" + r.addedNodes.length + ":" + r.removedNodes.length)));'
        'mo.observe(document.body, { childList: true });'
        'const p = document.createElement("p"); document.body.appendChild(p);'
        'document.body.removeChild(p); log.push("sync");',
      );
      expect(eval(dom, 'log.join()'), 'sync,childList:1:0,childList:0:1');
    });

    test('attribute changes keep the old value when asked', () {
      final dom = DomHarness(page).load();
      dom.runtime.runScript(
        'const log = [];'
        'const target = document.getElementById("a"); target.setAttribute("title", "one");'
        'new MutationObserver((records) => records.forEach(r => log.push(r.attributeName + ":" + r.oldValue)))'
        '.observe(target, { attributes: true, attributeOldValue: true });'
        'target.setAttribute("title", "two"); target.setAttribute("lang", "en");',
      );
      expect(eval(dom, 'log.join()'), 'title:one,lang:null');
    });

    test('subtree and attributeFilter narrow what is seen', () {
      final dom = DomHarness(
        '<html><body><div id="a"><span id="s">x</span></div></body></html>',
      ).load();
      dom.runtime.runScript(
        'const log = [];'
        'new MutationObserver((records) => records.forEach(r => log.push(r.target.id + ":" + r.attributeName)))'
        '.observe(document.getElementById("a"), { attributes: true, subtree: true, attributeFilter: ["class"] });'
        'const s = document.getElementById("s"); s.className = "on"; s.id = "t"; s.id = "s";',
      );
      expect(eval(dom, 'log.join()'), 's:class');
    });

    test('takeRecords empties the queue', () {
      final dom = DomHarness(page).load();
      dom.runtime.runScript(
        'const mo = new MutationObserver(() => {});'
        'mo.observe(document.body, { childList: true });'
        'document.body.appendChild(document.createElement("i"));'
        'globalThis.taken = mo.takeRecords().length;',
      );
      expect(eval(dom, 'taken'), '1');
    });
  });
}
