import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A box whose max-height cuts what it holds keeps its last child's bottom
/// margin inside, as a min-height that makes it taller does: only its own
/// bottom margin separates it from what follows, as Chrome lays it out
/// (probes t1124 s, t1144).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double nextTop(String parentStyle, {String childMargin = '30px'}) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}</style><div>'
      '<div style="margin-bottom:20px;$parentStyle">'
      '<div style="height:20px;margin-bottom:$childMargin"></div></div>'
      '<div id="n" style="height:20px"></div></div>',
    );
    return doc.layout.borderBoxInDocument(doc.byId('n')).top;
  }

  test('a max-height that cuts the content stops the collapse', () {
    expect(nextTop('max-height:10px'), 10 + 20);
    expect(nextTop('max-height:0'), 0 + 20);
    // A negative margin stays inside as well.
    expect(nextTop('max-height:10px', childMargin: '-30px'), 10 + 20);
  });

  test('one that does not cut it lets the margin through', () {
    expect(nextTop('max-height:100px'), 20 + 30);
    expect(nextTop('max-height:20px'), 20 + 30);
  });

  test('a cut inner box inside an uncut outer one', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}</style><div>'
      '<div style="max-height:10px">'
      '<div style="margin-bottom:20px;max-height:5px">'
      '<div style="height:20px;margin-bottom:30px"></div></div></div>'
      '<div id="n" style="height:20px"></div></div>',
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('n')).top, 5 + 20);
  });
}
