export 'package:fluffy_svg/src/widgets/svg_io_stub.dart'
    if (dart.library.io) 'package:fluffy_svg/src/widgets/svg_io_native.dart'
    if (dart.library.js_interop) 'package:fluffy_svg/src/widgets/svg_io_web.dart';
