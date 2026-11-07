import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _css =
    'body { margin: 0 } p { margin: 0; height: 20px } '
    '.layout { display: grid; grid-auto-flow: column; '
    'grid-template-columns: auto minmax(0, calc(100% - 120px)); gap: 20px } '
    '.side { width: 100px } '
    '.row { display: flex } .row > div { flex: 1 } '
    '.calendar { display: flex; flex-wrap: wrap } '
    '.calendar i { display: block; width: 10px; height: 10px; margin: 1px }';

/// A shown page whose main column then gets a calendar of [days] boxes
/// and, below it, a row of two halves, the box [id] in the second, as
/// github.com puts in its contribution calendar and activity overview.
FluffyDocument _grown({
  String before = '',
  String main = '',
  int days = 400,
  String id = 'half',
}) {
  final page =
      '<div class="layout"><div class="side"><p>side</p></div>'
      '<div id="main">$before<p>a</p></div></div>';
  final doc = layoutHtml(page, css: _css)
    ..pump(400, 600, visibleBottom: 600)
    ..markPainted()
    ..restyleSlice = const Duration(milliseconds: 8);
  _setInnerHtml(
    doc,
    doc.byId('main'),
    '$before<p>a</p>$main${_calendar(days)}'
    '<div class="row"><div>left</div><div id="$id">right</div></div>',
  );
  doc.styles.resolveDirty();
  return doc;
}

/// Replaces the children of [node] with [html], as `innerHTML` does.
void _setInnerHtml(FluffyDocument doc, int node, String html) {
  final arena = doc.arena..clearChildren(node);
  final added = HtmlParser(arena).parseFragment(StringSourceText(html), node);
  arena.markDirty(node, DirtyFlags.all);
  for (final child in added) {
    arena.markDirty(child, DirtyFlags.all);
  }
}

String _calendar(int days) => '<div class="calendar">${'<i></i>' * days}</div>';

FluffyDocument _fresh({String before = '', String main = '', int days = 400}) =>
    layoutHtml(
      '<div class="layout"><div class="side"><p>side</p></div>'
      '<div id="main">$before<p>a</p>$main${_calendar(days)}'
      '<div class="row"><div>left</div><div id="half">right</div></div>'
      '</div></div>',
      css: _css,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a width read lays out the boxes holding its box and estimates '
      'what is before it', () {
    final doc = _grown();
    final fresh = _fresh();
    final before = doc.layout.blocksLaidOut;
    expect(doc.layoutWidthFor(doc.byId('half')), isTrue);
    expect(doc.layout.width(doc.byId('half')), fresh.rect('half')[2]);
    expect(doc.layout.blocksLaidOut - before, lessThan(20));
    expect(doc.widthReads, 1);
    // Where the box is, read next, is laid out as far as it.
    doc.layoutFor(doc.byId('half'));
    expect(doc.rect('half'), fresh.rect('half'));
    expect(doc.fullReads, 0);
    // The view's next frame lays out what the read estimated.
    doc.pump(400, 600, visibleBottom: 600);
    expect(doc.rect('half'), fresh.rect('half'));
  });

  test('a box after a float the read estimated past is left to a layout '
      'of what places it', () {
    const float = '<div style="float:left;width:50px;height:300px"></div>';
    const beside =
        '<div><p>b</p><p>b</p><p>b</p></div>'
        '<div id="beside" style="overflow:hidden">x</div>';
    final doc = _grown(before: float, main: beside, id: 'other');
    final fresh = _fresh(before: float, main: beside);
    expect(doc.layoutWidthFor(doc.byId('beside')), isFalse);
    doc.layoutFor(doc.byId('beside'));
    expect(doc.rect('beside'), fresh.rect('beside'));
  });

  test('before the first frame, a box after a float has its width and its '
      'place read with one layout of what places it', () {
    // As troyhunt.com reads the offsetWidth and then the offsetTop of a box
    // its script puts after the floated columns of the page.
    final page =
        '<div style="float:right;width:100px">${'<p>s</p>' * 60}</div>'
        '<div>${'<p>m</p>' * 200}</div><div id="box">x</div>';
    FluffyDocument load() =>
        FluffyDocument(
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
          )
          ..extraSheets.add('html { font-size: 10px } $_css')
          ..pump(400, 600)
          ..loadString(page);
    final once = load();
    final start = once.layout.blocksLaidOut;
    once.layoutFor(once.byId('box'));
    final placing = once.layout.blocksLaidOut - start;
    final doc = load();
    final box = doc.byId('box');
    final before = doc.layout.blocksLaidOut;
    if (!doc.layoutWidthFor(box)) doc.layoutFor(box);
    if (!doc.layoutOffsetFor(box)) doc.layoutFor(box);
    expect(doc.layout.blocksLaidOut - before, placing);
    final fresh = layoutHtml(page, css: _css)..pump(400, 600);
    expect(doc.rect('box'), fresh.rect('box'));
  });

  test('a box sized by a ratio or in a line is left to a layout of what '
      'places it', () {
    final doc = _grown(
      main:
          '<div id="ratio" style="aspect-ratio:2">x</div>'
          '<span><b id="inline" style="display:inline-block">x</b></span>',
      id: 'other',
    );
    expect(doc.layoutWidthFor(doc.byId('ratio')), isFalse);
    expect(doc.layoutWidthFor(doc.byId('inline')), isFalse);
    expect(doc.widthReads, 0);
  });

  test('a box in a line already laid out is still left to a layout of '
      'what places it: its width is its fragments\'', () {
    final doc =
        layoutHtml(
            '<div><span id="inline" style="padding:1px">'
            '<i style="display:inline-block;width:30px;height:10px"></i>'
            '</span></div>',
            css: _css,
          )
          ..pump(400, 600, visibleBottom: 600)
          ..markPainted()
          ..restyleSlice = const Duration(milliseconds: 8);
    expect(doc.layout.deferral.isExact(doc.byId('inline')), isTrue);
    expect(doc.layoutWidthFor(doc.byId('inline')), isFalse);
    expect(doc.widthReads, 0);
  });

  test('a box placed out of the flow is read at its own width', () {
    final doc = _grown(
      main:
          '<div style="position:relative;width:90px">'
          '<div id="abs" style="position:absolute;left:0;right:10px">x</div>'
          '</div>',
      id: 'other',
    );
    final fresh = layoutHtml(
      '<div class="layout"><div class="side"><p>side</p></div>'
      '<div id="main"><p>a</p><div style="position:relative;width:90px">'
      '<div id="abs" style="position:absolute;left:0;right:10px">x</div>'
      '</div></div></div>',
      css: _css,
    );
    expect(doc.layoutWidthFor(doc.byId('abs')), isTrue);
    expect(doc.layout.width(doc.byId('abs')), fresh.rect('abs')[2]);
  });
}
