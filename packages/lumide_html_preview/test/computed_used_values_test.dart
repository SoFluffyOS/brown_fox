import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// What `getComputedStyle` answers for lengths layout resolves, as Chrome
/// does: used pixels for a box's `auto` and percentage margins, paddings and
/// offsets, the written value for what has no box, the tracks a grid laid
/// out. Expected values are headless Chrome 155's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_used_values');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  PreviewSession open(String body, String script) {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload(
      '<!doctype html><body style="margin:0">$body<script>'
      'function s(i){return getComputedStyle(document.getElementById(i))}'
      '$script</script></body>',
    );
    session.document.pump(800, 600);
    return session;
  }

  Object? read(String body, String expression) {
    open(body, 'console.log(JSON.stringify($expression));');
    return jsonDecode(host.consoleLines.last);
  }

  test('automatic and percentage margins and paddings read as pixels', () {
    expect(
      read(
        '<div style="width:400px"><div id=a style="width:100px;margin:0 auto">'
            '</div><div id=b style="width:100px;margin-left:auto"></div></div>'
            '<div style="width:200px"><div id=c '
            'style="padding:1% 2%;margin:3% 4%"></div></div>',
        '[s("a").margin, s("b").margin, s("c").padding, s("c").margin]',
      ),
      ['0px 150px', '0px 0px 0px 300px', '2px 4px', '6px 8px'],
    );
  });

  test('a box that is not rendered and an inline keep what was written', () {
    expect(
      read(
        '<div style="width:200px"><div id=a style="display:none;margin:0 auto;'
            'padding:10%;position:relative;left:5%"></div>'
            '<span id=b style="margin:0 auto;padding:10%"></span></div>',
        '[s("a").margin, s("a").padding, s("a").left, s("b").margin, '
            's("b").padding]',
      ),
      ['0px auto', '10%', '5%', '0px auto', '10%'],
    );
  });

  test('offsets of relative and absolute boxes read as used pixels', () {
    expect(
      read(
        '<div style="width:400px;height:300px">'
            '<div id=a style="position:relative;left:10%;top:3px"></div>'
            '<div id=b style="position:relative;right:5%;bottom:auto"></div>'
            '<div id=c style="position:relative"></div></div>'
            '<div style="position:relative;width:400px;height:300px">'
            '<div id=d style="position:absolute;inset:0 10px 5px auto;width:50px">'
            '</div></div>',
        '[s("a").inset, s("b").inset, s("c").inset, s("d").left, '
            's("d").height]',
      ),
      ['3px -40px -3px 40px', '0px 20px 0px -20px', '0px', '340px', '295px'],
    );
  });

  test('automatic offsets of an absolute box count from the padding edge', () {
    expect(
      read(
        '<div style="position:relative;width:400px;height:300px;padding:10px;'
            'border:5px solid"><div id=a style="position:absolute;width:50px;'
            'height:20px"></div><div id=b style="position:absolute;width:50px;'
            'height:20px;right:7px;margin:3px"></div></div>',
        '[s("a").left, s("a").top, s("a").right, s("a").bottom, s("b").left, '
            's("b").top, s("b").bottom]',
      ),
      ['10px', '10px', '360px', '290px', '357px', '10px', '284px'],
    );
  });

  test('a flex item shares the room among its automatic margins', () {
    expect(
      read(
        '<div style="display:flex;width:300px;height:100px">'
            '<div id=a style="width:50px;height:20px;margin:auto"></div>'
            '<div id=b style="width:50px;height:10px"></div></div>'
            '<div style="display:flex;width:300px;height:100px">'
            '<div id=c style="width:50px;height:10px;margin-left:auto"></div>'
            '</div>',
        '[s("a").margin, s("b").margin, s("c").margin]',
      ),
      ['40px 100px', '0px', '0px 0px 0px 250px'],
    );
  });

  test('width and height are the content box unless it sizes the border', () {
    expect(
      read(
        '<div style="width:200px"><div id=a style="padding:10px;'
            'border:2px solid;width:100px;height:50px"></div>'
            '<div id=b style="box-sizing:border-box;padding:10px;'
            'border:2px solid;width:100px;height:50px"></div>'
            '<div id=c style="padding:10px;border:2px solid"></div>'
            '<span id=d>x</span></div>',
        '[s("a").width, s("a").height, s("b").width, s("b").height, '
            's("c").width, s("d").width]',
      ),
      ['100px', '50px', '100px', '50px', '176px', 'auto'],
    );
  });

  test('a grid container reads the tracks it laid out', () {
    expect(
      read(
        '<div id=a style="display:grid;width:400px;'
            'grid-template-columns:[a] 100px [b c] 1fr 2fr [d];'
            'grid-template-rows:20px 30px"><div></div><div></div><div></div>'
            '<div></div></div>'
            '<div id=b style="display:grid;width:400px;grid-template-columns:'
            'repeat(auto-fill,minmax(90px,1fr));grid-auto-rows:15px"><div></div>'
            '<div></div><div></div></div>'
            '<div style="display:grid;grid-template-columns:100px 200px">'
            '<div id=c></div></div>'
            '<div id=d style="display:none;grid-template-columns:100px 1fr"></div>',
        '[s("a").gridTemplateColumns, s("a").gridTemplateRows, '
            's("b").gridTemplateColumns, s("b").gridTemplateRows, '
            's("c").gridTemplateColumns, s("d").gridTemplateColumns]',
      ),
      [
        '[a] 100px [b c] 100px 200px [d]',
        '20px 30px',
        '100px 100px 100px 100px',
        '15px',
        'none',
        '100px 1fr',
      ],
    );
  });

  test('flex-basis reads as computed, never as a used size', () {
    expect(
      read(
        '<div style="display:flex;width:400px"><div id=a style="flex:1"></div>'
            '<div id=b style="flex-basis:30%"></div><div id=c></div>'
            '<div id=d style="flex-basis:content"></div></div>',
        '[s("a").flexBasis, s("b").flexBasis, s("c").flexBasis, '
            's("d").flexBasis]',
      ),
      ['0%', '30%', 'auto', 'content'],
    );
  });

  test('transform-origin and perspective-origin resolve against the box', () {
    expect(
      read(
        '<div style="width:200px"><div id=a style="width:100px;height:40px;'
            'transform-origin:left top"></div>'
            '<div id=b style="width:100px;height:40px;'
            'transform-origin:25% 10px 5px"></div>'
            '<div id=c style="display:none;transform-origin:25% 10px"></div></div>',
        '[s("a").transformOrigin, s("a").perspectiveOrigin, '
            's("b").transformOrigin, s("c").transformOrigin]',
      ),
      ['0px 0px', '50px 20px', '25px 10px 5px', '25% 10px'],
    );
  });

  test('a perspective-origin that is written is read back as transform-origin '
      'is, resolved against the box', () {
    const box = 'width:100px;height:40px';
    expect(
      read(
        '<style>.p{$box;perspective-origin:center bottom}</style>'
            '<div style="width:200px">'
            '<div id=a style="$box;perspective-origin:left top"></div>'
            '<div id=b style="$box;perspective-origin:25% 10px"></div>'
            '<div id=c style="$box;perspective-origin:right"></div>'
            '<div id=d style="$box;perspective-origin:bottom"></div>'
            '<div id=e style="$box;perspective-origin:top 10px"></div>'
            '<div id=f style="display:none;perspective-origin:25% 10px"></div>'
            '<div id=g class=p></div>'
            '<div id=h style="$box;perspective-origin:5px 5px 5px"></div>'
            '<div id=i style="$box;perspective-origin:right 10px bottom 5px">'
            '</div><div id=j style="$box;perspective-origin:10px"></div></div>',
        '["a","b","c","d","e","f","g","h","i","j"].map(function(i){'
            'return s(i).perspectiveOrigin})',
      ),
      [
        '0px 0px',
        '25px 10px',
        '100px 20px',
        '50px 40px',
        '50px 20px',
        '25% 10px',
        '50px 40px',
        '50px 20px',
        '90px 35px',
        '10px 20px',
      ],
    );
  });

  test(
    'a read of a length that is not resolved by layout lays nothing out',
    () {
      final session = open(
        '<div id=a style="margin:3px 10%;padding:2px"></div>',
        '',
      );
      final runtime = session.runtime;
      if (runtime == null) fail('the page has no scripts');
      final document = session.document;
      final before = document.layout.pass;
      runtime.runScript(
        'var a = document.getElementById("a");'
        'a.style.width = "30px";'
        'console.log(getComputedStyle(a).marginTop + " " + '
        'getComputedStyle(a).paddingLeft + " " + getComputedStyle(a).color);',
      );
      expect(host.consoleLines.last, '3px 2px rgb(0, 0, 0)');
      expect(document.layout.pass, before);
      runtime.runScript(
        'console.log(getComputedStyle(a).marginLeft);',
      );
      expect(host.consoleLines.last, '80px');
      expect(document.layout.pass, greaterThan(before));
    },
  );
}
