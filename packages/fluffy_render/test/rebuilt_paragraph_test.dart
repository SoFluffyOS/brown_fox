import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A paragraph the pool let go of is built again as its run was laid out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an aligned inline in a shrink-to-fit box keeps its text boxes once '
      'its paragraph is built again', () {
    final page = layoutHtml(
      '<div style="font:10px/10px x;display:table-cell"><a style="display:'
      'block"><span id=s style="vertical-align:top">ab cd</span></a></div>',
    );
    final span = page.byId('s');
    final laid = ClientRects(page.layout).of(span);
    expect(laid.single.width, 50);
    page.layout.paragraphs.clear();
    expect(ClientRects(page.layout).of(span), laid);
  });
}
