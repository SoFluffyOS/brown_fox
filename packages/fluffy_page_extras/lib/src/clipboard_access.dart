/// The host's clipboard as `navigator.clipboard` reaches it. The engine
/// decides when a page may ask; the host decides what to put there and what
/// to give back.
abstract interface class ClipboardAccess {
  /// Puts [text] on the clipboard. Called only after a user gesture.
  Future<void> writeText(String text);

  /// The text on the clipboard, or `null` when the page may not read it.
  /// [userGesture] says whether the call came within a user's click or key
  /// press, which a host that has no permission prompt can use as the grant.
  Future<String?> readText({required bool userGesture});
}
