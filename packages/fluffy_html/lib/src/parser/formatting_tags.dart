import 'package:fluffy_core/fluffy_core.dart';

/// The tag kinds the HTML tree builder's list of active formatting elements
/// and its adoption agency look at, interned once per parser.
final class FormattingTags {
  FormattingTags(AtomTable atoms)
    : nobr = atoms.intern('nobr'),
      _formatting = {
        Atoms.a,
        Atoms.b,
        Atoms.code,
        Atoms.em,
        Atoms.i,
        Atoms.small,
        Atoms.strong,
        Atoms.u,
        for (final name in const ['big', 'font', 'nobr', 's', 'strike', 'tt'])
          atoms.intern(name),
      },
      _markers = {
        Atoms.td,
        Atoms.th,
        Atoms.caption,
        Atoms.template,
        for (final name in const ['applet', 'object', 'marquee'])
          atoms.intern(name),
      },
      _special = {
        Atoms.address,
        Atoms.area,
        Atoms.article,
        Atoms.aside,
        Atoms.base,
        Atoms.blockquote,
        Atoms.body,
        Atoms.br,
        Atoms.button,
        Atoms.caption,
        Atoms.center,
        Atoms.col,
        Atoms.colgroup,
        Atoms.dd,
        Atoms.details,
        Atoms.div,
        Atoms.dl,
        Atoms.dt,
        Atoms.embed,
        Atoms.fieldset,
        Atoms.figcaption,
        Atoms.figure,
        Atoms.footer,
        Atoms.form,
        Atoms.h1,
        Atoms.h2,
        Atoms.h3,
        Atoms.h4,
        Atoms.h5,
        Atoms.h6,
        Atoms.head,
        Atoms.header,
        Atoms.hr,
        Atoms.html,
        Atoms.iframe,
        Atoms.img,
        Atoms.input,
        Atoms.li,
        Atoms.link,
        Atoms.main,
        Atoms.menu,
        Atoms.meta,
        Atoms.nav,
        Atoms.noscript,
        Atoms.ol,
        Atoms.p,
        Atoms.param,
        Atoms.pre,
        Atoms.script,
        Atoms.section,
        Atoms.select,
        Atoms.source,
        Atoms.style,
        Atoms.summary,
        Atoms.table,
        Atoms.tbody,
        Atoms.td,
        Atoms.template,
        Atoms.textarea,
        Atoms.tfoot,
        Atoms.th,
        Atoms.thead,
        Atoms.title,
        Atoms.tr,
        Atoms.track,
        Atoms.ul,
        Atoms.wbr,
        for (final name in const [
          'applet',
          'basefont',
          'bgsound',
          'dir',
          'frame',
          'frameset',
          'hgroup',
          'keygen',
          'listing',
          'marquee',
          'noembed',
          'noframes',
          'object',
          'plaintext',
          'search',
          'xmp',
        ])
          atoms.intern(name),
      },
      _scopeBoundaries = {
        Atoms.html,
        Atoms.table,
        Atoms.td,
        Atoms.th,
        Atoms.caption,
        Atoms.template,
        for (final name in const ['applet', 'object', 'marquee'])
          atoms.intern(name),
      },
      _keepFormatting = {
        Atoms.html,
        Atoms.head,
        Atoms.body,
        Atoms.base,
        Atoms.link,
        Atoms.meta,
        Atoms.script,
        Atoms.style,
        Atoms.template,
        Atoms.title,
        Atoms.address,
        Atoms.article,
        Atoms.aside,
        Atoms.blockquote,
        Atoms.center,
        Atoms.details,
        Atoms.dialog,
        Atoms.div,
        Atoms.dl,
        Atoms.fieldset,
        Atoms.figcaption,
        Atoms.figure,
        Atoms.footer,
        Atoms.header,
        Atoms.main,
        Atoms.menu,
        Atoms.nav,
        Atoms.ol,
        Atoms.p,
        Atoms.section,
        Atoms.summary,
        Atoms.ul,
        Atoms.h1,
        Atoms.h2,
        Atoms.h3,
        Atoms.h4,
        Atoms.h5,
        Atoms.h6,
        Atoms.pre,
        Atoms.form,
        Atoms.li,
        Atoms.dd,
        Atoms.dt,
        Atoms.table,
        Atoms.caption,
        Atoms.col,
        Atoms.colgroup,
        Atoms.tbody,
        Atoms.thead,
        Atoms.tfoot,
        Atoms.tr,
        Atoms.td,
        Atoms.th,
        Atoms.hr,
        Atoms.textarea,
        Atoms.iframe,
        Atoms.noscript,
        Atoms.param,
        Atoms.source,
        Atoms.track,
        for (final name in const [
          'basefont',
          'bgsound',
          'dir',
          'frame',
          'frameset',
          'hgroup',
          'listing',
          'noembed',
          'noframes',
          'plaintext',
          'rb',
          'rp',
          'rt',
          'rtc',
          'search',
        ])
          atoms.intern(name),
      };

  /// `<nobr>`, the one formatting element a start tag of its own closes.
  final int nobr;
  final Set<int> _formatting;
  final Set<int> _markers;
  final Set<int> _special;
  final Set<int> _scopeBoundaries;
  final Set<int> _keepFormatting;

  /// Elements the list of active formatting elements holds: `a` and the
  /// text formatting elements.
  bool isFormatting(int tag) => _formatting.contains(tag);

  /// Elements that put a marker in the list when they open and clear the
  /// list back to it when they close, so formatting stays inside them.
  bool isMarker(int tag) => _markers.contains(tag);

  /// The tree builder's special elements, which the adoption agency takes
  /// as the block a misnested formatting element is moved into.
  bool isSpecial(int tag) => _special.contains(tag);

  /// Elements that end the search for an element in scope.
  bool isScopeBoundary(int tag) => _scopeBoundaries.contains(tag);

  /// Whether a start tag [tag] reopens the formatting elements closed
  /// before their end tags first, as most tags in a body do; blocks,
  /// table parts and head content do not.
  bool reopensFormatting(int tag) => !_keepFormatting.contains(tag);
}
