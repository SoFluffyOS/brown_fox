/// A `name value` pair of `counter-reset`, `counter-increment` or
/// `counter-set`.
typedef CounterEntry = ({String name, int value});

/// Parses the value of a counter property: `none`, or names each followed by
/// an optional integer, which is [fallback] when left out.
List<CounterEntry> parseCounterEntries(String raw, int fallback) {
  final words = raw.trim().split(RegExp(r'\s+'));
  if (words.isEmpty || words.first.toLowerCase() == 'none') return const [];
  final entries = <CounterEntry>[];
  for (var index = 0; index < words.length; index++) {
    final word = words[index];
    if (word.isEmpty || int.tryParse(word) != null) continue;
    var value = fallback;
    if (index + 1 < words.length) {
      value = int.tryParse(words[index + 1]) ?? fallback;
    }
    entries.add((name: word, value: value));
  }
  return entries;
}

/// Writes [value] in the counter [style] of `counter()`: `decimal`,
/// `decimal-leading-zero`, `lower-roman`, `upper-roman`, `lower-alpha`,
/// `upper-alpha` and their `-latin` names, and `lower-greek`; `none` writes
/// nothing.
String formatCounter(int value, String style) {
  switch (style.trim().toLowerCase()) {
    case 'none':
      return '';
    case 'decimal-leading-zero':
      return decimalLeadingZero(value);
    case 'lower-greek':
      return lowerGreek(value);
    case 'lower-roman':
      return _roman(value).toLowerCase();
    case 'upper-roman':
      return _roman(value);
    case 'lower-alpha' || 'lower-latin':
      return _alphabetic(value, 0x61);
    case 'upper-alpha' || 'upper-latin':
      return _alphabetic(value, 0x41);
  }
  return '$value';
}

/// [value] in two digits at least, a leading zero before one digit: the
/// minus sign of a negative value takes the place of the zero, as Chrome
/// writes `decimal-leading-zero`.
String decimalLeadingZero(int value) => switch (value) {
  >= 0 && < 10 => '0$value',
  _ => '$value',
};

/// [value] in lower-case Greek letters, as `lower-greek` counts: α to ω,
/// then αα; below 1 in digits.
String lowerGreek(int value) {
  if (value <= 0) return '$value';
  const letters = 'αβγδεζηθικλμνξοπρστυφχψω';
  final out = <int>[];
  var rest = value;
  while (rest > 0) {
    rest--;
    out.add(letters.codeUnitAt(rest % letters.length));
    rest ~/= letters.length;
  }
  return String.fromCharCodes(out.reversed);
}

String _roman(int value) {
  if (value <= 0 || value >= 4000) return '$value';
  const numerals = [
    (1000, 'M'),
    (900, 'CM'),
    (500, 'D'),
    (400, 'CD'),
    (100, 'C'),
    (90, 'XC'),
    (50, 'L'),
    (40, 'XL'),
    (10, 'X'),
    (9, 'IX'),
    (5, 'V'),
    (4, 'IV'),
    (1, 'I'),
  ];
  final out = StringBuffer();
  var rest = value;
  for (final (size, letters) in numerals) {
    while (rest >= size) {
      out.write(letters);
      rest -= size;
    }
  }
  return out.toString();
}

String _alphabetic(int value, int firstLetter) {
  if (value <= 0) return '$value';
  final letters = <int>[];
  var rest = value;
  while (rest > 0) {
    rest--;
    letters.add(firstLetter + rest % 26);
    rest ~/= 26;
  }
  return String.fromCharCodes(letters.reversed);
}

final class _Counter {
  _Counter(this.value, this.scope);

  int value;

  /// The scope that created the counter, which ends it.
  final int scope;
}

/// The counters in effect at a point of a document walked in order. A
/// counter lives in the scope of the element that made it: that element's
/// following siblings and everything below them.
final class CounterScopes {
  final Map<String, List<_Counter>> _byName = {};
  final List<List<String>> _created = [[]];

  int get _scope => _created.length - 1;

  /// Starts the scope of the children of the element just visited.
  void beginChildren() => _created.add([]);

  /// Ends the scope the last [beginChildren] started, and its counters.
  void endChildren() {
    final scope = _scope;
    for (final name in _created.removeLast()) {
      _byName[name]?.removeWhere((counter) => counter.scope == scope);
    }
  }

  /// `counter-reset`: a new counter that replaces one a sibling made.
  void reset(String name, int value) {
    final stack = _byName[name] ??= [];
    if (stack.isNotEmpty && stack.last.scope == _scope) stack.removeLast();
    stack.add(_Counter(value, _scope));
    _created[_scope].add(name);
  }

  /// `counter-set`, making the counter first when none is in scope.
  void set(String name, int value) => _counter(name).value = value;

  /// `counter-increment`, making the counter first when none is in scope.
  void increment(String name, int by) => _counter(name).value += by;

  _Counter _counter(String name) {
    final stack = _byName[name] ??= [];
    if (stack.isEmpty) reset(name, 0);
    return stack.last;
  }

  /// The value `counter(name)` shows.
  int valueOf(String name) => switch (_byName[name]) {
    final stack? when stack.isNotEmpty => stack.last.value,
    _ => 0,
  };

  /// The values `counters(name)` joins, outermost first.
  List<int> valuesOf(String name) {
    final stack = _byName[name];
    if (stack == null || stack.isEmpty) return const [0];
    return [for (final counter in stack) counter.value];
  }
}

/// The text of a `counter()` or `counters()` function in a `content` value,
/// whose [token] is the whole call.
String counterFunctionText(String token, CounterScopes scopes) {
  final open = token.indexOf('(');
  final close = token.lastIndexOf(')');
  if (open < 0 || close < open) return '';
  final isPlural = token.substring(0, open).trim().toLowerCase() == 'counters';
  final arguments = [
    for (final part in token.substring(open + 1, close).split(',')) part.trim(),
  ];
  if (arguments.isEmpty || arguments.first.isEmpty) return '';
  final name = arguments.first;
  if (!isPlural) {
    final style = switch (arguments.length > 1) {
      true => arguments[1],
      false => 'decimal',
    };
    return formatCounter(scopes.valueOf(name), style);
  }
  var separator = '';
  if (arguments.length > 1) {
    separator = arguments[1].replaceAll(RegExp('^["\']|["\']\$'), '');
  }
  final style = switch (arguments.length > 2) {
    true => arguments[2],
    false => 'decimal',
  };
  return scopes
      .valuesOf(name)
      .map((value) => formatCounter(value, style))
      .join(separator);
}
