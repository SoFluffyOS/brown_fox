/// The internals of fluffy_svg, for embedding it in an engine that draws
/// SVG inside HTML: the XML parser, the renderer, its caches and the text
/// layout. Unstable: any release may change it.
///
/// An app shows pictures with `package:fluffy_svg/fluffy_svg.dart`, which
/// this library exports too.
library;

export 'package:fluffy_svg/fluffy_svg.dart';
export 'package:fluffy_svg/src/document/document.dart';
export 'package:fluffy_svg/src/geometry/geometry.dart';
export 'package:fluffy_svg/src/parser/parser.dart';
export 'package:fluffy_svg/src/render/render.dart';
export 'package:fluffy_svg/src/text/text.dart';
export 'package:fluffy_svg/src/widgets/widgets.dart';
