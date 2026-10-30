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
}
