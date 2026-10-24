import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page = '''
<html><body>
<ul id="list"><li class="a" id="one">1</li><li class="b" name="two">2</li><!--c--><li class="a">3</li></ul>
<form id="f"><input name="q"><select id="s"><option>x</option><option>y</option></select></form>
<p class="a"></p>
</body></html>
''';

String eval(String source) => DomHarness(_page).show(source);

void main() {
  group('classes', () {
    test('lists are instances of NodeList and HTMLCollection', () {
      expect(
        eval('''
          var list = document.getElementById('list');
          result = [
            list.childNodes instanceof NodeList,
            list.children instanceof HTMLCollection,
            list.querySelectorAll('li') instanceof NodeList,
            document.getElementsByTagName('li') instanceof HTMLCollection,
            document.getElementsByClassName('a') instanceof HTMLCollection,
            document.forms instanceof HTMLCollection,
            document.getElementsByName('q') instanceof NodeList,
            Array.isArray(list.children), Array.isArray(list.childNodes),
            Object.prototype.toString.call(list.children),
            Object.prototype.toString.call(list.childNodes),
            typeof NodeList, NodeList.name,
          ].join('|');
        '''),
        "'true|true|true|true|true|true|true|false|false|[object HTMLCollection]|[object NodeList]|function|NodeList'",
      );
    });

    test('the constructors are illegal', () {
      expect(
        eval('''
          var out = [];
          try { new NodeList(); } catch (e) { out.push(e.name); }
          try { HTMLCollection(); } catch (e) { out.push(e.name); }
          result = out.join();
        '''),
        "'TypeError,TypeError'",
      );
    });

    test('prototype methods exist and are not own properties', () {
      expect(
        eval('''
          var p = NodeList.prototype, h = HTMLCollection.prototype;
          result = [
            typeof p.forEach, typeof p.item, typeof p.entries, typeof p.keys,
            typeof p.values, typeof p[Symbol.iterator],
            typeof h.item, typeof h.namedItem, typeof h[Symbol.iterator],
            typeof h.forEach,
            document.querySelectorAll('li').hasOwnProperty('forEach'),
          ].join('|');
        '''),
        "'function|function|function|function|function|function|function|function|function|undefined|false'",
      );
    });
  });

  group('access', () {
    test('length, index, item and out of range', () {
      expect(
        eval('''
          var kids = document.getElementById('list').childNodes;
          var els = document.getElementById('list').children;
          result = [kids.length, els.length, kids[1].textContent,
            els[1].textContent, els.item(2).textContent, String(els.item(9)),
            String(els[9]), String(kids.item(-1)), els['1'] === els.item(1),
            kids[2].nodeType, 2 in els, 3 in els].join('|');
        '''),
        "'4|3|2|2|3|null|undefined|null|true|8|true|false'",
      );
    });

    test('namedItem and named properties of an HTMLCollection', () {
      expect(
        eval('''
          var els = document.getElementById('list').children;
          var form = document.getElementById('f').elements;
          result = [els.namedItem('one').textContent,
            els.namedItem('two').textContent, String(els.namedItem('none')),
            els.one.textContent, els['two'].textContent,
            form.q.name, form.s.id, form.length].join('|');
        '''),
        "'1|2|null|1|2|q|s|2'",
      );
    });

    test('node identity is kept', () {
      expect(
        eval('''
          var list = document.getElementById('list');
          result = [list.children[0] === document.getElementById('one'),
            list.querySelectorAll('li')[0] === list.firstElementChild,
            list.childNodes[0] === list.firstChild].join('|');
        '''),
        "'true|true|true'",
      );
    });
  });

  group('iteration', () {
    test('for of, spread, Array.from and entries', () {
      expect(
        eval('''
          var items = document.querySelectorAll('li');
          var a = []; for (var li of items) a.push(li.textContent);
          var els = document.getElementById('list').children;
          var b = [...els].map(e => e.id || '-');
          var c = Array.from(items, e => e.textContent);
          var d = []; for (var [i, e] of items.entries()) d.push(i + e.textContent);
          var k = [...items.keys()];
          var v = [...items.values()].length;
          result = [a, b, c, d, k, v].join('|');
        '''),
        "'1,2,3|one,-,-|1,2,3|01,12,23|0,1,2|3'",
      );
    });

    test('forEach passes element, index and the list', () {
      expect(
        eval('''
          var items = document.querySelectorAll('li');
          var out = [];
          items.forEach(function (el, i, list) {
            out.push(el.textContent + i + (list === items) + this.tag);
          }, { tag: '!' });
          result = out.join();
        '''),
        "'10true!,21true!,32true!'",
      );
    });

    test('generic array methods work through call', () {
      expect(
        eval('''
          var items = document.querySelectorAll('li');
          var els = document.getElementById('list').children;
          result = [
            Array.prototype.map.call(items, e => e.textContent).join(''),
            Array.prototype.slice.call(els, 1).length,
            Array.prototype.filter.call(els, e => e.className === 'a').length,
            Array.prototype.indexOf.call(els, els[2]),
            [].concat(Array.from(els)).length,
            Object.keys(els).join(),
            JSON.stringify(Object.keys(items)),
          ].join('|');
        '''),
        '\'123|2|2|2|3|0,1,2|["0","1","2"]\'',
      );
    });
  });

  group('live and static', () {
    test('children and childNodes follow edits', () {
      expect(
        eval('''
          var list = document.getElementById('list');
          var els = list.children, kids = list.childNodes;
          var before = [els.length, kids.length];
          list.appendChild(document.createElement('li'));
          list.insertBefore(document.createTextNode('t'), list.firstChild);
          list.firstElementChild.remove();
          result = before.concat([els.length, kids.length]).join();
        '''),
        "'3,4,3,5'",
      );
    });

    test('getElementsBy* follow edits and attribute changes', () {
      expect(
        eval('''
          var byClass = document.getElementsByClassName('a');
          var byTag = document.getElementsByTagName('li');
          var all = document.getElementsByTagName('*');
          var named = document.getElementsByName('two');
          var out = [byClass.length, byTag.length, named.length];
          document.getElementById('one').className = 'b';
          out.push(byClass.length);
          document.getElementById('one').classList.add('a');
          out.push(byClass.length);
          document.body.appendChild(Object.assign(document.createElement('li'), { className: 'a' }));
          out.push(byClass.length, byTag.length);
          document.getElementById('one').setAttribute('name', 'two');
          out.push(named.length);
          document.getElementById('one').removeAttribute('name');
          out.push(named.length, all.length > 10);
          result = out.join();
        '''),
        "'3,3,1,2,3,4,4,2,1,true'",
      );
    });

    test('querySelectorAll results are static', () {
      expect(
        eval('''
          var items = document.querySelectorAll('li');
          document.getElementById('list').appendChild(document.createElement('li'));
          document.getElementById('one').remove();
          result = [items.length, items[0].textContent, document.querySelectorAll('li').length].join();
        '''),
        "'3,1,3'",
      );
    });

    test('a loop over a live list stays linear', () {
      final dom = DomHarness(
        '<html><body>${'<i class="x"></i>' * 3000}</body></html>',
      );
      final watch = Stopwatch()..start();
      final value = dom.show('''
        var els = document.getElementsByTagName('i');
        var n = 0;
        for (var i = 0; i < els.length; i++) { if (els[i].className === 'x') n++; }
        result = n;
      ''');
      expect(value, '3000');
      expect(watch.elapsedMilliseconds, lessThan(1500));
    });

    test('removing while looping drains the list', () {
      expect(
        eval('''
          var els = document.getElementById('list').children;
          while (els.length) els[0].remove();
          result = document.getElementById('list').children.length;
        '''),
        '0',
      );
    });
  });

  group('other producers', () {
    test('select options, form elements and document collections', () {
      expect(
        eval('''
          var s = document.getElementById('s');
          result = [s.options.length, s.options[1].textContent,
            s.options instanceof HTMLCollection,
            document.forms.length, document.forms[0].id,
            document.images.length, document.scripts.length,
            document.links.length].join('|');
        '''),
        "'2|y|true|1|f|0|0|0'",
      );
    });

    test('element methods accept the lists', () {
      expect(
        eval('''
          var holder = document.createElement('div');
          holder.append(...document.getElementById('list').querySelectorAll('li'));
          result = holder.children.length + ':' + holder.childNodes.length;
        '''),
        "'3:3'",
      );
    });
  });
}
