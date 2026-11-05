import 'package:fluffy_markdown/src/inline/inline.dart';
import 'package:fluffy_markdown/src/refs/refs.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// Reads link reference definitions from the start of a paragraph.
abstract final class DefinitionParser {
  /// Reads the definition at [start] of [subject] into [definitions] and
  /// returns where the paragraph goes on after it, or `-1` when no
  /// definition starts there.
  static int parse(Subject subject, int start, LinkDefinitions definitions) {
    final text = subject.text;
    final end = subject.end;
    final labelEnd = LinkSyntax.scanLabel(text, start, end);
    if (labelEnd < 0) return -1;
    if (!LinkSyntax.hasContent(text, start + 1, labelEnd - 1)) return -1;
    if (labelEnd >= end || text.codeUnitAt(labelEnd) != Chars.colon) {
      return -1;
    }
    final urlAt = LinkSyntax.skipSpacesAndLine(text, labelEnd + 1, end);
    final destination = LinkSyntax.scanDestination(text, urlAt, end);
    if (destination == null) return -1;
    final (afterUrl, urlStart, urlEnd) = destination;
    final isPointy = urlAt < end && text.codeUnitAt(urlAt) == Chars.lessThan;
    if (!isPointy && urlEnd == urlStart) return -1;
    var cursor = afterUrl;
    final beforeTitle = cursor;
    final titleAt = LinkSyntax.skipSpacesAndLine(text, cursor, end);
    final titleEnd = switch (titleAt != beforeTitle) {
      true => LinkSyntax.scanTitle(text, titleAt, end),
      false => -1,
    };
    var hasTitle = titleEnd >= 0;
    if (hasTitle) cursor = titleEnd;
    var lineEnd = _lineEndAfterSpaces(text, cursor, end);
    if (lineEnd < 0 && hasTitle) {
      hasTitle = false;
      cursor = beforeTitle;
      lineEnd = _lineEndAfterSpaces(text, cursor, end);
    }
    if (lineEnd < 0) return -1;
    final label = LinkSyntax.normalizeLabel(text, start + 1, labelEnd - 1);
    final url = LinkSyntax.normalizeUrl(
      Entities.unescape(text, urlStart, urlEnd),
    );
    final title = switch (hasTitle) {
      true => Entities.unescape(text, titleAt + 1, titleEnd - 1),
      false => null,
    };
    final (sourceUrlStart, sourceUrlEnd) = _sourceRange(
      subject,
      urlStart,
      urlEnd,
    );
    final (sourceTitleStart, sourceTitleEnd) = switch (hasTitle) {
      true => _sourceRange(subject, titleAt + 1, titleEnd - 1),
      false => (-1, -1),
    };
    definitions.define(
      label,
      LinkDefinition(
        url: url,
        title: title,
        urlStart: sourceUrlStart,
        urlEnd: sourceUrlEnd,
        titleStart: sourceTitleStart,
        titleEnd: sourceTitleEnd,
        at: subject.toSource(start),
      ),
    );
    return lineEnd;
  }

  /// Past the line ending after spaces from [start], or the end of the
  /// text, or `-1` when something else follows.
  static int _lineEndAfterSpaces(String text, int start, int end) {
    final cursor = LinkSyntax.skipSpaces(text, start, end);
    if (cursor >= end) return end;
    final after = LinkSyntax.skipLineEnd(text, cursor, end);
    if (after == cursor) return -1;
    return after;
  }

  /// The source range `[from, to)` of the subject comes from, or `-1`s
  /// when it is not one range of the source.
  static (int, int) _sourceRange(Subject subject, int from, int to) {
    final sourceFrom = subject.toSource(from);
    final sourceTo = subject.toSource(to);
    final sameText =
        sourceTo - sourceFrom == to - from &&
        subject.source.substring(sourceFrom, sourceTo) ==
            subject.text.substring(from, to);
    return switch (sameText) {
      true => (sourceFrom, sourceTo),
      false => (-1, -1),
    };
  }
}
