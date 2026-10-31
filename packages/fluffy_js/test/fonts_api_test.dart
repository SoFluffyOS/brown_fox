import 'dart:async';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// A page's font loader the test moves by hand.
final class _Loader implements FontFacesHost {
  _Loader(this.faces);

  @override
  final List<FontFaceRule> faces;
  final Map<String, String> status = {};
  final Map<String, Completer<bool>> arrivals = {};
  final List<void Function()> listeners = [];

  @override
  String statusOf(FontFaceRule face) => status[face.key] ?? 'unloaded';

  void _set(FontFaceRule face, String value) {
    status[face.key] = value;
    for (final listener in List.of(listeners)) {
      listener();
    }
  }

  @override
  Future<bool> load(FontFaceRule face) {
    if (statusOf(face) == 'unloaded') _set(face, 'loading');
    return (arrivals[face.key] ??= Completer<bool>()).future;
  }

  /// The font of [family] arrives, or fails with [ok] off.
  Future<void> arrive(String family, {bool ok = true}) async {
    final face = faces.firstWhere((rule) => rule.family == family);
    _set(face, switch (ok) {
      true => 'loaded',
      false => 'error',
    });
    (arrivals[face.key] ??= Completer<bool>()).complete(ok);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  void Function() listen(void Function() changed) {
    listeners.add(changed);
    return () => listeners.remove(changed);
  }
}

FontFaceRule _rule(String family, {FontDisplay display = FontDisplay.auto}) =>
    FontFaceRule(
      family: family,
      sources: [FontSource('$family.woff2', 'woff2')],
      display: display,
    );

(DomHarness, _Loader) _page() {
  final dom = DomHarness('<html><body><p>x</p></body></html>');
  final loader = _Loader([
    _rule('CssA', display: FontDisplay.swap),
    _rule('CssB'),
  ]);
  dom.runtime.fonts.host = loader;
  return (dom, loader);
}

void main() {
  group('document.fonts', () {
    test('lists the page faces first, unloaded, and checks them', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const f = new FontFace('X', 'url(x.woff2)', { weight: '700' });
          document.fonts.add(f);
          result = [document.fonts.size, [...document.fonts].map(x => x.family + ':' + x.status + ':' + x.display).join('+'),
            document.fonts.status, document.fonts.check('20px CssA'), document.fonts.check('20px Arial'),
            document.fonts.check('20px Nothing'), document.fonts.check('20px X'), document.fonts.has(f),
            f.family, f.weight, f.style, f.display, f.unicodeRange].join('|');
        '''),
        "'3|CssA:unloaded:swap+CssB:unloaded:auto+X:unloaded:auto|loaded|false|true|true|false|true|X|700|normal|auto|U+0-10FFFF'",
      );
    });

    test('check throws on what is not a font', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          try { document.fonts.check('garbage'); result = 'no'; } catch (e) { result = e.name; }
        '''),
        "'SyntaxError'",
      );
    });

    test('load() starts a font, moves the set to loading and back', () async {
      final (dom, loader) = _page();
      dom.run('''
        globalThis.log = [];
        document.fonts.addEventListener('loading', () => log.push('loading'));
        document.fonts.addEventListener('loadingdone', (e) => log.push('done:' + e.fontfaces.map(f => f.family)));
        document.fonts.onloadingdone = () => log.push('on-done');
        const [a] = document.fonts;
        globalThis.a = a;
        a.load().then(f => log.push('loaded:' + (f === a) + ':' + a.status));
        a.loaded.then(() => log.push('loaded-promise'));
        document.fonts.ready.then(() => log.push('ready:' + document.fonts.status));
        log.push('sync:' + a.status + ':' + document.fonts.status);
      ''');
      dom.advance(1);
      expect(dom.show('result = log.join()'), "'sync:loading:loading,loading'");
      await loader.arrive('CssA');
      for (var turn = 0; turn < 3; turn++) {
        dom.advance(1);
      }
      expect(
        dom.show('result = log.join()'),
        "'sync:loading:loading,loading,loaded:true:loaded,loaded-promise,ready:loaded,done:CssA,on-done'",
      );
      expect(dom.show('result = document.fonts.check("20px CssA")'), 'true');
    });

