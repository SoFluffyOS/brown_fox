import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/src/source/source.dart';

/// Atoms seeded into every [AtomTable] at a fixed id, so the tokenizer, the
/// cascade and the script VM can compare them as integer constants.
abstract final class Atoms {
  static const int none = 0;
  static const int text = 1;
  static const int comment = 2;
  static const int document = 3;
  static const int doctype = 4;
  static const int html = 5;
  static const int head = 6;
  static const int body = 7;
  static const int title = 8;
  static const int style = 9;
  static const int script = 10;
  static const int link = 11;
  static const int meta = 12;
  static const int base = 13;
  static const int div = 14;
  static const int span = 15;
  static const int p = 16;
  static const int a = 17;
  static const int button = 18;
  static const int input = 19;
  static const int img = 20;
  static const int br = 21;
  static const int hr = 22;
  static const int ul = 23;
  static const int ol = 24;
  static const int li = 25;
  static const int h1 = 26;
  static const int h2 = 27;
  static const int h3 = 28;
  static const int h4 = 29;
  static const int h5 = 30;
  static const int h6 = 31;
  static const int pre = 32;
  static const int code = 33;
  static const int table = 34;
  static const int tr = 35;
  static const int td = 36;
  static const int th = 37;
  static const int textarea = 38;
  static const int select = 39;
  static const int option = 40;
  static const int label = 41;
  static const int form = 42;
  static const int idAttr = 43;
  static const int classAttr = 44;
  static const int hrefAttr = 45;
  static const int srcAttr = 46;
  static const int relAttr = 47;
  static const int typeAttr = 48;
  static const int valueAttr = 49;
  static const int click = 50;
  static const int textContent = 51;
  static const int innerHTML = 52;
  static const int classList = 53;
  static const int mouseover = 54;
  static const int mouseout = 55;
  static const int mousedown = 56;
  static const int mouseup = 57;
  static const int change = 58;
  static const int keydown = 59;
  static const int submit = 60;
  static const int checked = 61;
  static const int disabled = 62;
  static const int placeholder = 63;
  static const int width = 64;
  static const int height = 65;
  static const int name = 66;
  static const int length = 67;
  static const int section = 68;
  static const int article = 69;
  static const int aside = 70;
  static const int nav = 71;
  static const int header = 72;
  static const int footer = 73;
  static const int main = 74;
  static const int blockquote = 75;
  static const int dl = 76;
  static const int dt = 77;
  static const int dd = 78;
  static const int fieldset = 79;
  static const int figure = 80;
  static const int figcaption = 81;
  static const int address = 82;
  static const int details = 83;
  static const int summary = 84;
  static const int thead = 85;
  static const int tbody = 86;
  static const int tfoot = 87;
  static const int caption = 88;
  static const int col = 89;
  static const int colgroup = 90;
  static const int em = 91;
  static const int strong = 92;
  static const int b = 93;
  static const int i = 94;
  static const int u = 95;
  static const int small = 96;
  static const int sub = 97;
  static const int sup = 98;
  static const int mark = 99;
  static const int abbr = 100;
  static const int area = 101;
  static const int embed = 102;
  static const int source = 103;
  static const int track = 104;
  static const int wbr = 105;
  static const int param = 106;
  static const int center = 107;
  static const int canvas = 108;
  static const int svg = 109;
  static const int iframe = 110;
  static const int video = 111;
  static const int audio = 112;
  static const int noscript = 113;
  static const int template = 114;
  static const int menu = 115;
  static const int dialog = 116;
  static const int legend = 117;
  static const int optgroup = 118;
  static const int pseudoBefore = 119;
  static const int pseudoAfter = 120;

