export 'package:fluffy_pdf/src/download/platform_stub.dart'
    if (dart.library.io) 'package:fluffy_pdf/src/download/platform_io.dart'
    if (dart.library.js_interop) 'package:fluffy_pdf/src/download/platform_web.dart';
export 'package:fluffy_pdf/src/download/web_reply.dart';
