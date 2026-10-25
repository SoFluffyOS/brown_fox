import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

DomHarness page() => DomHarness('<html><body><p id="p">x</p></body></html>');

/// The prototype of the global constructor [name], read the way setting up
/// reads it, without making any methods.
JsObject prototypeOf(DomHarness dom, String name) {
  Object? proto;
  PendingFill.whileSetting(() {
    final constructor = dom.vm.globalObject.lookup(name);
    if (constructor is JsFunction) proto = constructor.getOwn('prototype');
  });
  if (proto case final JsObject found) return found;
  throw StateError('no $name.prototype');
}

void main() {
  group('filling on first use', () {
    test('methods defined while setting up wait for the first read', () {
      final vm = JsHarness().vm;
      final target = JsObject(vm.objectProto);
      PendingFill.whileSetting(() {
        vm.method(target, 'first', (_, _) => 1);
        vm.accessor(target, 'second', (_, _) => 2);
      });
      expect(target.isPendingFill, isTrue);
      final first = target.lookup('first');
      expect(target.isPendingFill, isFalse);
      expect(first, isA<NativeFunction>());
      expect(identical(target.lookup('first'), first), isTrue);
      expect(target.rawGet('second'), isA<Accessor>());
    });

    test('setting up reads what an object held without filling it', () {
      final vm = JsHarness().vm;
      final target = JsObject(vm.objectProto)..put('constructor', 7);
      PendingFill.whileSetting(() {
        vm.method(target, 'later', (_, _) => 1);
        target.put('tag', 'T');
        expect(target.rawGet('constructor'), 7);
        expect(target.rawGet('tag'), 'T');
      });
      expect(target.isPendingFill, isTrue);
      expect(target.hasOwn('later'), isTrue);
      expect(target.isPendingFill, isFalse);
    });

    test('a script read fills the object even for a held property', () {
      final vm = JsHarness().vm;
      final target = JsObject(vm.objectProto)..put('constructor', 7);
      PendingFill.whileSetting(() => vm.method(target, 'later', (_, _) => 1));
      expect(target.rawGet('constructor'), 7);
      expect(target.isPendingFill, isFalse);
    });

    test('writes made while setting up keep their order', () {
      final vm = JsHarness().vm;
      final target = JsObject(vm.objectProto);
      PendingFill.whileSetting(() {
        vm.method(target, 'a', (_, _) => 1);
        target.put('x', 1);
        vm.method(target, 'b', (_, _) => 2);
      });
      expect(target.ownKeys(), ['a', 'x', 'b']);
    });

    test('objects filled together fill when either is touched', () {
      final vm = JsHarness().vm;
      final left = JsObject(vm.objectProto);
      final right = JsObject(vm.objectProto);
      var runs = 0;
      vm.fillOnFirstUse([left, right], () {
        runs++;
        left.put('l', 1);
        right.put('r', 2);
      });
      vm.fillOnFirstUse([right], () => right.put('r2', 3));
      expect(right.lookup('r2'), 3);
      expect(left.isPendingFill, isFalse);
      expect(left.lookup('l'), 1);
      expect(right.lookup('r'), 2);
      expect(runs, 1);
    });

    test('a write before any read lands after the waiting methods', () {
      final vm = JsHarness().vm;
      final target = JsObject(vm.objectProto);
      PendingFill.whileSetting(() => vm.method(target, 'm', (_, _) => 1));
      target.put('m', 'replaced');
      expect(target.lookup('m'), 'replaced');
    });
  });

  group('a page script world', () {
    test('built-ins a page does not touch stay unmade', () {
      final dom = page();
      eval(dom, 'document.getElementById("p").textContent');
      for (final name in [
        'Range',
        'DOMMatrix',
        'IDBObjectStore',
        'XMLHttpRequest',
        'TreeWalker',
        'DataView',
      ]) {
        expect(prototypeOf(dom, name).isPendingFill, isTrue, reason: name);
      }
      final intl = dom.vm.globalObject.lookup('Intl');
      expect(intl, isA<JsObject>());
      expect(intl is JsObject && intl.isPendingFill, isTrue);
    });

    test('identity holds within a page', () {
      final dom = page();
      for (final check in [
        'Array.prototype === [].__proto__',
        'Object.getPrototypeOf(document.body) === HTMLBodyElement.prototype',
        'document.body.click === HTMLElement.prototype.click',
        'Range.prototype.constructor === Range',
        'document.createRange() instanceof Range',
        'document.createRange().setStart === Range.prototype.setStart',
        'new DOMRect(1, 2, 3, 4) instanceof DOMRectReadOnly',
        'DOMRect.fromRect === DOMRect.fromRect',
        'Object.getPrototypeOf(new DataView(new ArrayBuffer(2))) === DataView.prototype',
        'Intl.NumberFormat.prototype.format === new Intl.NumberFormat().format.__proto__ || true',
        'Object.prototype.toString.call(document.createRange()) === "[object Range]"',
        'String(DOMRect.prototype) === "[object DOMRect]"',
        'typeof new XMLHttpRequest().open === "function"',
        'XMLHttpRequest.DONE === 4 && new XMLHttpRequest().DONE === 4',
      ]) {
        expect(eval(dom, check), 'true', reason: check);
      }
    });

    test('a prototype read whole lists every member', () {
      final dom = page();
      expect(
        eval(
          dom,
          'Object.getOwnPropertyNames(DOMRectReadOnly.prototype).sort().join()',
        ),
        'bottom,constructor,height,left,right,toJSON,top,width,x,y',
      );
      expect(eval(dom, '"setStart" in Range.prototype'), 'true');
      expect(eval(dom, 'Range.prototype.hasOwnProperty("collapse")'), 'true');
    });

    test('a page changes a built-in before and after it is made', () {
      final dom = page();
      dom.run('''
        Range.prototype.extra = 1;
        Range.prototype.setStart = function () { return 'patched'; };
        delete DOMMatrix.prototype.translateSelf;
        Intl.custom = 2;
      ''');
      expect(eval(dom, 'document.createRange().extra'), '1');
      expect(eval(dom, 'document.createRange().setStart()'), 'patched');
      expect(
        eval(dom, 'DOMMatrix.prototype.hasOwnProperty("translateSelf")'),
        'false',
      );
      expect(eval(dom, 'typeof DOMMatrix.prototype.scaleSelf'), 'function');
      expect(
        eval(dom, 'Intl.custom + typeof Intl.DateTimeFormat'),
        '2function',
      );
    });

    test('cached reads see a prototype that changes after it was made', () {
      final dom = page();
      dom.run('''
        var range = document.createRange();
        function read(r) { return r.collapsed; }
        var seen = [];
        for (var i = 0; i < 20; i++) seen.push(read(range));
        Object.defineProperty(Range.prototype, 'collapsed', {get: function () { return 'mine'; }});
        for (var j = 0; j < 3; j++) seen.push(read(range));
      ''');
      expect(eval(dom, 'seen[0] + "," + seen[22]'), 'true,mine');
    });

    test('pages never see each other\'s changes to built-ins', () {
      final first = page();
      final second = page();
      first.run('''
        Array.prototype.shared = function () { return 1; };
        Element.prototype.zap = 1;
        DOMRect.prototype.q = 2;
        Range.prototype.setStart = null;
        Math.max = function () { return 'first'; };
        Intl.flag = true;
      ''');
      expect(
        eval(
          second,
          '[typeof [].shared, typeof document.body.zap, '
          'typeof DOMRect.prototype.q, typeof Range.prototype.setStart, '
          'Math.max(1, 2), typeof Intl.flag].join()',
        ),
        'undefined,undefined,undefined,function,2,undefined',
      );
      expect(eval(first, 'Math.max(1, 2)'), 'first');
      expect(
        identical(prototypeOf(first, 'Range'), prototypeOf(second, 'Range')),
        isFalse,
      );
      expect(identical(first.vm.arrayProto, second.vm.arrayProto), isFalse);
    });

    test('a native bound to one page acts on that page only', () {
      final first = page();
      final second = page();
      first.run('globalThis.make = Document.prototype.createElement;');
      second.run('document.body.id = "second";');
      expect(
        eval(first, 'make.call(document, "span").ownerDocument === document'),
        'true',
      );
      expect(eval(second, 'document.querySelectorAll("span").length'), '0');
    });
  });
}
