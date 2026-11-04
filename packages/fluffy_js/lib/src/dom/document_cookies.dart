/// The cookies behind `document.cookie`. A document without one is
/// cookie-averse, as a browser makes a sandboxed one: `document.cookie`
/// reads an empty string and ignores writes.
abstract interface class DocumentCookies {
  /// What `document.cookie` returns: `name=value` pairs joined by `; `.
  String read();

  /// An assignment to `document.cookie`.
  void write(String cookie);
}
