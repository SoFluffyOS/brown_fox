import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

void main() {
  test('every object keeps its property values in a fixed-length list', () {
    final js = JsHarness();
    js.run('''
      var plain = {};
      var grown = {a: 1, b: 2, c: 3, d: 4, e: 5};
      var spread = {...grown};
      var args = (function () { return arguments; })(1, 2);
      result = [plain, grown, spread, args];''');
    final objects = (js.vm.globalObject.lookup('result') as JsArray).list;
    for (final object in objects.cast<JsObject>()) {
      expect(() => object.slots.add(0), throwsUnsupportedError);
    }
  });
}
