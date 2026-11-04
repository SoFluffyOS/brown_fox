import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness(
  '<!DOCTYPE html><html><body><div id="menu">m</div>'
  '<form name="login"></form><img name="logo"><div name="plain"></div>'
  '<i id="twice"></i><b id="twice"></b><div id="location"></div></body></html>',
);

void main() {
  group('named access on the window', () {
    test('an id names its element, bare and on window', () {
      expect(
        page().show('''
          result = [menu.textContent, window.menu === document.getElementById('menu'),
            'menu' in window, window.hasOwnProperty('menu')].join();
        '''),
        "'m,true,true,false'",
      );
    });

    test('form, img, embed and object by name, other elements not', () {
      expect(
        page().show('''
          result = [window.login.nodeName, logo.nodeName, typeof window.plain].join();
        '''),
        "'FORM,IMG,undefined'",
      );
    });

    test('several matches give a live collection', () {
      expect(
        page().show('''
          const both = window.twice;
          const first = both.length;
          document.querySelector('b').remove();
          result = [Object.prototype.toString.call(both), first, both.length,
            window.twice.nodeName].join();
        '''),
        "'[object HTMLCollection],2,1,I'",
      );
    });

    test('globals, vars and own properties win over names', () {
      expect(
        page().show('''
          window.menu = 3;
          result = [typeof location.href, window.menu, typeof missingName].join();
        '''),
        "'string,3,undefined'",
      );
    });

    test('a name follows the tree', () {
      expect(
        page().show('''
          document.getElementById('menu').remove();
          const later = document.createElement('p');
          later.id = 'fresh';
          const before = typeof fresh;
          document.body.append(later);
          result = [typeof window.menu, before, fresh.nodeName].join();
        '''),
        "'undefined,undefined,P'",
      );
    });
  });
}
