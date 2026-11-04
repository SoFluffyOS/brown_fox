import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';

/// Builds the tree of an XML document, as `DOMParser` does for
/// `application/xml` and `text/xml`: names keep the case they are written
/// in, every element is closed, and text holds only the five XML entities
/// and character references. Declarations, processing instructions and the
/// doctype are read past.
final class XmlTreeBuilder {
  XmlTreeBuilder(this.ctx, this.text);

  final DomContext ctx;
  final String text;
  var _at = 0;

  DocumentArena get _arena => ctx.arena;

  /// Parses [text] into [root]; false when it is not well-formed, with
  /// whatever was built left for the caller to clear.
  bool buildInto(int root) {
    final open = <(int, String)>[];
    var sawRoot = false;
    while (_at < text.length) {
      final parent = switch (open.isEmpty) {
        true => root,
        false => open.last.$1,
      };
      final lt = text.indexOf('<', _at);
      final end = switch (lt) {
        < 0 => text.length,
        _ => lt,
      };
      if (end > _at) {
        final run = text.substring(_at, end);
        _at = end;
        if (open.isEmpty) {
          if (run.trim().isNotEmpty) return false;
          continue;
        }
        final decoded = _decode(run);
        if (decoded == null) return false;
        _arena.appendChild(parent, ctx.createDetachedText(decoded));
        continue;
      }
      if (text.startsWith('<!--', _at)) {
        final close = text.indexOf('-->', _at + 4);
        if (close < 0) return false;
        final body = text.substring(_at + 4, close);
        _at = close + 3;
        _arena.appendChild(parent, ctx.createDetachedComment(body));
        continue;
      }
      if (text.startsWith('<![CDATA[', _at)) {
        final close = text.indexOf(']]>', _at + 9);
        if (close < 0 || open.isEmpty) return false;
        final body = text.substring(_at + 9, close);
        _at = close + 3;
        _arena.appendChild(parent, ctx.createDetachedText(body));
        continue;
      }
      if (text.startsWith('<?', _at)) {
        final close = text.indexOf('?>', _at + 2);
        if (close < 0) return false;
        _at = close + 2;
        continue;
      }
      if (text.startsWith('<!', _at)) {
        if (!_skipDeclaration()) return false;
        continue;
      }
      if (text.startsWith('</', _at)) {
        _at += 2;
        final name = _name();
        _space();
        if (name == null || !text.startsWith('>', _at)) return false;
        _at++;
        if (open.isEmpty || open.last.$2 != name) return false;
        open.removeLast();
        continue;
      }
      _at++;
      final name = _name();
      if (name == null) return false;
      if (open.isEmpty && sawRoot) return false;
      final element = ctx.createDetachedElement(_arena.atoms.intern(name));
      ctx.xmlElements.add(element);
      if (!_attributes(element)) return false;
      _arena.appendChild(parent, element);
      if (open.isEmpty) sawRoot = true;
      if (text.startsWith('/>', _at)) {
        _at += 2;
        continue;
      }
      if (!text.startsWith('>', _at)) return false;
      _at++;
      open.add((element, name));
    }
    return sawRoot && open.isEmpty;
  }

  bool _attributes(int element) {
    final seen = <String>{};
    while (true) {
      final spaced = _space();
      if (_at >= text.length) return false;
      if (text.startsWith('/>', _at) || text.startsWith('>', _at)) return true;
      if (!spaced) return false;
      final name = _name();
      if (name == null || !seen.add(name)) return false;
      _space();
      if (!text.startsWith('=', _at)) return false;
      _at++;
      _space();
      if (_at >= text.length) return false;
      final quote = text[_at];
      if (quote != '"' && quote != "'") return false;
      final close = text.indexOf(quote, _at + 1);
      if (close < 0) return false;
      final raw = text.substring(_at + 1, close);
      _at = close + 1;
      if (raw.contains('<')) return false;
      final value = _decode(raw);
      if (value == null) return false;
      _arena.setAttribute(element, _arena.atoms.intern(name), value);
    }
  }

  /// Reads past `<!DOCTYPE ...>`, with any internal subset in brackets.
  bool _skipDeclaration() {
    var depth = 0;
    for (var index = _at + 2; index < text.length; index++) {
      switch (text[index]) {
        case '[':
          depth++;
        case ']':
          depth--;
        case '>' when depth <= 0:
          _at = index + 1;
          return true;
      }
    }
    return false;
  }

  static final RegExp _nameAt = RegExp(r'[A-Za-z_:À-￿][\w.\-:·À-￿]*');

  String? _name() {
    final match = _nameAt.matchAsPrefix(text, _at);
    if (match == null) return null;
    _at = match.end;
    return match.group(0);
  }

  bool _space() {
    final start = _at;
    while (_at < text.length && ' \t\r\n'.contains(text[_at])) {
      _at++;
    }
    return _at > start;
  }

  static const Map<String, String> _entities = {
    'lt': '<',
    'gt': '>',
    'amp': '&',
    'quot': '"',
    'apos': "'",
  };

  /// [run] with its entity and character references replaced; null when
  /// one is not an XML one.
  static String? _decode(String run) {
    if (!run.contains('&')) return run;
    final out = StringBuffer();
    var index = 0;
    while (index < run.length) {
      final amp = run.indexOf('&', index);
      if (amp < 0) {
        out.write(run.substring(index));
        break;
      }
      out.write(run.substring(index, amp));
      final semi = run.indexOf(';', amp);
      if (semi < 0) return null;
      final name = run.substring(amp + 1, semi);
      final code = switch (name) {
        final hex when hex.startsWith('#x') => int.tryParse(
          hex.substring(2),
          radix: 16,
        ),
        final decimal when decimal.startsWith('#') => int.tryParse(
          decimal.substring(1),
        ),
        _ => null,
      };
      if (code != null) {
        if (code <= 0 || code > 0x10FFFF) return null;
        out.writeCharCode(code);
      } else if (_entities[name] case final entity?) {
        out.write(entity);
      } else {
        return null;
      }
      index = semi + 1;
    }
    return out.toString();
  }
}
