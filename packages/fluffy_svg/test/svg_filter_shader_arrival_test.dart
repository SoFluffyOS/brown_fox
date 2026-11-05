import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a picture drawn before its filter shaders arrive is told when they '
      'do, so it is drawn again', () async {
    final image = SvgImage.parse(
      '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20">'
      '<filter id="f"><feTurbulence baseFrequency="0.1"/></filter>'
      '<rect width="20" height="20" filter="url(#f)"/></svg>',
    );
    if (image == null) fail('no picture');
    var told = 0;
    image.addListener(() => told++);
    expect(SvgFilterShaders.isLoaded, isFalse);
    final recorder = ui.PictureRecorder();
    image.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 20, 20));
    recorder.endRecording().dispose();
    await SvgFilterShaders.load();
    expect(told, 1);
  });
}
