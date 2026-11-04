import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

void main() {
  test('releasing the process caches empties every shared cache', () {
    final parser = StyleSheetParser(AtomTable());
    SheetCache.shared.parse(parser, 'p { color: red } a { color: blue }');
    expect(SheetCache.shared.chars, greaterThan(0));
    expect(ProcessCaches.bytes, greaterThan(0));
    ProcessCaches.release();
    expect(SheetCache.shared.chars, 0);
    expect(SharedImages.instance.bytes, 0);
    expect(MemoryCodeCache.shared.length, 0);
    expect(ProcessCaches.bytes, 0);
  });
}