  static const List<String> seed = [
    '',
    '#text',
    '#comment',
    '#document',
    '#doctype',
    'html',
    'head',
    'body',
    'title',
    'style',
    'script',
    'link',
    'meta',
    'base',
    'div',
    'span',
    'p',
    'a',
    'button',
    'input',
    'img',
    'br',
    'hr',
    'ul',
    'ol',
    'li',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'pre',
    'code',
    'table',
    'tr',
    'td',
    'th',
    'textarea',
    'select',
    'option',
    'label',
    'form',
    'id',
    'class',
    'href',
    'src',
    'rel',
    'type',
    'value',
    'click',
    'textContent',
    'innerHTML',
    'classList',
    'mouseover',
    'mouseout',
    'mousedown',
    'mouseup',
    'change',
    'keydown',
    'submit',
    'checked',
    'disabled',
    'placeholder',
    'width',
    'height',
    'name',
    'length',
    'section',
    'article',
    'aside',
    'nav',
    'header',
    'footer',
    'main',
    'blockquote',
    'dl',
    'dt',
    'dd',
    'fieldset',
    'figure',
    'figcaption',
    'address',
    'details',
    'summary',
    'thead',
    'tbody',
    'tfoot',
    'caption',
    'col',
    'colgroup',
    'em',
    'strong',
    'b',
    'i',
    'u',
    'small',
    'sub',
    'sup',
    'mark',
    'abbr',
    'area',
    'embed',
    'source',
    'track',
    'wbr',
    'param',
    'center',
    'canvas',
    'svg',
    'iframe',
    'video',
    'audio',
    'noscript',
    'template',
    'menu',
    'dialog',
    'legend',
    'optgroup',
    '::before',
    '::after',
  ];
}

/// Global string interning shared by HTML, CSS and script. Every name is
/// hashed once into a small integer; later comparisons are integer equality.
final class AtomTable {
  /// A table holding the seeded names of [Atoms] under their ids.
  factory AtomTable() {
    final table = AtomTable._sized(_initialSlots);
    Atoms.seed.forEach(table.intern);
    return table;
  }

  /// A table of [names] alone, which hold no name twice, each with its
  /// place in the list as its id: an index of a fixed list of names that
  /// [lookup] reads, made in one pass where a map of them grows and
  /// rehashes as it is filled.
  factory AtomTable.only(List<String> names) {
    final table = AtomTable._sized(_slotsFor(names.length));
    names.forEach(table.intern);
    return table;
  }

  AtomTable._sized(int size)
    : _names = [],
      _slots = Int32List(size)..fillRange(0, size, -1),
      _slotMask = size - 1,
      _origin = null,
      _originLength = 0;

  /// Slots at most a quarter full for [count] names.
  static int _slotsFor(int count) {
    var size = 16;
    while (size < count * 4) {
      size *= 2;
    }
    return size;
  }

  /// Room for the seed, a user-agent sheet's names and those drawing and
  /// presentation attributes read, before the slots first grow.
  static const int _initialSlots = 1024;

  AtomTable._copyOf(AtomTable base)
    : _names = List.of(base._names),
      _slots = Int32List.fromList(base._slots),
      _slotMask = base._slotMask,
      _origin = base,
      _originLength = base._names.length;

  /// The table that [AtomTable.fromShared] copies. Only append to it, so an
  /// id handed out once means the same name in every copy made later.
  static final AtomTable shared = AtomTable();

  /// A table that starts with every name of [shared], with the same ids.
  /// Work done once against [shared], such as parsing the user-agent
  /// stylesheet, can then be reused by every document.
  factory AtomTable.fromShared() => AtomTable._copyOf(shared);

  final List<String> _names;
  Int32List _slots;
  int _slotMask;
  final AtomTable? _origin;
  final int _originLength;

  /// Whether this table was copied from [base] when [base] already held at
  /// least [count] names, so those names have the same ids here.
  bool hasPrefixOf(AtomTable base, int count) =>
      identical(_origin, base) && _originLength >= count;

  /// Number of interned atoms.
  int get length => _names.length;

  /// The table this one was copied from, and how many names it held then;
  /// `null` and `0` for a table made on its own.
  ({AtomTable? base, int length}) get origin =>
      (base: _origin, length: _originLength);

  /// How many leading ids mean the same name here and in [other]: all of
  /// them for the same table, those of the shared table both were copied
  /// from, else the seeded names every table starts with.
  int commonPrefix(AtomTable other) {
    if (identical(this, other)) return 0x1FFFFFFFFFFFFF;
    final origin = _origin;
    if (origin != null && identical(origin, other._origin)) {
      return math.min(_originLength, other._originLength);
    }
    if (identical(origin, other)) return _originLength;
    if (identical(other._origin, this)) return other._originLength;
    return Atoms.seed.length;
  }

