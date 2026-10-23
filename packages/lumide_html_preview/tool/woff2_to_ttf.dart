// Converts a WOFF2 file to plain TrueType, for checking the decoder against
// other tools. Usage: dart run tool/woff2_to_ttf.dart IN.woff2 OUT.ttf
import 'dart:io';

import 'package:lumide_html_preview/src/fonts/woff2.dart';

void main(List<String> args) {
  final converted = woff2ToSfnt(File(args[0]).readAsBytesSync());
  if (converted == null) {
    stderr.writeln('could not convert ${args[0]}');
    exitCode = 1;
    return;
  }
  File(args[1]).writeAsBytesSync(converted);
  stdout.writeln('${args[1]}: ${converted.length} bytes');
}
