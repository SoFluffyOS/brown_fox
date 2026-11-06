import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

void main() {
  test('a change applies its edits in order to the text before them', () {
    const change = SourceChange([
      SourceEdit.insert(1, 'X'),
      SourceEdit.delete(3, 5),
      SourceEdit(6, 7, 'YZ'),
    ]);
    expect(change.applyTo('abcdefg'), 'aXbcfYZ');
  });

  test('offsets map past insertions and into replacements', () {
    const change = SourceChange([
      SourceEdit.insert(2, '__'),
      SourceEdit(4, 6, 'Q'),
    ]);
    expect(change.mapOffset(0), 0);
    expect(change.mapOffset(2), 4);
    expect(change.mapOffset(3), 5);
    expect(change.mapOffset(5), 7);
    expect(change.mapOffset(7), 8);
    expect(change.selection, isNull);
    expect(const SourceChange.select((base: 1, extent: 3)).keepsText, isTrue);
  });
}
