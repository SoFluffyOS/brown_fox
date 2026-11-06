import 'package:fluffy_html/fluffy_html.dart';

/// Gathers the edits of one change, in any order, into the ordered,
/// separate edits a [SourceChange] holds: ranges that touch or overlap
/// become one, and text put in where a removal starts goes in its place.
final class EditList {
  final List<SourceEdit> _edits = [];

  bool get isEmpty => _edits.isEmpty;

  void delete(int start, int end) {
    if (end <= start) return;
    _edits.add(SourceEdit.delete(start, end));
  }

  void insert(int offset, String text) {
    if (text.isEmpty) return;
    _edits.add(SourceEdit.insert(offset, text));
  }

  void replace(int start, int end, String text) {
    if (end <= start && text.isEmpty) return;
    _edits.add(SourceEdit(start, end, text));
  }

  /// The edits in order, merged.
  List<SourceEdit> build() {
    final sorted = [..._edits]
      ..sort((a, b) {
        final byStart = a.start.compareTo(b.start);
        if (byStart != 0) return byStart;
        // An insertion goes before a removal that starts where it is.
        return (a.end - a.start).compareTo(b.end - b.start);
      });
    final merged = <SourceEdit>[];
    for (final edit in sorted) {
      if (merged.isEmpty) {
        merged.add(edit);
        continue;
      }
      final last = merged.last;
      final joins = edit.start <= last.end;
      if (!joins) {
        merged.add(edit);
        continue;
      }
      final end = switch (edit.end > last.end) {
        true => edit.end,
        false => last.end,
      };
      merged[merged.length - 1] = SourceEdit(
        last.start,
        end,
        '${last.text}${edit.text}',
      );
    }
    return merged;
  }

  /// The change of these edits, the caret at [caret], an offset into the
  /// text before them that ends up after any text put in there.
  SourceChange changeWithCaret(int caret) {
    final edits = build();
    final at = mapAfter(edits, caret);
    return SourceChange(edits, selection: (base: at, extent: at));
  }

  /// Where [offset] goes after [edits], after any text put in there.
  static int mapAfter(List<SourceEdit> edits, int offset) {
    var shift = 0;
    for (final edit in edits) {
      if (edit.start > offset) break;
      if (edit.end > offset || (edit.start == offset && edit.end == offset)) {
        return edit.start + shift + edit.text.length;
      }
      if (edit.start == offset) return edit.start + shift + edit.text.length;
      shift += edit.delta;
    }
    return offset + shift;
  }
}
