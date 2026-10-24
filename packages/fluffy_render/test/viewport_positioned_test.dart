import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _load(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

String _paragraphs(int count, {String prefix = 'p'}) => [
  for (var index = 0; index < count; index++)
    '<p id="$prefix$index">paragraph $index with some words to wrap '
        'over a line or two ${'word ' * (index % 7)}</p>',
].join();

/// Reads [id]'s box on a page laid out for its first screen, and checks it
/// against a full layout. Returns the document for more checks.
FluffyDocument _read(String html, String id, {bool exactBefore = false}) {
  final document = _load(html)..pump(400, 600, visibleBottom: 600);
  final full = _load(html)..pump(400, 600);
  final node = document.byId(id);
  expect(document.layout.deferral.isExact(node), exactBefore);
  document.layoutFor(node);
  expect(document.layout.deferral.isExact(node), isTrue);
  expect(document.rect(id), full.rect(id));
  expect(document.fullReads, 0);
  return document;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an absolute box far down lays out only its containing block', () {
    final html =
        '${_paragraphs(200)}<div id="cb" style="position:relative;'
        'padding:4px">${_paragraphs(3, prefix: 'c')}<span id="a" '
        'style="position:absolute;bottom:2px;right:3px;width:20px">x</span>'
        '</div>${_paragraphs(200, prefix: 'q')}';
    final document = _read(html, 'a');
    final deferral = document.layout.deferral;
    expect(deferral.isComplete, isFalse);
    expect(deferral.isDeferred(document.byId('q150')), isTrue);
  });

  test('a box inside an absolute box far down is exact once read', () {
    final html =
        '${_paragraphs(200)}<div style="position:relative">'
        '${_paragraphs(2, prefix: 'c')}<div style="position:absolute;'
        'top:10px;left:10px;width:200px"><p id="in">inside</p></div></div>'
        '${_paragraphs(200, prefix: 'q')}';
    final document = _read(html, 'in');
    expect(
      document.layout.deferral.isDeferred(document.byId('q150')),
      isTrue,
    );
  });

  test('a fixed box placed by its insets lays out none of the flow', () {
    final html =
        '${_paragraphs(300)}<div id="f" style="position:fixed;bottom:0;'
        'left:0;right:0;padding:5px">${_paragraphs(2, prefix: 'b')}</div>'
        '${_paragraphs(100, prefix: 'q')}';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    final laidOut = document.layout.blocksLaidOut;
    final full = _load(html)..pump(400, 600);
    document.layoutFor(document.byId('f'));
    expect(document.rect('f'), full.rect('f'));
    expect(document.fullReads, 0);
    expect(document.layout.blocksLaidOut - laidOut, lessThan(20));
    expect(
      document.layout.deferral.isDeferred(document.byId('p250')),
      isTrue,
    );
  });

  test('a fixed box at its static place lays out the flow up to it', () {
    final html =
        '${_paragraphs(200)}<div id="f" style="position:fixed;width:50px">'
        'fixed</div>${_paragraphs(200, prefix: 'q')}';
    final document = _read(html, 'f');
    expect(
      document.layout.deferral.isDeferred(document.byId('q150')),
      isTrue,
    );
  });

  test('an absolute box placed against the viewport is exact at once', () {
    final html =
        '${_paragraphs(300)}<div id="a" style="position:absolute;top:30px;'
        'left:20px;width:40px;height:10px"></div>${_paragraphs(50, prefix: 'q')}';
    final document = _read(html, 'a', exactBefore: true);
    expect(
      document.layout.deferral.isDeferred(document.byId('p250')),
      isTrue,
    );
  });

  test('nested positioned boxes settle through each containing block', () {
    final html =
        '${_paragraphs(200)}<section style="position:relative">'
        '${_paragraphs(2, prefix: 's')}<div style="position:absolute;top:0;'
        'left:0;width:300px"><div style="position:relative">'
        '${_paragraphs(2, prefix: 'i')}<b id="deep" style="position:absolute;'
        'bottom:0;left:4px">deep</b></div></div></section>'
        '${_paragraphs(200, prefix: 'q')}';
    _read(html, 'deep');
  });
}
