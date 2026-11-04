import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

Future<void> settle(DomHarness dom, [int rounds = 6]) async {
  for (var round = 0; round < rounds; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

DomHarness page() => DomHarness(
  '<html><body><div id="box" style="color: red"></div></body></html>',
  baseUrl: 'https://site.test/app/',
);

void main() {
  group('messaging', () {
    test('window.postMessage clones data and fires message', () async {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        window.addEventListener('message', e => log.push(e.data.n + ':' + e.origin + ':' + (e.source === window) + ':' + e.data.arr.length));
        const payload = { n: 1, arr: [1, 2] };
        window.postMessage(payload, '*');
        payload.n = 99; payload.arr.push(3);
        log.push('sync');
      ''');
      dom.advance(10);
      expect(
        dom.show("result = log.join('|')"),
        "'sync|1:https://site.test:true:2'",
      );
    });

    test('window.onmessage works too', () {
      final dom = page();
      dom.run(
        "globalThis.got = null; window.onmessage = e => { got = e.data }; postMessage('hi');",
      );
      dom.advance(10);
      expect(dom.show('result = got'), "'hi'");
    });

    test('MessageChannel ports talk to each other', () {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const { port1, port2 } = new MessageChannel();
        port1.onmessage = e => log.push('1 got ' + e.data);
        port2.onmessage = e => { log.push('2 got ' + e.data); port2.postMessage('pong'); };
        port1.postMessage('ping');
      ''');
      dom.advance(10);
      dom.advance(10);
      expect(dom.show("result = log.join('|')"), "'2 got ping|1 got pong'");
    });

    test('BroadcastChannel reaches other channels of the same name only', () {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const a = new BroadcastChannel('x'), b = new BroadcastChannel('x'), c = new BroadcastChannel('y');
        a.onmessage = () => log.push('a'); b.onmessage = e => log.push('b:' + e.data); c.onmessage = () => log.push('c');
        a.postMessage('hello');
      ''');
      dom.advance(10);
      expect(dom.show('result = log.join()'), "'b:hello'");
    });
  });

  group('Animation', () {
    test('animate returns an Animation and writes animation properties', () {
      final dom = page();
      expect(
        dom.show('''
          const box = document.getElementById('box');
          const a = box.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 300, fill: 'forwards', iterations: 2, easing: 'ease-in' });
          result = [a instanceof Animation, a.playState, a.id, box.style.animationName.startsWith('fluffy-anim-'),
            box.style.animationDuration, box.style.animationIterationCount, box.style.animationFillMode,
            box.style.animationTimingFunction, box.style.color, box.getAnimations().length].join('|');
        '''),
        "'true|running||true|300ms|2|forwards|ease-in|red|1'",
      );
    });

    test('generates the keyframes rule', () {
      final dom = page();
      dom.run(
        "document.getElementById('box').animate({ opacity: [0, 0.5, 1], transform: ['a', 'b', 'c'] }, 100);",
      );
      final css = dom.runtime.adoptedStyleText().join('\n');
      expect(css, contains('@keyframes fluffy-anim-1'));
      expect(css, contains('0% { opacity: 0; transform: a; }'));
      expect(css, contains('50% { opacity: 0.5; transform: b; }'));
      expect(css, contains('100% { opacity: 1; transform: c; }'));
    });

    test('finishes on time: promise, event and cleanup', () {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        const box = document.getElementById('box');
        const a = box.animate([{ left: '0px' }, { left: '10px' }], { duration: 100 });
        a.onfinish = () => log.push('onfinish:' + a.playState);
        a.finished.then(x => log.push('finished:' + (x === a)));
        globalThis.a = a; globalThis.box = box;
      ''');
      dom.advance(50);
      expect(
        dom.show('result = [a.playState, a.currentTime, log.length].join()'),
        "'running,50,0'",
      );
      dom.advance(70);
      expect(
        dom.show(
          "result = [a.playState, log.join('|'), box.style.animationName === '', box.getAnimations().length].join('#')",
        ),
        "'finished#onfinish:finished|finished:true#true#0'",
      );
    });

    test('fill forwards keeps the animation applied', () {
      final dom = page();
      dom.run(
        "globalThis.a = document.getElementById('box').animate({ opacity: [0, 1] }, { duration: 50, fill: 'forwards' });",
      );
      dom.advance(80);
      expect(
        dom.show(
          "result = [a.playState, document.getElementById('box').style.animationName.length > 0].join()",
        ),
        "'finished,true'",
      );
    });

    test('pause, play, cancel and finish', () {
      final dom = page();
      dom.run('''
        globalThis.log = [];
        globalThis.a = document.getElementById('box').animate({ opacity: [0, 1] }, 200);
        a.oncancel = () => log.push('cancel');
      ''');
      dom.advance(50);
      dom.run('a.pause(); globalThis.t1 = a.currentTime;');
      dom.advance(100);
      expect(
        dom.show(
          "result = [a.playState, a.currentTime === t1, document.getElementById('box').style.animationPlayState].join()",
        ),
        "'paused,true,paused'",
      );
      dom.run('a.play();');
      dom.advance(100);
      expect(dom.show('result = a.playState'), "'running'");
      dom.advance(60);
      expect(dom.show('result = a.playState'), "'finished'");
      dom.run(
        "const b = document.getElementById('box').animate({ opacity: [0, 1] }, 500); globalThis.b = b; b.oncancel = () => log.push('b-cancel'); b.cancel();",
      );
      expect(
        dom.show(
          "result = [b.playState, log.join(), document.getAnimations().length].join('|')",
        ),
        "'idle|b-cancel|0'",
      );
    });

    test('reverse, playbackRate and infinite iterations', () {
      final dom = page();
      dom.run('''
        globalThis.a = document.getElementById('box').animate({ opacity: [0, 1] }, { duration: 100, iterations: Infinity });
        globalThis.rate = a.playbackRate;
        a.updatePlaybackRate(2);
      ''');
      dom.advance(500);
      expect(
        dom.show(
          'result = [a.playState, rate, a.playbackRate, a.effect.getTiming().iterations].join()',
        ),
        "'running,1,2,Infinity'",
      );
    });

    test('commitStyles writes the last keyframe', () {
      final dom = page();
      dom.run(
        "const a = document.getElementById('box').animate([{ opacity: 0 }, { opacity: 0.5, width: '10px' }], 10); a.commitStyles();",
      );
      expect(
        dom.show(
          "result = [document.getElementById('box').style.opacity, document.getElementById('box').style.width].join()",
        ),
        "'0.5,10px'",
      );
    });
  });
}
