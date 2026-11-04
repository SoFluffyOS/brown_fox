import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a document made with little room grows to hold a large page', () {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem'),
      capacity: 64,
    );
    expect(document.arena.capacity, 64);
    expect(document.layout.store.capacity, 64);
    final html = [for (var i = 0; i < 300; i++) '<p style="margin:0">$i</p>'];
    document
      ..extraSheets.add('body { margin: 0; font: 10px/10px Ahem }')
      ..loadString(html.join());
    final height = document.pump(400, 300);
    expect(document.arena.capacity, greaterThan(300));
    expect(height, 3000);
  });
}
