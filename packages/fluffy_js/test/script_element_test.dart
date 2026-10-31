import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source, {String html = '<html><body></body></html>'}) =>
    DomHarness(html).show(source);

void main() {
  group('script elements', () {
    test('noModule reflects the attribute', () {
      expect(
        eval('''
          const s = document.createElement('script');
          const out = [s.noModule];
          s.noModule = true;
          out.push(s.noModule, s.getAttribute('nomodule'));
          s.noModule = false;
          out.push(s.hasAttribute('nomodule'));
          result = out.join();
        '''),
        "'false,true,,false'",
      );
    });

    test('a script marked noModule does not run', () {
      expect(
        eval('''
          window.ran = 0;
          const s = document.createElement('script');
          s.noModule = true;
          s.text = 'window.ran = 1';
          document.body.appendChild(s);
          result = window.ran;
        '''),
        '0',
      );
    });

    test('HTMLScriptElement.supports knows the script types', () {
      expect(
        eval('''
          result = ['classic', 'module', 'importmap', 'speculationrules',
            'webbundle', 'json', 'Module', ''].map(t => HTMLScriptElement.supports(t)).join();
        '''),
        "'true,true,true,true,true,false,false,false'",
      );
    });

    test('text is the script and reaches the script that runs', () {
      final harness = DomHarness('<html><head></head><body></body></html>')
        ..load();
      harness.run('''
        window.ran = 0;
        const s = document.createElement('script');
        s.text = 'window.ran = 7';
        document.head.appendChild(s).parentNode.removeChild(s);
        result = [s.text, s.textContent, s.childNodes.length, window.ran].join();
      ''');
      expect(
        harness.show('result = [window.ran].join()'),
        "'7'",
      );
    });

    test('text reads and replaces the children', () {
      expect(
        eval('''
          const s = document.createElement('script');
          const out = [s.text];
          s.text = 'x=1';
          out.push(s.text, s.textContent, s.childNodes.length);
          s.textContent = 'y';
          out.push(s.text);
          result = out.join();
        '''),
        "',x=1,x=1,1,y'",
      );
    });

    test('async is on for a script that script made, until it says '
        'otherwise', () {
      expect(
        eval('''
          const s = document.createElement('script');
          const out = [s.async, s.hasAttribute('async')];
          s.async = false;
          out.push(s.async);
          s.async = true;
          out.push(s.async, s.getAttribute('async'));
          s.async = false;
          out.push(s.async, s.hasAttribute('async'));
          result = out.join();
        '''),
        "'true,false,false,true,,false,false'",
      );
    });

    test('the other reflected members follow their attributes', () {
      expect(
        eval('''
          const s = document.createElement('script');
          const out = [s.crossOrigin, s.defer, s.fetchPriority, s.charset];
          s.crossOrigin = 'use-credentials';
          out.push(s.crossOrigin);
          s.crossOrigin = 'x';
          out.push(s.crossOrigin);
          s.crossOrigin = null;
          out.push(s.crossOrigin, s.hasAttribute('crossorigin'));
          s.defer = true;
          out.push(s.defer, s.getAttribute('defer'));
          s.integrity = 'sha256-x';
          out.push(s.getAttribute('integrity'));
          result = out.join();
        '''),
        "',false,auto,,use-credentials,anonymous,,false,true,,sha256-x'",
      );
    });
  });
}
