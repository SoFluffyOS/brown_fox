import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page =
    '<html><body><ul id="list"><li>a</li><!-- c --><li>b</li></ul></body></html>';

void main() {
  test('childNodes and children are one live list per node', () {
    final dom = DomHarness(_page);
    expect(
      dom.run('''
        const ul = document.getElementById('list');
        const nodes = ul.childNodes, kids = ul.children;
        const same = nodes === ul.childNodes && kids === ul.children;
        const before = [nodes.length, kids.length, ul.childElementCount].join();
        ul.appendChild(document.createElement('li'));
        ul.insertBefore(document.createTextNode('t'), ul.firstChild);
        ul.removeChild(ul.children[0]);
        result = [same, before, nodes.length, kids.length, ul.childElementCount,
          kids[kids.length - 1].tagName, nodes[0].nodeType].join('|');'''),
      'true|3,2,2|4|2|2|LI|3',
    );
  });

  test('a loop over children.length with index reads is linear', () {
    final dom = DomHarness(_page);
    dom.vm.fuel = 1 << 60;
    final watch = Stopwatch()..start();
    final total = dom.run('''
      const ul = document.getElementById('list');
      for (let i = 0; i < 6000; i++) ul.appendChild(document.createElement('li'));
      let n = 0;
      for (let k = 0; k < 5; k++) {
        for (let i = 0; i < ul.children.length; i++) { if (ul.children[i].tagName === 'LI') n++; }
        for (let i = 0; i < ul.childNodes.length; i++) { if (ul.childNodes[i].nodeType === 1) n++; }
      }
      result = n;''');
    watch.stop();
    expect(total, 60020);
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });

  test(
    'lists kept across random insertions, moves and removals stay right',
    () {
      final dom = DomHarness(_page);
      dom.vm.fuel = 1 << 60;
      expect(
        dom.run('''
        var seed = 12345;
        function rnd(n) { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n; }
        var parents = [document.getElementById('list'), document.createElement('div'), document.createDocumentFragment()];
        var lists = parents.map(p => [p.childNodes, p.children]);
        var made = 0;
        function fresh() {
          made++;
          switch (rnd(3)) {
            case 0: return document.createElement('li');
            case 1: return document.createTextNode('t' + made);
            default: return document.createComment('c' + made);
          }
        }
        function walk(p) { var out = []; for (var n = p.firstChild; n; n = n.nextSibling) out.push(n); return out; }
        function walkElements(p) { var out = []; for (var n = p.firstElementChild; n; n = n.nextElementSibling) out.push(n); return out; }
        var bad = [];
        function check(step, label) {
          parents.forEach(function (p, i) {
            var truth = walk(p), kids = walkElements(p);
            var nodes = lists[i][0], children = lists[i][1];
            var same = nodes.length === truth.length && children.length === kids.length;
            for (var k = 0; same && k < truth.length; k++) if (nodes[k] !== truth[k] || nodes.item(k) !== truth[k]) same = false;
            for (var k = 0; same && k < kids.length; k++) if (children[k] !== kids[k]) same = false;
            if (!same) bad.push(step + ':' + label + ':' + i);
          });
        }
        for (var step = 0; step < 600; step++) {
          var p = parents[rnd(3)];
          var kids = walk(p);
          var label;
          switch (rnd(9)) {
            case 0: p.appendChild(fresh()); label = 'append'; break;
            case 1: p.insertBefore(fresh(), kids.length ? kids[rnd(kids.length)] : null); label = 'insertBefore'; break;
            case 2: p.insertBefore(fresh(), p.firstChild); label = 'prepend'; break;
            case 3: if (kids.length) p.removeChild(kids[rnd(kids.length)]); label = 'removeChild'; break;
            case 4: if (kids.length) kids[rnd(kids.length)].remove(); label = 'remove'; break;
            case 5: var q = parents[rnd(3)]; var qk = walk(q); if (qk.length && q !== p && !qk[0].contains(p)) { p.appendChild(qk[rnd(qk.length)]); } label = 'moveBetween'; break;
            case 6: if (kids.length > 1) p.insertBefore(kids[rnd(kids.length)], kids[rnd(kids.length)]); label = 'moveWithin'; break;
            case 7: if (kids.length) p.replaceChild(fresh(), kids[rnd(kids.length)]); label = 'replace'; break;
            default: if (rnd(4) == 0) p.setAttribute('data-x', String(step)); else if (rnd(3) == 0) p.textContent = 'x'; else p.append(fresh(), fresh()); label = 'other'; break;
          }
          check(step, label);
        }
        result = bad.length + ' ' + bad.slice(0, 3).join(',') + ' ' + made;'''),
        startsWith('0 '),
      );
    },
  );

  test(
    'inserting at the front and removing at the end keeps length reads cheap',
    () {
      final dom = DomHarness(_page);
      dom.vm.fuel = 1 << 60;
      final watch = Stopwatch()..start();
      final total = dom.run('''
      const ul = document.getElementById('list');
      let s = 0;
      for (let i = 0; i < 20000; i++) {
        const li = document.createElement('li');
        li.className = 'row';
        ul.insertBefore(li, ul.firstChild);
        if (i % 3 == 0) ul.removeChild(ul.lastChild);
        s += ul.childNodes.length + ul.children.length;
      }
      result = s;''');
      watch.stop();
      expect(total, 266786663);
      expect(watch.elapsedMilliseconds, lessThan(3000));
    },
  );

  test('a list read before an attribute change is still the same list', () {
    final dom = DomHarness(_page);
    expect(
      dom.run(
        '''
        const ul = document.getElementById('list');
        const kids = ul.children, nodes = ul.childNodes;
        const before = kids.length;
        ul.setAttribute('class', 'x');
        ul.firstElementChild.setAttribute('id', 'first');
        ul.appendChild(document.createElement('li'));
        result = [before, kids.length, nodes.length, kids === ul.children].join();''',
      ),
      '2,3,4,true',
    );
  });
}