  /// Atom id for [name], interning it on first sight.
  int intern(String name) {
    final slot = _slotOf(name);
    final existing = _slots[slot];
    if (existing >= 0) return existing;
    return _register(name, slot);
  }

  /// Atom id for [name] only if it was interned before, otherwise `-1`.
  int lookup(String name) => _slots[_slotOf(name)];

  /// The slot that holds [name], or the free slot where it would go: one
  /// hash over its characters, which [internSlice] computes alike, in
  /// place of a map beside the slots that every name was also put in.
  int _slotOf(String name) {
    var hash = _fnvBasis;
    for (var index = 0; index < name.length; index++) {
      hash = _mix(hash, name.codeUnitAt(index));
    }
    var slot = hash & _slotMask;
    while (true) {
      final candidate = _slots[slot];
      if (candidate < 0 || _names[candidate] == name) return slot;
      slot = (slot + 1) & _slotMask;
    }
  }

  /// ASCII-lowercases [name] first, for HTML tag and attribute names.
  int internLower(String name) => intern(_asciiLower(name));

  /// Interns the lowercased text in `[start, end)` of [source] without
  /// allocating when the name is already known.
  int internSliceLower(SourceText source, int start, int end) =>
      _internSlice(source, start, end, lower: true);

  /// Interns the text in `[start, end)` of [source] exactly as written,
  /// without allocating when the name is already known.
  int internSlice(SourceText source, int start, int end) =>
      _internSlice(source, start, end, lower: false);

  int _internSlice(
    SourceText source,
    int start,
    int end, {
    required bool lower,
  }) {
    var hash = _fnvBasis;
    for (var index = start; index < end; index++) {
      final unit = source.codeUnitAt(index);
      hash = _mix(hash, switch (lower) {
        true => _lower(unit),
        false => unit,
      });
    }
    var slot = hash & _slotMask;
    while (true) {
      final candidate = _slots[slot];
      if (candidate < 0) break;
      if (_matches(_names[candidate], source, start, end, lower: lower)) {
        return candidate;
      }
      slot = (slot + 1) & _slotMask;
    }
    final text = source.slice(start, end);
    return intern(switch (lower) {
      true => _asciiLower(text),
      false => text,
    });
  }

  String resolve(int atom) => _names[atom];

  /// The names of the atoms from id [start] on, in id order, so another
  /// isolate can build a table with the same ids.
  List<String> namesFrom(int start) => _names.sublist(start);

  int _register(String name, int slot) {
    final id = _names.length;
    _names.add(name);
    _slots[slot] = id;
    if (_names.length * 2 > _slots.length) _growSlots();
    return id;
  }

  void _growSlots() {
    final size = _slots.length * 2;
    _slots = Int32List(size)..fillRange(0, size, -1);
    _slotMask = size - 1;
    for (var id = 0; id < _names.length; id++) {
      _slots[_slotOf(_names[id])] = id;
    }
  }

  static bool _matches(
    String name,
    SourceText source,
    int start,
    int end, {
    required bool lower,
  }) {
    if (name.length != end - start) return false;
    for (var index = 0; index < name.length; index++) {
      final unit = source.codeUnitAt(start + index);
      final expected = switch (lower) {
        true => _lower(unit),
        false => unit,
      };
      if (name.codeUnitAt(index) != expected) return false;
    }
    return true;
  }

  static const int _fnvBasis = 0x811C9DC5;

  static int _mix(int hash, int unit) =>
      ((hash ^ unit) * 0x01000193) & 0x7FFFFFFF;

  static int _lower(int unit) => switch (unit >= 0x41 && unit <= 0x5A) {
    true => unit + 0x20,
    false => unit,
  };

  static String _asciiLower(String name) {
    var needsLowering = false;
    for (var index = 0; index < name.length; index++) {
      final unit = name.codeUnitAt(index);
      if (unit >= 0x41 && unit <= 0x5A) {
        needsLowering = true;
        break;
      }
    }
    if (!needsLowering) return name;
    final buffer = StringBuffer();
    for (var index = 0; index < name.length; index++) {
      buffer.writeCharCode(_lower(name.codeUnitAt(index)));
    }
    return buffer.toString();
  }
}
