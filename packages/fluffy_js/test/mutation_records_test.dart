import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _run(String source) {
  final dom = DomHarness(
    '<div id="box"><span id="s1">one</span><span id="s2">two</span>text</div>',
  );
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('changing text data is a characterData record', () {
    expect(
      _run('''
        const text = document.getElementById('box').lastChild;
        const observer = new MutationObserver(() => {});
        observer.observe(text, { characterDataOldValue: true });
        text.data = 'new';
        text.textContent = 'newer';
        const records = observer.takeRecords();
        result = records.map(r => [r.type, r.oldValue, r.target === text].join(':')).join(' ');
      '''),
      "'characterData:text:true characterData:new:true'",
    );
  });

  test('a subtree observer hears text changes below it', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        const observer = new MutationObserver(() => {});
        observer.observe(box, { characterData: true, subtree: true });
        document.getElementById('s1').firstChild.data = 'uno';
        const records = observer.takeRecords();
        result = [records.length, records[0].type, records[0].oldValue].join();
      '''),
      "'1,characterData,'",
    );
  });

  test('a removal record names the siblings the node had', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        const observer = new MutationObserver(() => {});
        observer.observe(box, { childList: true });
        document.getElementById('s1').remove();
        box.lastChild.remove();
        const [first, second] = observer.takeRecords();
        result = [first.previousSibling, first.nextSibling.id,
          second.previousSibling.id, second.nextSibling].join();
      '''),
      "',s2,s2,'",
    );
  });

  test('innerHTML and textContent replace the children in one record', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        const observer = new MutationObserver(() => {});
        observer.observe(box, { childList: true });
        box.innerHTML = '<i></i><b></b>';
        box.textContent = 'plain';
        result = observer.takeRecords().map(r =>
          r.removedNodes.length + '/' + r.addedNodes.length).join(' ');
      '''),
      "'3/2 2/1'",
    );
  });
}
