/// The markup of [html] before `<body`, found without lowercasing a copy of
/// the whole page. What the head declares, such as `<base href>`, policies
/// and resource hints, has to be known before anything of the page loads.
String headOf(String html) {
  var at = html.indexOf('<');
  while (at >= 0 && at + 5 <= html.length) {
    final isBody =
        html.codeUnitAt(at + 1) | 0x20 == 0x62 &&
        html.codeUnitAt(at + 2) | 0x20 == 0x6F &&
        html.codeUnitAt(at + 3) | 0x20 == 0x64 &&
        html.codeUnitAt(at + 4) | 0x20 == 0x79;
    if (isBody) return html.substring(0, at);
    at = html.indexOf('<', at + 1);
  }
  return html;
}
