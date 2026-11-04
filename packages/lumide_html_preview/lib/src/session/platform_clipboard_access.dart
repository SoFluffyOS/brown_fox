import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:flutter/services.dart';

/// The system clipboard through Flutter's text channel. A page may read it
/// only within a user gesture, which stands in for the permission prompt a
/// full browser shows.
final class PlatformClipboardAccess implements ClipboardAccess {
  const PlatformClipboardAccess();

  @override
  Future<void> writeText(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  @override
  Future<String?> readText({required bool userGesture}) async {
    if (!userGesture) return null;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text ?? '';
  }
}
