import 'package:fluffy_css/src/values/css_value.dart';

/// The system colors a page can name, and the pair of colors a browser uses
/// for each in a light and a dark `color-scheme`, as Chrome shows them.
abstract final class SystemColors {
  static const Map<String, CssValue> _named = {
    'canvas': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'canvastext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'linktext': CssValue.schemeColor(0xFF0000EE, 0xFF9E9EFF),
    'visitedtext': CssValue.schemeColor(0xFF551A8B, 0xFFD0ADF0),
    'activetext': CssValue.schemeColor(0xFFFF0000, 0xFFFF0000),
    'buttonface': CssValue.schemeColor(0xFFEFEFEF, 0xFF6B6B6B),
    'buttontext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'buttonborder': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'field': CssValue.schemeColor(0xFFFFFFFF, 0xFF3B3B3B),
    'fieldtext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'graytext': CssValue.schemeColor(0xFF808080, 0xFF808080),
    'highlight': CssValue.schemeColor(0xCC0041C6, 0xCC0041C6),
    'highlighttext': CssValue.schemeColor(0xFFFFFFFF, 0xFFFFFFFF),
    'mark': CssValue.schemeColor(0xFFFFFF00, 0xFFFFFF00),
    'marktext': CssValue.schemeColor(0xFF000000, 0xFF000000),
    // The ring Chrome on Linux draws around what shows focus.
    '-webkit-focus-ring-color': CssValue.schemeColor(0xFF101010, 0xFFEEEEEE),
    'accentcolor': CssValue.schemeColor(0xFF0075FF, 0xFF0075FF),
    'accentcolortext': CssValue.schemeColor(0xFFFFFFFF, 0xFFFFFFFF),
    'selecteditem': CssValue.schemeColor(0xFF1967D2, 0xFF99C8FF),
    'selecteditemtext': CssValue.schemeColor(0xFFFFFFFF, 0xFF3B3B3B),
    // The deprecated names, which browsers keep as aliases of these.
    'activeborder': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'activecaption': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'appworkspace': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'background': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'buttonhighlight': CssValue.schemeColor(0xFFEFEFEF, 0xFF6B6B6B),
    'buttonshadow': CssValue.schemeColor(0xFFEFEFEF, 0xFF6B6B6B),
    'captiontext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'inactiveborder': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'inactivecaption': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'inactivecaptiontext': CssValue.schemeColor(0xFF808080, 0xFF808080),
    'infobackground': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'infotext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'menu': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'menutext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'scrollbar': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'threeddarkshadow': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'threedface': CssValue.schemeColor(0xFFEFEFEF, 0xFF6B6B6B),
    'threedhighlight': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'threedlightshadow': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'threedshadow': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'window': CssValue.schemeColor(0xFFFFFFFF, 0xFF121212),
    'windowframe': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
    'windowtext': CssValue.schemeColor(0xFF000000, 0xFFFFFFFF),
  };

  /// The value of the system color [lower], or `null` when it is not one.
  static CssValue? named(String lower) => _named[lower];
}
