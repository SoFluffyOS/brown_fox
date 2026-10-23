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
  ];
}

/// Global string interning shared by HTML, CSS and script. Every name is
/// hashed once into a small integer; later comparisons are integer equality.
final class AtomTable {
  AtomTable() {
    for (final name in Atoms.seed) {
      _register(name);
    }
  }

  final Map<String, int> _ids = {};
  final List<String> _names = [];

  /// Number of interned atoms.
  int get length => _names.length;

  /// Atom id for [name], interning it on first sight.
  int intern(String name) {
    if (_ids[name] case final existing?) return existing;
    return _register(name);
  }

  /// Atom id for [name] only if it was interned before, otherwise `-1`.
  int lookup(String name) => _ids[name] ?? -1;

  /// ASCII-lowercases [name] first, for HTML tag and attribute names.
  int internLower(String name) => intern(_asciiLower(name));

  String resolve(int atom) => _names[atom];

  int _register(String name) {
    final id = _names.length;
    _names.add(name);
    _ids.putIfAbsent(name, () => id);
    return _ids[name] ?? id;
  }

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
      final unit = name.codeUnitAt(index);
      buffer.writeCharCode(switch (unit >= 0x41 && unit <= 0x5A) {
        true => unit + 0x20,
        false => unit,
      });
    }
    return buffer.toString();
  }
}
