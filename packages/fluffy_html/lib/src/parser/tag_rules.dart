import 'package:fluffy_core/fluffy_core.dart';

/// Which tags close which, mirroring the HTML5 tree builder's common cases.
abstract final class TagRules {
  static bool isVoid(int tag) => switch (tag) {
    Atoms.area ||
    Atoms.base ||
    Atoms.br ||
    Atoms.col ||
    Atoms.embed ||
    Atoms.hr ||
    Atoms.img ||
    Atoms.input ||
    Atoms.link ||
    Atoms.meta ||
    Atoms.source ||
    Atoms.track ||
    Atoms.wbr ||
    Atoms.param => true,
    _ => false,
  };

  /// Content is raw text up to the matching end tag.
  static bool isRawText(int tag) => switch (tag) {
    Atoms.script || Atoms.style || Atoms.noscript => true,
    _ => false,
  };

  /// Content is text with character references, no child elements.
  static bool isEscapableRawText(int tag) => switch (tag) {
    Atoms.title || Atoms.textarea => true,
    _ => false,
  };

  static bool isHeadContent(int tag) => switch (tag) {
    Atoms.title ||
    Atoms.style ||
    Atoms.script ||
    Atoms.link ||
    Atoms.meta ||
    Atoms.base => true,
    _ => false,
  };

  /// Whether a start tag [incoming] closes an open `<p>`.
  static bool closesParagraph(int incoming) => switch (incoming) {
    Atoms.p ||
    Atoms.div ||
    Atoms.ul ||
    Atoms.ol ||
    Atoms.li ||
    Atoms.h1 ||
    Atoms.h2 ||
    Atoms.h3 ||
    Atoms.h4 ||
    Atoms.h5 ||
    Atoms.h6 ||
    Atoms.pre ||
    Atoms.table ||
    Atoms.form ||
    Atoms.hr ||
    Atoms.blockquote ||
    Atoms.section ||
    Atoms.article ||
    Atoms.aside ||
    Atoms.nav ||
    Atoms.header ||
    Atoms.footer ||
    Atoms.main ||
    Atoms.dl ||
    Atoms.fieldset ||
    Atoms.figure ||
    Atoms.address ||
    Atoms.details => true,
    _ => false,
  };

  /// Whether a start tag [incoming] ends the open element [open].
  static bool impliedEndCloses(int incoming, int open) => switch (incoming) {
    Atoms.li => open == Atoms.li,
    Atoms.dt || Atoms.dd => open == Atoms.dt || open == Atoms.dd,
    Atoms.td || Atoms.th => open == Atoms.td || open == Atoms.th,
    Atoms.tr => open == Atoms.tr,
    Atoms.tbody || Atoms.thead || Atoms.tfoot =>
      open == Atoms.tbody || open == Atoms.thead || open == Atoms.tfoot,
    Atoms.option => open == Atoms.option,
    Atoms.optgroup => open == Atoms.option || open == Atoms.optgroup,
    _ => false,
  };

  /// Whether closing an implied end for [incoming] goes on looking further
  /// up: an `<optgroup>` ends both an open option and the group it is in.
  static bool impliedEndContinues(int incoming) => incoming == Atoms.optgroup;

  /// Whether the search for an element [incoming] ends must stop at [open].
  static bool impliedEndStops(int incoming, int open) => switch (incoming) {
    Atoms.li || Atoms.dt || Atoms.dd => _fencesListItem(open),
    Atoms.td || Atoms.th => open == Atoms.tr || open == Atoms.table,
    Atoms.tr ||
    Atoms.tbody ||
    Atoms.thead ||
    Atoms.tfoot => open == Atoms.table,
    Atoms.option => open == Atoms.select || open == Atoms.optgroup,
    Atoms.optgroup => open == Atoms.select,
    _ => false,
  };

  /// Whether the search for an open `<li>`, `<dt>` or `<dd>` to close
  /// stops at [open]: an element of the parser's special kind other than
  /// address, div and p, a `<template>` or a table cell among them, so a
  /// list item inside a template never closes one outside it.
  static bool _fencesListItem(int open) => switch (open) {
    Atoms.address || Atoms.div || Atoms.p => false,
    Atoms.ul ||
    Atoms.ol ||
    Atoms.dl ||
    Atoms.menu ||
    Atoms.template ||
    Atoms.td ||
    Atoms.th ||
    Atoms.tr ||
    Atoms.table ||
    Atoms.tbody ||
    Atoms.thead ||
    Atoms.tfoot ||
    Atoms.caption ||
    Atoms.button ||
    Atoms.select ||
    Atoms.section ||
    Atoms.article ||
    Atoms.aside ||
    Atoms.nav ||
    Atoms.header ||
    Atoms.footer ||
    Atoms.main ||
    Atoms.blockquote ||
    Atoms.fieldset ||
    Atoms.figure ||
    Atoms.figcaption ||
    Atoms.details ||
    Atoms.summary ||
    Atoms.center ||
    Atoms.pre ||
    Atoms.form ||
    Atoms.h1 ||
    Atoms.h2 ||
    Atoms.h3 ||
    Atoms.h4 ||
    Atoms.h5 ||
    Atoms.h6 ||
    Atoms.iframe ||
    Atoms.body ||
    Atoms.html => true,
    _ => false,
  };

  static bool isTableStructure(int tag) => switch (tag) {
    Atoms.table ||
    Atoms.tbody ||
    Atoms.thead ||
    Atoms.tfoot ||
    Atoms.tr ||
    Atoms.td ||
    Atoms.th => true,
    _ => false,
  };

  /// Open elements whose content may only be table parts: anything else
  /// is fostered out, before the table.
  static bool fostersContent(int open) => switch (open) {
    Atoms.table ||
    Atoms.tbody ||
    Atoms.thead ||
    Atoms.tfoot ||
    Atoms.tr => true,
    _ => false,
  };

  /// Elements that go where they are inside a table: its parts, and those
  /// that draw nothing.
  static bool staysInTable(int tag) => switch (tag) {
    Atoms.table ||
    Atoms.caption ||
    Atoms.colgroup ||
    Atoms.col ||
    Atoms.tbody ||
    Atoms.thead ||
    Atoms.tfoot ||
    Atoms.tr ||
    Atoms.td ||
    Atoms.th ||
    Atoms.script ||
    Atoms.style ||
    Atoms.template ||
    Atoms.input ||
    Atoms.form ||
    Atoms.html ||
    Atoms.head ||
    Atoms.body => true,
    _ => false,
  };

  /// Elements an end tag search must not cross.
  static bool isScopeBoundary(int tag) => switch (tag) {
    Atoms.table || Atoms.td || Atoms.th || Atoms.html || Atoms.body => true,
    _ => false,
  };
}
