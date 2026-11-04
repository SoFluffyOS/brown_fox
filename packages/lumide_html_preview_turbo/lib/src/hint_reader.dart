import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/src/resource_hints.dart';

/// Reports the `<link rel>` hints of a web page's head to [ResourceHints],
/// once per page, and the links the pointer is over.
final class HintReader {
  HintReader(this.hints);

  final ResourceHints hints;

  /// The address of the web page being shown, once its hints went out.
  String? _hintedFor;

  static final RegExp _linkTag = RegExp(r'<link\b[^>]*>', caseSensitive: false);
  static final RegExp _linkAttribute = RegExp(
    r'''\b(rel|href|as)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  );

  /// Reports the hints of the head of [html]. This reads the text rather
  /// than the parsed tree so the hints go out before the stylesheets and
  /// scripts of the same page are requested.
  void headRead(LoaderSession session, String html, String baseUrl) {
    final entryPath = session.entryPath;
    if (_hintedFor == entryPath) return;
    _hintedFor = entryPath;
    final page = Uri.tryParse(entryPath);
    if (page == null) return;
    for (final tag in _linkTag.allMatches(headOf(html))) {
      final attributes = <String, String>{};
      for (final match in _linkAttribute.allMatches(tag.group(0) ?? '')) {
        final name = (match.group(1) ?? '').toLowerCase();
        attributes[name] =
            match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
      }
      final kinds = (attributes['rel'] ?? '').toLowerCase().split(
        RegExp(r'\s+'),
      );
      final href = attributes['href']?.trim() ?? '';
      if (href.isEmpty) continue;
      final target = switch (session.remoteUrl(href, baseUrl)) {
        final String address => Uri.tryParse(address),
        null => null,
      };
      if (target == null) continue;
      final destination = attributes['as']?.toLowerCase() ?? 'empty';
      for (final kind in kinds) {
        switch (kind) {
          case 'preconnect':
            hints.hint(page, target, ResourceHintKind.preconnect);
          case 'dns-prefetch':
            hints.hint(page, target, ResourceHintKind.dnsPrefetch);
          case 'preload':
            hints.hint(
              page,
              target,
              ResourceHintKind.preload,
              destination: destination,
            );
          case 'modulepreload':
            hints.hint(
              page,
              target,
              ResourceHintKind.preload,
              destination: 'script',
            );
          case 'prefetch':
            hints.hint(page, target, ResourceHintKind.prefetch);
        }
      }
    }
  }

  /// The pointer is over a link to [href].
  void linkHovered(LoaderSession session, String href) {
    final page = Uri.tryParse(session.entryPath);
    final address = session.remoteUrl(href, null);
    if (page == null || address == null) return;
    final target = Uri.tryParse(address);
    if (target != null) hints.linkHovered(page, target);
  }
}
