import 'package:fluffy_render/src/text/script_runs/unicode_scripts.dart';

/// Text cut into runs of one script as Chrome's `ScriptRunIterator` cuts
/// it before shaping: characters of Common and Inherited join the run they
/// are in, a character of several scripts narrows the run to those it
/// shares, a closing bracket takes the script of its opening one, and an
/// opening bracket that ends a run starts the next.
final class ScriptRuns {
  ScriptRuns(this._text) {
    if (_text.isEmpty) return;
    _current = [UnicodeScripts.common];
    _fetchNext(first: true);
  }

  final String _text;

  List<int> _current = const [];
  List<int> _next = const [];
  List<int> _ahead = const [];
  int _aheadPos = 0;
  int _aheadChar = 0;
  int _commonPreferred = UnicodeScripts.common;
  final List<(int, int)> _brackets = [];
  int _fixupDepth = 0;

  static const int _maxBrackets = 32;

  /// The runs of [text], as the offset each ends at and its script.
  static List<(int, int)> of(String text) {
    final runs = ScriptRuns(text);
    final out = <(int, int)>[];
    while (runs._consume(out)) {}
    return out;
  }

  bool _consume(List<(int, int)> out) {
    if (_current.isEmpty) return false;
    while (_aheadPos <= _text.length) {
      final pos =
          _aheadPos -
          switch (_aheadChar >= 0x10000) {
            true => 2,
            false => 1,
          };
      final char = _aheadChar;
      final swapped = _next;
      _next = _ahead;
      _ahead = swapped;
      if (_aheadPos == _text.length) {
        _aheadPos++;
      } else {
        _fetchNext();
      }
      final type = UnicodeScripts.bracketTypeOf(char);
      if (type == 1) _openBracket(char);
      if (type == 2) _closeBracket(char);
      if (!_mergeSets()) {
        final script = _resolve();
        _fixup(script, excludeLast: type == 1);
        out.add((pos, script));
        _current = _next;
        return true;
      }
    }
    out.add((_text.length, _resolve()));
    _current = const [];
    return true;
  }

  void _fetchNext({bool first = false}) {
    final unit = _text.codeUnitAt(_aheadPos);
    var codePoint = unit;
    if (unit & 0xFC00 == 0xD800 && _aheadPos + 1 < _text.length) {
      final low = _text.codeUnitAt(_aheadPos + 1);
      if (low & 0xFC00 == 0xDC00) {
        codePoint = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
      }
    }
    _aheadPos += switch (codePoint >= 0x10000) {
      true => 2,
      false => 1,
    };
    _aheadChar = codePoint;
    _ahead = UnicodeScripts.scriptsOf(codePoint);
    final inheritsMore =
        !first && _ahead.first == UnicodeScripts.inherited && _ahead.length > 1;
    if (!inheritsMore) return;
    if (_next.isNotEmpty && _next.first == UnicodeScripts.common) {
      _next = _ahead.sublist(1);
    }
    _ahead = const [UnicodeScripts.inherited];
  }

  void _openBracket(int char) {
    if (_brackets.length == _maxBrackets) {
      _brackets.removeAt(0);
      if (_fixupDepth == _maxBrackets) _fixupDepth--;
    }
    final wideCommon =
        _next.length == 1 &&
        _next.first == UnicodeScripts.common &&
        UnicodeScripts.isWideOpening(char);
    if (wideCommon) _next = UnicodeScripts.hanScripts;
    _brackets.add((char, UnicodeScripts.common));
    _fixupDepth++;
  }

  void _closeBracket(int char) {
    if (_brackets.isEmpty) return;
    final target = UnicodeScripts.pairOf(char);
    for (var index = _brackets.length - 1; index >= 0; index--) {
      if (_brackets[index].$1 != target) continue;
      var script = _brackets[index].$2;
      // A closing bracket of Han text keeps the Han script the run has, not
      // breaking it over the scripts of one family.
      if (_isHan(script)) {
        for (final current in _current) {
          if (!_isHan(current)) continue;
          script = current;
          break;
        }
      }
      if (script != UnicodeScripts.common) _next = [script];
      final popped = _brackets.length - 1 - index;
      _brackets.removeRange(index + 1, _brackets.length);
      _fixupDepth = switch (_fixupDepth - popped) {
        < 0 => 0,
        final depth => depth,
      };
      return;
    }
  }

  static bool _isHan(int script) =>
      script == UnicodeScripts.han ||
      script == UnicodeScripts.hiragana ||
      script == UnicodeScripts.bopomofo;

  bool _mergeSets() {
    if (_next.isEmpty || _current.isEmpty) return false;
    var priority = _current.first;
    if (_next.first <= UnicodeScripts.inherited) {
      final setsPreferred =
          _next.length == 2 &&
          priority <= UnicodeScripts.inherited &&
          _commonPreferred == UnicodeScripts.common;
      if (setsPreferred) _commonPreferred = _next[1];
      return true;
    }
    if (priority <= UnicodeScripts.inherited) {
      _current = _next;
      return true;
    }
    var havePriority = _next.contains(priority);
    if (_current.length == 1) return havePriority;
    var nextFrom = 0;
    if (!havePriority) {
      priority = _next.first;
      nextFrom = 1;
      havePriority = _current.skip(1).contains(priority);
    }
    final kept = <int>[if (havePriority) priority];
    if (nextFrom < _next.length) {
      final rest = _next.sublist(nextFrom);
      for (final script in _current.skip(1)) {
        if (rest.contains(script)) kept.add(script);
      }
    }
    if (kept.isEmpty) return false;
    _current = kept;
    return true;
  }

  void _fixup(int script, {required bool excludeLast}) {
    var count = _fixupDepth;
    if (count <= 0) return;
    if (count > _brackets.length) count = _brackets.length;
    var index = _brackets.length - 1;
    if (excludeLast) {
      index--;
      count--;
      _fixupDepth = 1;
    } else {
      _fixupDepth = 0;
    }
    for (; count > 0; index--, count--) {
      _brackets[index] = (_brackets[index].$1, script);
    }
  }

  int _resolve() => switch (_current.first) {
    UnicodeScripts.common => _commonPreferred,
    final script => script,
  };
}