    test('a face that failed rejects and tells loadingerror', () async {
      final (dom, loader) = _page();
      dom.run('''
        globalThis.log = [];
        document.fonts.addEventListener('loadingerror', (e) => log.push('error:' + e.fontfaces.map(f => f.family)));
        const b = [...document.fonts][1];
        b.load().catch(e => log.push('rejected:' + e.name + ':' + b.status));
      ''');
      dom.advance(1);
      await loader.arrive('CssB', ok: false);
      for (var turn = 0; turn < 3; turn++) {
        dom.advance(1);
      }
      expect(
        dom.show('result = log.sort().join()'),
        "'error:CssB,rejected:NetworkError:error'",
      );
    });

    test('document.fonts.load loads the faces a font names', () async {
      final (dom, loader) = _page();
      dom.run('''
        globalThis.log = [];
        document.fonts.load('bold 20px CssB', 'x').then(r => log.push(r.map(f => f.family + ':' + f.status)));
        document.fonts.load('20px Nothing').then(r => log.push('none:' + r.length));
      ''');
      dom.advance(1);
      expect(dom.show('result = log.join()'), "'none:0'");
      await loader.arrive('CssB');
      dom.advance(1);
      expect(dom.show('result = log.join()'), "'none:0,CssB:loaded'");
    });

