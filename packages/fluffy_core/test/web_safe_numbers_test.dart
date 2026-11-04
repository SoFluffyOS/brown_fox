import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

/// The largest integer a JavaScript number holds exactly: the engine's
/// constants stay within it, so the packages compile for the web.
const _maxSafeInteger = 9007199254740991;

void main() {
  test('the node ceiling that holds nothing back compiles for the web', () {
    expect(DocumentArena.noCeiling, lessThanOrEqualTo(_maxSafeInteger));
    expect(DocumentArena.noCeiling, greaterThan(1 << 40));
  });
}
