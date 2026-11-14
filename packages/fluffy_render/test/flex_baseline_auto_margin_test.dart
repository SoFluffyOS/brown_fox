import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flex item with an auto margin across its line takes no part in
/// baseline alignment: the others align by their baselines without it, and
/// its auto margins place it, as css-flexbox 8.3 and Chrome have it (probes
/// t1167 l, t1184, t1186 e..h). Ahem's baseline is 0.8em down.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> rects(String container, String items, List<String> ids) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/10px Ahem}'
      '.b{font-size:20px;line-height:20px}</style>'
      '<div id="f" style="display:flex;width:200px;$container">$items</div>',
    );
    return [
      for (final id in ids) doc.layout.borderBoxInDocument(doc.byId(id)).top,
      doc.layout.borderBoxInDocument(doc.byId('f')).height,
    ];
  }

  test('an auto margin leaves the baseline group', () {
    const items =
        '<div id="i1">X</div><div id="i2" class="b" style="margin-bottom:auto">'
        'X</div><div id="i3" style="margin-top:10px">X</div>';
    // i1 and i3 share a baseline 18 down; i2 stays at the top.
    expect(rects('align-items:baseline', items, ['i1', 'i2', 'i3']), [
      10,
      0,
      10,
      20,
    ]);
    const centered =
        '<div id="i1">X</div><div id="i2" class="b" style="margin:auto 0">'
        'X</div><div id="i3" style="margin-top:10px">X</div>';
    expect(
      rects('align-items:baseline;height:40px', centered, ['i1', 'i2', 'i3']),
      [10, 10, 10, 40],
    );
  });

  test('align-self: baseline with an auto margin too', () {
    const items =
        '<div id="i1" style="font-size:30px;line-height:30px;'
        'align-self:baseline;margin-top:auto">X</div>'
        '<div id="i2" style="align-self:baseline;margin-top:5px">X</div>';
    expect(rects('', items, ['i1', 'i2']), [0, 5, 30]);
  });
}
