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
      dom.advance(1);
      expect(
        dom.show('result = log.join()'),
        "'sync:loading:loading,loading,loaded:true:loaded,loaded-promise,ready:loaded,on-done,done:CssA'",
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
      await loader.arrive('CssB', ok: false);
      dom.advance(1);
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

    test('a face from bad source is an error, from bytes it loads', () {
      final (dom, _) = _page();
      expect(
        dom.show('''
          const bad = new FontFace('Syn', 'garbage');
          const bytes = new FontFace('Buf', new Uint8Array([1, 2, 3]));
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
  });
}
