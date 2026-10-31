import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

PreviewSession _open(String html) {
  final preview = PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: '/tmp/scroll_timeline/index.html',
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

const _scroller =
    '<style>body { margin: 0 }'
    '@keyframes f { from { opacity: 0.2 } to { opacity: 0.8 } }'
    '#s { overflow: auto; width: 100px; height: 100px }'
    '#a { animation: f linear; animation-timeline: scroll(); height: 300px }'
    '</style><div id="s"><div id="a"></div></div>';

void main() {
  test('a scroll a script asks for before the first frame is kept', () {
    final preview = _open(
      '$_scroller<script>document.getElementById("s").scrollTop = 100'
      '</script>',
    );
    addTearDown(preview.dispose);
    expect(_eval(preview, 'document.getElementById("s").scrollTop'), '100');
    expect(
      _eval(preview, 'getComputedStyle(document.getElementById("a")).opacity'),
      '0.5',
    );
  });

  test('scripts see scroll-driven animations and timelines', () {
    final preview = _open(_scroller);
    addTearDown(preview.dispose);
    _eval(preview, 'document.getElementById("s").scrollTop = 50');
    expect(
      _eval(
        preview,
        '[document.getElementById("a").getAnimations().length,'
        ' document.getAnimations()[0].constructor.name,'
        ' document.getAnimations()[0].animationName,'
        ' document.getAnimations()[0].currentTime,'
        ' new ScrollTimeline({source: document.getElementById("s")})'
        '.currentTime]',
      ),
      '1,CSSAnimation,f,25%,25%',
    );
  });

  test('an animation script puts on a scroll timeline follows it', () {
    final preview = _open(
      '<style>body { margin: 0 } #s { overflow: auto; width: 100px;'
      ' height: 100px }</style><div id="s"><div id="a" style="height: 300px">'
      '</div></div>',
    );
    addTearDown(preview.dispose);
    _eval(
      preview,
      'window.an = document.getElementById("a").animate({opacity: [0, 1]},'
      ' {timeline: new ScrollTimeline({source: document.getElementById("s")'
      '})}), document.getElementById("s").scrollTop = 150',
    );
    expect(
      _eval(
        preview,
        '[an.currentTime, getComputedStyle(document.getElementById("a"))'
        '.opacity, an.timeline.constructor.name]',
      ),
      '75%,0.75,ScrollTimeline',
    );
  });

  group('getComputedTiming() on a scroll timeline', () {
    // Expectations recorded from Chrome 155: times are percentages of the
    // timeline, the range being the whole of it unless a style says so.
    String timing(PreviewSession preview, int top) => _eval(
      preview,
      '(function () { document.getElementById("s").scrollTop = $top;'
      ' var c = document.getElementById("a").getAnimations()[0].effect'
      '.getComputedTiming(); return [c.progress === null ? null :'
      ' Math.round(c.progress * 1e6) / 1e6, c.currentIteration,'
      ' c.activeDuration, c.endTime, c.localTime, c.duration, c.delay]'
      '.map(String).join("/") })()',
    );

    test('shows progress, iteration and the times of an animation', () {
      final preview = _open(_scroller);
      addTearDown(preview.dispose);
      expect(timing(preview, 50), '0.25/0/100%/100%/25%/100%/0');
      expect(timing(preview, 200), '1/0/100%/100%/100%/100%/0');
    });

    test('is empty before a range starts and after it ends', () {
      final preview = _open(
        _scroller.replaceFirst(
          'animation-timeline: scroll()',
          'animation-timeline: scroll(); animation-range: 10% 50%',
        ),
      );
      addTearDown(preview.dispose);
      expect(timing(preview, 10), 'null/null/40%/40%/-5%/40%/0');
      expect(timing(preview, 60), '0.5/0/40%/40%/20%/40%/0');
      expect(timing(preview, 100), 'null/null/40%/40%/40%/40%/0');
    });

    test('turns the times written for the clock into shares of the range', () {
      final preview = _open(
        _scroller.replaceFirst(
          'animation: f linear',
          'animation: f 1s 2s 3 alternate both linear',
        ),
      );
      addTearDown(preview.dispose);
      expect(timing(preview, 30), '0/0/60%/100%/15%/20%/2000');
      expect(timing(preview, 150), '0.25/1/60%/100%/75%/20%/2000');
      expect(timing(preview, 200), '1/2/60%/100%/100%/20%/2000');
    });
  });
}
