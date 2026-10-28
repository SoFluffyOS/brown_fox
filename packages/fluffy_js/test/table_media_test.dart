import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page = '''
<table id="tb"><caption>cap</caption><thead><tr><th>h</th></tr></thead>
<tbody><tr id="tr1"><td>1</td><td>2</td></tr><tr><td>3</td><td>4</td></tr></tbody></table>
<video id="vid" src="v.mp4" muted loop></video><audio id="aud"></audio>
''';

String _run(String source) {
  final dom = DomHarness(_page);
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  group('tables', () {
    test('rows, bodies, head, foot and caption', () {
      expect(
        _run('''
          const t = document.getElementById('tb');
          result = [t.rows.length, t.tBodies.length, t.tHead.nodeName, t.tFoot,
            t.caption.textContent, t.rows[0].cells[0].nodeName,
            document.getElementById('tr1').rowIndex,
            document.getElementById('tr1').sectionRowIndex].join();
        '''),
        "'3,1,THEAD,,cap,TH,1,0'",
      );
    });

    test('insertRow and deleteRow', () {
      expect(
        _run('''
          const t = document.getElementById('tb');
          const last = t.insertRow();
          const first = t.insertRow(0);
          const placed = [last.parentNode.nodeName, last.rowIndex, first.parentNode.nodeName,
            first.rowIndex, t.rows.length].join('-');
          t.deleteRow(-1);
          t.deleteRow(0);
          let error;
          try { t.insertRow(99); } catch (e) { error = e.name; }
          const empty = document.createElement('table');
          const made = empty.insertRow();
          result = [placed, t.rows.length, error, made.parentNode.nodeName,
            empty.tBodies.length].join(' ');
        '''),
        "'TBODY-4-THEAD-0-5 3 IndexSizeError TBODY 1'",
      );
    });

    test('create and delete the head, foot, caption and bodies', () {
      expect(
        _run('''
          const t = document.createElement('table');
          const caption = t.createCaption();
          const head = t.createTHead();
          const again = t.createTHead();
          const foot = t.createTFoot();
          const body = t.createTBody();
          const order = [...t.children].map(e => e.nodeName).join('>');
          t.deleteTHead(); t.deleteCaption(); t.deleteTFoot();
          result = [head === again, t.caption, order, [...t.children].map(e => e.nodeName).join('>'),
            body.nodeName].join(' ');
        '''),
        "'true  CAPTION>THEAD>TFOOT>TBODY TBODY TBODY'",
      );
    });

    test('cells of a row', () {
      expect(
        _run('''
          const row = document.getElementById('tr1');
          const end = row.insertCell();
          const start = row.insertCell(0);
          const placed = [row.cells.length, end.cellIndex, start.cellIndex, end.nodeName].join('-');
          row.deleteCell(0);
          row.deleteCell(-1);
          const cell = row.cells[0];
          result = [placed, row.cells.length, cell.colSpan, cell.rowSpan, cell.headers].join(' ');
        '''),
        "'4-3-0-TD 2 1 1 '",
      );
    });
  });

  group('media', () {
    test('an element that plays nothing reports its state', () {
      expect(
        _run('''
          const v = document.getElementById('vid');
          result = [v instanceof HTMLMediaElement, v.paused, v.muted, v.loop, v.volume,
            v.currentTime, v.readyState, v.networkState, isNaN(v.duration),
            v.src.endsWith('v.mp4'), v.currentSrc, v.buffered.length, v.textTracks.length,
            v.preload, v.videoWidth, HTMLMediaElement.HAVE_ENOUGH_DATA,
            v.canPlayType('video/mp4'), v.canPlayType('video/x-nope'),
            document.getElementById('aud').networkState, new Audio().preload].join();
        '''),
        "'true,true,true,true,1,0,0,3,true,true,,0,0,metadata,0,4,maybe,,0,auto'",
      );
    });

    test('volume and muted change with events, play rejects', () async {
      final dom = DomHarness(_page);
      dom.run('''
        const v = document.getElementById('vid');
        const log = [];
        v.addEventListener('volumechange', () => log.push(v.volume + ':' + v.muted));
        v.volume = 0.5;
        v.muted = false;
        try { v.volume = 2; } catch (e) { log.push(e.name); }
        v.play().then(() => log.push('played'), (e) => log.push(e.name));
        globalThis.log = log;
      ''');
      expect(
        dom.show('result = log.join(" ")'),
        "'0.5:true 0.5:false IndexSizeError NotSupportedError'",
      );
      expect(
        dom.run('result = document.getElementById("vid").defaultMuted'),
        true,
      );
    });
  });
}
