import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// Expectations recorded from Chrome 155.
PreviewSession _open(String html) {
  final preview = PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: '/tmp/css_animations/index.html',
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  )..reload(html);
  preview.document.pump(800, 600);
  return preview;
}

String _eval(PreviewSession preview, String expression) {
  final runtime = preview.runtime;
  if (runtime == null) return 'no script';
  runtime.runScript('window.__out = String($expression)');
  return '${runtime.vm.globalObject.lookup('__out')}';
}

const _paused =
    '<style>body { margin: 0 }'
    '@keyframes k { from { opacity: 0.2 } to { opacity: 0.8 } }'
    '#a { animation: k 10s 2s linear paused both }'
    '</style><div id="a"></div>';

const _fade =
    '<style>body { margin: 0 } #a { opacity: 0;'
    ' transition: opacity 10s 5s linear }</style><div id="a"></div>';

/// Starts the transition of [_fade] and returns it as `an`.
const _startFade =
    'var a = document.getElementById("a"); getComputedStyle(a).opacity;'
    ' a.style.opacity = "1"; window.an = a.getAnimations()[0]';

void main() {
  group('getAnimations() of CSS animations', () {
    test('lists a running CSS animation as a CSSAnimation', () {
      final preview = _open(_paused);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '[document.getElementById("a").getAnimations().length,'
          ' document.getAnimations().length,'
          ' document.getAnimations()[0].constructor.name,'
          ' document.getAnimations()[0].animationName,'
          ' document.getAnimations()[0].playState,'
          ' document.getAnimations()[0].currentTime,'
          ' document.getAnimations()[0] instanceof CSSAnimation]',
        ),
        '1,1,CSSAnimation,k,paused,0,true',
      );
    });

    test('shows the timing a style sheet gave it', () {
      final preview = _open(_paused);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          'JSON.stringify(document.getAnimations()[0].effect.getTiming())',
        ),
        '{"delay":2000,"direction":"normal","duration":10000,"easing":'
        '"linear","endDelay":0,"fill":"both","iterationStart":0,"iterations"'
        ':1}',
      );
    });

    test('moves with currentTime, and keeps its play state', () {
      final preview = _open(_paused);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var an = document.getAnimations()[0], r = [];'
          ' [0, 7000, 12000, 20000].forEach(function (t) {'
          ' an.currentTime = t; r.push(an.currentTime,'
          ' getComputedStyle(document.getElementById("a")).opacity,'
          ' an.playState) }); return r.join(" ") })()',
        ),
        '0 0.2 paused 7000 0.5 paused 12000 0.8 paused 20000 0.8 paused',
      );
    });

    test('is finished, cancelled and played again by script', () {
      final preview = _open(_paused);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var a = document.getElementById("a"),'
          ' an = a.getAnimations()[0], r = []; an.finish();'
          ' r.push(an.playState, an.currentTime,'
          ' getComputedStyle(a).opacity, a.getAnimations().length);'
          ' an.play(); r.push(an.playState, an.currentTime,'
          ' getComputedStyle(a).opacity); an.cancel();'
          ' r.push(an.playState, String(an.currentTime),'
          ' a.getAnimations().length);'
          ' return r.join(" ") })()',
        ),
        'finished 12000 0.8 1 running 0 0.2 idle null 0',
      );
    });

    test('plays a paused one and pauses it again', () {
      final preview = _open(_paused);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var an = document.getAnimations()[0], r = [];'
          ' r.push(an.playState); an.play(); r.push(an.playState);'
          ' an.pause(); r.push(an.playState); return r.join() })()',
        ),
        'paused,running,paused',
      );
    });

    test('a finished one that fills nothing is no longer listed', () {
      final preview = _open(
        '<style>@keyframes k { from { opacity: 0.2 } to { opacity: 0.8 } }'
        ' #a { animation: k 10s paused }</style><div id="a"></div>',
      );
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var a = document.getElementById("a"),'
          ' an = a.getAnimations()[0]; an.finish();'
          ' return [an.playState, an.currentTime,'
          ' getComputedStyle(a).opacity, a.getAnimations().length].join() })()',
        ),
        'finished,10000,1,0',
      );
    });

    test('reports where it stands in getComputedTiming()', () {
      final preview = _open(
        '<style>@keyframes k { from { opacity: 0.2 } to { opacity: 0.8 } }'
        ' #a { animation: k 10s 2s 2 linear paused both }</style>'
        '<div id="a"></div>',
      );
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var an = document.getAnimations()[0], r = [];'
          ' [0, 7000, 12000, 22000, 30000].forEach(function (t) {'
          ' an.currentTime = t; var c = an.effect.getComputedTiming();'
          ' r.push([c.progress, c.currentIteration, c.localTime,'
          ' c.activeDuration, c.endTime].join("/")) }); return r.join(" ") })()',
        ),
        '0/0/0/20000/22000 0.5/0/7000/20000/22000 0/1/12000/20000/22000'
        ' 1/1/22000/20000/22000 1/1/30000/20000/22000',
      );
    });
  });

  group('getAnimations() of transitions', () {
    test('lists a running transition as a CSSTransition', () {
      final preview = _open(_fade);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { $_startFade; var t = an.effect.getTiming();'
          ' return [a.getAnimations().length, an.constructor.name,'
          ' an.transitionProperty, an.playState, t.delay, t.duration,'
          ' t.easing, t.fill, an instanceof CSSTransition].join() })()',
        ),
        '1,CSSTransition,opacity,running,5000,10000,linear,backwards,true',
      );
    });

    test('is paused and moved by script, and finished or cancelled', () {
      final preview = _open(_fade);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { $_startFade; an.pause(); var r = [an.playState];'
          ' [0, 5000, 10000, 15000].forEach(function (t) {'
          ' an.currentTime = t; r.push(getComputedStyle(a).opacity) });'
          ' return r.join() })()',
        ),
        'paused,0,0,0.5,1',
      );
    });

    test('is cancelled by script and leaves the end value', () {
      final preview = _open(_fade);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { $_startFade; an.cancel();'
          ' return [an.playState, a.getAnimations().length,'
          ' getComputedStyle(a).opacity].join() })()',
        ),
        'idle,0,1',
      );
    });

    test('finishing one leaves the end value and the end time', () {
      final preview = _open(_fade);
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { $_startFade; an.finish();'
          ' return [an.playState, a.getAnimations().length,'
          ' getComputedStyle(a).opacity, an.currentTime].join() })()',
        ),
        'finished,0,1,15000',
      );
    });

    test('comes before animations, and each kind in document order', () {
      final preview = _open(
        '<style>@keyframes k { from { opacity: 0 } to { opacity: 1 } }'
        ' .x { width: 10px; animation: k 10s paused;'
        ' transition: width 5s 100s }</style>'
        '<div class="x" id="a"></div><div class="x" id="b"></div>',
      );
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var a = document.getElementById("a"),'
          ' b = document.getElementById("b"); getComputedStyle(a).width;'
          ' var sc = document.createElement("div"); document.body.append(sc);'
          ' sc.animate({height: [1, 2]}, {duration: 100000}).pause();'
          ' b.style.width = "20px"; a.style.width = "20px";'
          ' return document.getAnimations().map(function (x) {'
          ' return x.constructor.name + ":" + (x.effect.target.id || "sc") +'
          ' ":" + (x.animationName || x.transitionProperty || "script") })'
          '.join() })()',
        ),
        'CSSTransition:a:width,CSSTransition:b:width,CSSAnimation:a:k,'
        'CSSAnimation:b:k,Animation:sc:script',
      );
    });

    test('lists several of an element by property name', () {
      final preview = _open(
        '<style>#a { width: 10px; height: 10px; opacity: 0;'
        ' transition: width 10s, opacity 10s, height 10s }</style>'
        '<div id="a"></div>',
      );
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var a = document.getElementById("a");'
          ' getComputedStyle(a).width; a.style.height = "20px";'
          ' a.style.width = "20px"; a.style.opacity = "1";'
          ' return a.getAnimations().map(function (x) {'
          ' return x.transitionProperty }).join() })()',
        ),
        'height,opacity,width',
      );
    });
  });

  group('transitions of shorthand properties', () {
    String started(String initial, String transition, String change) {
      final preview = _open(
        '<style>#a { $initial; transition: $transition }</style>'
        '<div id="a"></div>',
      );
      addTearDown(preview.dispose);
      return _eval(
        preview,
        '(function () { var a = document.getElementById("a");'
        ' getComputedStyle(a).marginTop; a.getAnimations(); $change;'
        ' return a.getAnimations().map(function (x) {'
        ' return x.constructor.name + ":" + x.transitionProperty + ":"'
        ' + x.effect.getTiming().duration + ":"'
        ' + x.effect.getTiming().easing }).join() })()',
      );
    }

    String sides(String prefix, {String duration = '10000:ease'}) => [
      for (final side in const ['bottom', 'left', 'right', 'top'])
        'CSSTransition:$prefix-$side:$duration',
    ].join(',');

    test('margin runs a transition for each side', () {
      expect(
        started('margin: 0', 'margin 10s', 'a.style.margin = "10px"'),
        sides('margin'),
      );
    });

    test('only the longhands that changed start', () {
      expect(
        started('margin: 0', 'margin 10s', 'a.style.marginLeft = "10px"'),
        'CSSTransition:margin-left:10000:ease',
      );
    });

    test('padding, border-width and border-radius expand', () {
      expect(
        started('padding: 0', 'padding 10s', 'a.style.padding = "5px 6px"'),
        sides('padding'),
      );
      expect(
        started(
          'border: 1px solid red',
          'border-width 10s',
          'a.style.borderWidth = "3px"',
        ),
        [
          for (final side in const ['bottom', 'left', 'right', 'top'])
            'CSSTransition:border-$side-width:10000:ease',
        ].join(','),
      );
      expect(
        started(
          'border-radius: 0',
          'border-radius 10s',
          'a.style.borderRadius = "8px"',
        ),
        [
          for (final corner in const [
            'bottom-left',
            'bottom-right',
            'top-left',
            'top-right',
          ])
            'CSSTransition:border-$corner-radius:10000:ease',
        ].join(','),
      );
    });

    test('border takes the widths and colors, not the styles', () {
      expect(
        started(
          'border: 1px solid red',
          'border 10s',
          'a.style.border = "3px solid blue"',
        ),
        [
          for (final side in const ['bottom', 'left', 'right', 'top']) ...[
            'CSSTransition:border-$side-color:10000:ease',
            'CSSTransition:border-$side-width:10000:ease',
          ],
        ].join(','),
      );
    });

    test('inset, gap and flex expand to what they set', () {
      expect(
        started(
          'position: absolute; top: 0; right: 0; bottom: 0; left: 0',
          'inset 10s',
          'a.style.inset = "5px"',
        ),
        [
          for (final side in const ['bottom', 'left', 'right', 'top'])
            'CSSTransition:$side:10000:ease',
        ].join(','),
      );
      expect(
        started('display: flex; gap: 0', 'gap 10s', 'a.style.gap = "5px"'),
        'CSSTransition:column-gap:10000:ease,CSSTransition:row-gap:10000:ease',
      );
      expect(
        started(
          'display: flex; flex: 0 1 auto',
          'flex 10s',
          'a.style.flex = "2 2 10px"',
        ),
        'CSSTransition:flex-grow:10000:ease,'
        'CSSTransition:flex-shrink:10000:ease',
      );
    });

    test('the last entry that names a longhand decides its timing', () {
      expect(
        started(
          'margin: 0',
          'margin 10s, margin-left 5s linear',
          'a.style.margin = "5px"',
        ),
        'CSSTransition:margin-bottom:10000:ease,'
        'CSSTransition:margin-left:5000:linear,'
        'CSSTransition:margin-right:10000:ease,'
        'CSSTransition:margin-top:10000:ease',
      );
      expect(
        started(
          'margin: 0',
          'margin-left 5s linear, margin 10s',
          'a.style.margin = "5px"',
        ),
        sides('margin'),
      );
    });

    test('a list of shorthands moves each with its own timing', () {
      expect(
        started(
          'margin: 0; padding: 0',
          'margin 10s, padding 5s',
          'a.style.margin = "5px"; a.style.padding = "5px"',
        ),
        '${sides('margin')},${sides('padding', duration: '5000:ease')}',
      );
    });
  });

  group('transitions of positions', () {
    String run(String style, String change) {
      final preview = _open('<style>$style</style><div id="a"></div>');
      addTearDown(preview.dispose);
      return _eval(
        preview,
        '(function () { var a = document.getElementById("a");'
        ' getComputedStyle(a).marginTop; a.getAnimations(); $change;'
        ' return a.getAnimations().map(function (x) {'
        ' return x.transitionProperty + ":" + x.effect.getTiming().duration'
        ' }).join() })()',
      );
    }

    String midway(String style, String change, {double at = 5000}) {
      final preview = _open('<style>$style</style><div id="a"></div>');
      addTearDown(preview.dispose);
      return _eval(
        preview,
        '(function () { var a = document.getElementById("a");'
        ' getComputedStyle(a).marginTop; a.getAnimations(); $change;'
        ' a.getAnimations().forEach(function (x) { x.pause();'
        ' x.currentTime = $at });'
        ' return getComputedStyle(a).backgroundPosition })()',
      );
    }

    const base =
        '#a { background-position: 0px 0px; '
        'transition: background-position 10s linear }';

    test('background-position runs a transition for each axis', () {
      expect(
        run(base, 'a.style.backgroundPosition = "10px 20px"'),
        'background-position-x:10000,background-position-y:10000',
      );
    });

    test('only the axes that moved start', () {
      expect(
        run(base, 'a.style.backgroundPosition = "10px 0px"'),
        'background-position-x:10000',
      );
      expect(
        run(base, 'a.style.backgroundPositionY = "5px"'),
        'background-position-y:10000',
      );
    });

    test('mask-position is the webkit longhands', () {
      expect(
        run(
          '#a { mask-position: 0px 0px; transition: mask-position 10s }',
          'a.style.maskPosition = "10px 10px"',
        ),
        '-webkit-mask-position-x:10000,-webkit-mask-position-y:10000',
      );
    });

    test('the axes take a timing of their own', () {
      expect(
        run(
          '#a { background-position: 0px 0px; transition: '
              'background-position-x 10s, background-position-y 4s }',
          'a.style.backgroundPosition = "10px 20px"',
        ),
        'background-position-x:10000,background-position-y:4000',
      );
      expect(
        run(
          '#a { background-position: 0px 0px;'
              ' transition: background-position-y 4s }',
          'a.style.backgroundPosition = "10px 20px"',
        ),
        'background-position-y:4000',
      );
    });

    test('transition: all moves it as well', () {
      expect(
        run(
          '#a { background-position: 0px 0px; transition: all 10s }',
          'a.style.backgroundPosition = "10px 20px"',
        ),
        'background-position-x:10000,background-position-y:10000',
      );
    });

    test('a position that reads the same does not start one', () {
      expect(
        run(
          '#a { background-position: 0% 0%; transition: background-position'
              ' 10s }',
          'a.style.backgroundPosition = "left top"',
        ),
        '',
      );
    });

    test('shows the blend half way, in the way Chrome writes it', () {
      expect(
        midway(base, 'a.style.backgroundPosition = "10px 20px"'),
        '5px 10px',
      );
      expect(
        midway(
          '#a { background-position: 0% 0%; transition: background-position '
              '10s linear }',
          'a.style.backgroundPosition = "10px 20px"',
        ),
        'calc(0% + 5px) calc(0% + 10px)',
      );
      expect(
        midway(
          '#a { background-position: left top; transition: '
              'background-position 10s linear }',
          'a.style.backgroundPosition = "right bottom"',
          at: 2500,
        ),
        '25% 25%',
      );
    });

    test('moves from a position the style never set', () {
      expect(
        midway(
          '#a { transition: background-position 10s linear }',
          'a.style.backgroundPosition = "40px 20%"',
        ),
        'calc(0% + 20px) 10%',
      );
    });

    test('an animation of it blends too', () {
      final preview = _open(
        '<style>@keyframes k { from { background-position: 0px 0px }'
        ' to { background-position: 100px 40px } }'
        '#a { animation: k 10s linear }</style><div id="a"></div>',
      );
      addTearDown(preview.dispose);
      expect(
        _eval(
          preview,
          '(function () { var a = document.getElementById("a");'
          ' getComputedStyle(a).marginTop;'
          ' a.getAnimations().forEach(function (x) { x.pause();'
          ' x.currentTime = 2500 });'
          ' return getComputedStyle(a).backgroundPosition })()',
        ),
        '25px 10px',
      );
    });
  });

  group('getKeyframes() of CSS animations', () {
    // Chrome lists the properties of a frame in the order of a hash set; the
    // frames are read with their keys sorted.
    String keyframes(String page) {
      final preview = _open(page);
      addTearDown(preview.dispose);
      return _eval(
        preview,
        '(function () { var frames = document.getElementById("a")'
        '.getAnimations()[0].effect.getKeyframes();'
        ' return JSON.stringify(frames.map(function (frame) {'
        ' var sorted = {}; Object.keys(frame).sort().forEach(function (key) {'
        ' sorted[key] = frame[key] }); return sorted })) })()',
      );
    }

    test('lists the frames of a rule with their offsets', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:0}to{opacity:1}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"0"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1"}]''',
      );
    });

    test('keeps each frame to the properties it sets', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{0%{opacity:0;width:10px}50%{opacity:.5}100%{opacity:1;width:50px}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"0","width":"10px"},{"composite":"auto","computedOffset":0.5,"easing":"ease","offset":0.5,"opacity":"0.5"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1","width":"50px"}]''',
      );
    });

    test('takes the easing of a frame from the frame, else from the animation', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:0;animation-timing-function:linear}50%{opacity:.5;animation-timing-function:ease-in}to{opacity:1}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"linear","offset":0,"opacity":"0"},{"composite":"auto","computedOffset":0.5,"easing":"ease-in","offset":0.5,"opacity":"0.5"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1"}]''',
      );
    });

    test('writes a timing function the way Chrome does', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:0}to{opacity:1}} #a{animation:k 10s cubic-bezier(0.1,0.2,0.3,0.4) paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"cubic-bezier(0.1, 0.2, 0.3, 0.4)","offset":0,"opacity":"0"},{"composite":"auto","computedOffset":1,"easing":"cubic-bezier(0.1, 0.2, 0.3, 0.4)","offset":1,"opacity":"1"}]''',
      );
    });

    test('writes colors as computed values', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{color:red;background-color:#00f}to{color:rgb(0 128 0 / 50%);background-color:hsl(120 100% 50%)}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"backgroundColor":"rgb(0, 0, 255)","color":"rgb(255, 0, 0)","composite":"auto","computedOffset":0,"easing":"ease","offset":0},{"backgroundColor":"rgb(0, 255, 0)","color":"rgba(0, 128, 0, 0.5)","composite":"auto","computedOffset":1,"easing":"ease","offset":1}]''',
      );
    });

    test('writes lengths as computed values', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{width:2em;height:10%;margin-left:calc(1px + 2px)}to{width:50px;height:30%;margin-left:1rem}} #a{font-size:10px;animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","height":"10%","marginLeft":"3px","offset":0,"width":"20px"},{"composite":"auto","computedOffset":1,"easing":"ease","height":"30%","marginLeft":"16px","offset":1,"width":"50px"}]''',
      );
    });

    test('fills the offsets a rule leaves out from the element, as replace', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{50%{opacity:.5}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"replace","computedOffset":0,"easing":"ease","offset":0,"opacity":"1"},{"composite":"auto","computedOffset":0.5,"easing":"ease","offset":0.5,"opacity":"0.5"},{"composite":"replace","computedOffset":1,"easing":"ease","offset":1,"opacity":"1"}]''',
      );
    });

    test('fills the end of a rule with only a from', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:0.3}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"0.3"},{"composite":"replace","computedOffset":1,"easing":"ease","offset":1,"opacity":"1"}]''',
      );
    });

    test('fills the property a frame lacks at its ends', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:abc;width:1px}to{opacity:1}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"1","width":"1px"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1","width":"auto"}]''',
      );
    });

    test('sorts frames by offset and merges those at one offset', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{0%,100%{opacity:1}50%{opacity:0}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"1"},{"composite":"auto","computedOffset":0.5,"easing":"ease","offset":0.5,"opacity":"0"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1"}]''',
      );
    });

    test('merges frames written at one offset', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:0}from{width:5px}to{opacity:1}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"0","width":"5px"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1","width":"auto"}]''',
      );
    });

    test('expands shorthands into their longhands', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{margin:1px 2px}to{margin:5px}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","marginBottom":"1px","marginLeft":"2px","marginRight":"2px","marginTop":"1px","offset":0},{"composite":"auto","computedOffset":1,"easing":"ease","marginBottom":"5px","marginLeft":"5px","marginRight":"5px","marginTop":"5px","offset":1}]''',
      );
    });

    test('ignores a declaration marked important', () {
      expect(
        keyframes(
          r'''<style>@keyframes k{from{opacity:0 !important}to{opacity:1}} #a{animation:k 10s paused}</style><div id=a></div>''',
        ),
        r'''[{"composite":"auto","computedOffset":0,"easing":"ease","offset":0,"opacity":"1"},{"composite":"auto","computedOffset":1,"easing":"ease","offset":1,"opacity":"1"}]''',
      );
    });
  });

  test('getAnimations({subtree: true}) reaches the elements below', () {
    final preview = _open(
      '<style>@keyframes k { from { opacity: 0 } to { opacity: 1 } }'
      ' .x { animation: k 10s paused }</style>'
      '<div id="p"><div class="x"></div></div>',
    );
    addTearDown(preview.dispose);
    expect(
      _eval(
        preview,
        '[document.getElementById("p").getAnimations().length,'
        ' document.getElementById("p").getAnimations({subtree: true})'
        '.length]',
      ),
      '0,1',
    );
  });
}
