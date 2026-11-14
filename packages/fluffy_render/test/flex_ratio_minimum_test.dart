import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The automatic minimum width of a flex item with an `aspect-ratio` comes
/// from its content, kept within the widths its min-height and max-height
/// give through the ratio (css-flexbox 4.5), as Chrome bounds it (probes
/// t1161 f, t1187). Ahem letters are 10px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> widths(String first, String second, {String text = ''}) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/10px Ahem}</style>'
      '<div style="display:flex;width:200px">'
      '<div id="a" style="flex:1 1 0;$first">$text</div>'
      '<div id="b" style="flex:1 1 0;$second"></div></div>',
    );
    return [
      doc.layout.borderBoxInDocument(doc.byId('a')).width,
      doc.layout.borderBoxInDocument(doc.byId('b')).width,
    ];
  }

  test('max-height caps the minimum its height gives', () {
    expect(
      widths(
        'aspect-ratio:2/1;height:60px;max-height:40px',
        'aspect-ratio:2/1;min-height:50px',
      ),
      [100, 100],
    );
    expect(widths('aspect-ratio:1/1;height:150px;max-height:50px', ''), [
      100,
      100,
    ]);
  });

  test('min-height raises it, max-height caps its content', () {
    expect(widths('aspect-ratio:2/1;min-height:60px', ''), [120, 80]);
    expect(
      widths('aspect-ratio:2/1;max-height:20px', '', text: 'XXXXXXXXXXXXXXX'),
      [100, 100],
    );
    // Without an automatic minimum nothing changes.
    expect(widths('aspect-ratio:2/1;min-height:60px;min-width:0', ''), [
      100,
      100,
    ]);
  });
}
