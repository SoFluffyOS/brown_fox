import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an old flexible box lays its boxes out down its orientation, each '
      'its own size, its inline ones run on in one anonymous box', () {
    final page = layoutHtml(
      '<div style="font:10px/10px x;width:100px">'
      '<div id=h style="display:-webkit-box"><div id=h1 style="width:80px">'
      'x</div><div id=h2 style="width:80px">y</div></div>'
      '<div id=v style="display:-webkit-box;-webkit-box-orient:vertical">'
      '<div id=v1>a</div><span id=v2>b</span> <span id=v3>c</span></div>'
      '</div>',
    );
    expect(page.boxOf('h1').width, 80);
    expect(page.boxOf('h2').x, 80);
    expect(page.boxOf('h2').y, page.boxOf('h1').y);
    expect(page.boxOf('v1').width, 100);
    expect(page.boxOf('v').height, 20);
  });
}