    test('a face from bad source is an error, from font bytes it loads', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const bad = new FontFace('Syn', 'garbage');
          const header = [0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0,
            0x68, 0x65, 0x61, 0x64, 0, 0, 0, 0, 0, 0, 0, 28, 0, 0, 0, 0];
          const bytes = new FontFace('Buf', new Uint8Array(header));
          globalThis.log = [];
          bad.loaded.catch(e => log.push(e.name));
          result = [bad.status, bytes.status].join();
        '''),
        "'error,loading'",
      );
      dom.advance(1);
      expect(dom.show('result = log.join()'), "'SyntaxError'");
      expect(
        dom.show(
          'result = document.fonts.add(new FontFace("Z", "url(z.ttf)")) === document.fonts',
        ),
        'true',
      );
    });

    test('without a loader a face loads at once', () {
      final dom = DomHarness('<html><body></body></html>');
      dom.run('''
        globalThis.log = [];
        const f = new FontFace('X', 'url(x.woff2)');
        document.fonts.add(f);
        f.load().then(() => log.push(f.status + ':' + document.fonts.check('12px X')));
      ''');
      dom.advance(1);
      dom.advance(1);
      expect(dom.show('result = log.join()'), "'loaded:true'");
    });

    test('bytes that are not a font are an error at once', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const f = new FontFace('Buf', new Uint8Array([1, 2, 3, 4]).buffer);
          globalThis.log = [];
          f.loaded.catch(e => log.push(e.name + ':' + e.message));
          result = f.status;
        '''),
        "'error'",
      );
      dom.advance(1);
      expect(
        dom.show('result = log.join()'),
        "'SyntaxError:Invalid font data in ArrayBuffer.'",
      );
    });
  });

  group('FontFace descriptors', () {
    test('a bad one in the constructor gives an error face', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const f = new FontFace('X', 'url(x.ttf)', { weight: 'garbage', style: 'bad' });
          globalThis.log = [];
          f.loaded.catch(e => log.push(e.name + ':' + e.message));
          result = [f.status, f.weight, f.style].join();
        '''),
        "'error,normal,normal'",
      );
      dom.advance(1);
      expect(
        dom.show('result = log.join()'),
        '"SyntaxError:Failed to set \'bad\' as a property value."',
      );
    });

    test('setters throw a SyntaxError and keep the value', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const f = new FontFace('X', 'url(x.ttf)');
          const r = [];
          f.weight = '700';
          try { f.weight = 'x'; } catch (e) { r.push(e.name, e instanceof DOMException); }
          try { f.sizeAdjust = '-1%'; } catch (e) { r.push(e.name); }
          f.sizeAdjust = '110%';
          f.variationSettings = '"wght" 400';
          r.push(f.weight, f.sizeAdjust, f.variationSettings, f.status);
          result = r.join();
        '''),
        "'SyntaxError,true,SyntaxError,700,110%,\"wght\" 400,unloaded'",
      );
    });

    test('values read back as Chrome writes them', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const f = new FontFace('Fx Y', 'url(x.ttf)', {
            unicodeRange: 'u+0041-005a, U+4??',
            featureSettings: "'liga' on, \\"kern\\" off",
            weight: '+7e2', style: 'OBLIQUE 10DEG',
            ascentOverride: '.5%', sizeAdjust: '1000000%',
          });
          result = [f.family, f.unicodeRange, f.featureSettings, f.weight,
            f.style, f.ascentOverride, f.sizeAdjust].join('|');
        '''),
        "'\"Fx Y\"|U+41-5A, U+400-4FF|\"liga\", \"kern\" 0|700|oblique 10deg|0.5%|1e+06%'",
      );
    });

    test('a family is quoted unless it is one identifier', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          result = ['Fx', 'a b', 'serif', '1x', ''].map(n => new FontFace(n, 'url(x.ttf)').family).join('|');
        '''),
        r"""'Fx|"a b"|"serif"|"1x"|""'""",
      );
    });
  });

  group('document.fonts', () {
    test('check reads a font as the font shorthand', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const r = [];
          for (const t of ['20px 123', 'bold 20px CssA', '20px "CssA", Nope', 'inherit 20px a',
            '20px a,', 'caption', '20px', 'italic italic 20px a', '1001 20px a']) {
            try { r.push(document.fonts.check(t)); } catch (e) { r.push(e.name); }
          }
          try { document.fonts.check(); } catch (e) { r.push(e.name); }
          result = r.join();
        '''),
        "'SyntaxError,false,false,SyntaxError,SyntaxError,true,SyntaxError,SyntaxError,SyntaxError,TypeError'",
      );
    });

    test('has, delete and add take only faces; error faces can be added', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const r = [];
          for (const m of ['add', 'delete', 'has']) {
            for (const v of [{}, 1, 'x', null]) {
              try { document.fonts[m](v); r.push('ok'); } catch (e) { r.push(e.name); }
            }
          }
          const bad = new FontFace('B', 'garbage');
          document.fonts.add(bad);
          r.push(document.fonts.has(bad), document.fonts.size);
          document.fonts.delete(bad);
          result = r.join();
        '''),
        "'${List.filled(12, 'TypeError').join(',')},true,3'",
      );
    });

    test('its iterators are FontFaceSet iterators, values is the default', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const s = document.fonts;
          result = [Object.prototype.toString.call(s.values()),
            Object.prototype.toString.call(s.entries()),
            s[Symbol.iterator] === s.values, s.keys === s.values].join();
        '''),
        "'[object FontFaceSet Iterator],[object FontFaceSet Iterator],true,false'",
      );
    });

    test(
      'the set finishes loading after the face settled, and says done',
      () async {
        final (dom, loader) = _page();
        dom.run('''
        globalThis.log = [];
        for (const t of ['loading', 'loadingdone', 'loadingerror']) {
          document.fonts.addEventListener(t, (e) => log.push(t + ':' + e.fontfaces.length));
        }
        const b = [...document.fonts][1];
        b.load().catch(() => log.push('rejected:' + document.fonts.status));
      ''');
        dom.advance(1);
        await loader.arrive('CssB', ok: false);
        for (var turn = 0; turn < 3; turn++) {
          dom.advance(1);
        }
        expect(
          dom.show('result = log.join()'),
          "'loading:0,rejected:loading,loadingdone:0,loadingerror:1'",
        );
        expect(dom.show('result = document.fonts.status'), "'loaded'");
      },
    );
  });
}
