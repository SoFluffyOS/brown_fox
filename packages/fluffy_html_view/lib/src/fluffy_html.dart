import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html_view/src/html_image_cache.dart';
import 'package:fluffy_html_view/src/html_image_loader.dart';
import 'package:fluffy_html_view/src/html_images.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';

/// HTML drawn as a widget as tall as its content, to stand among other
/// widgets or in a scroll view.
///
/// It is styled as a browser styles it: by the page's own `<style>` and
/// `style` attributes over [css], over the ambient text style. No script
/// runs. Under a `SelectionArea` its text can be selected with the text of
/// the widgets around it.
///
/// ```dart
/// SingleChildScrollView(
///   child: FluffyHtml(
///     '<h1>Hello</h1><p>Read <a href="/more">more</a>.</p>',
///     css: 'h1 { color: teal }',
///     baseUrl: Uri.parse('https://example.com'),
///     onTapLink: (url) => openInBrowser(url),
///   ),
/// )
/// ```
class FluffyHtml extends StatefulWidget {
  /// Shows [html], a fragment or a whole document.
  const FluffyHtml(
    this.html, {
    this.css = '',
    this.textStyle,
    this.baseUrl,
    this.onTapLink,
    this.slotBuilder,
    this.loadImage = loadHtmlImage,
    this.format,
    this.shrinkWrap = false,
    super.key,
  });

  /// The markup, or the text in [format].
  final String html;

  /// Your style sheet. The page's own styles win over it where both are as
  /// specific.
  final String css;

  /// The text style of the page, over the ambient [DefaultTextStyle].
  final TextStyle? textStyle;

  /// What the relative addresses of links and pictures are resolved
  /// against.
  final Uri? baseUrl;

  /// Called with the address of a tapped link, resolved against [baseUrl].
  final void Function(String url)? onTapLink;

  /// Picks a widget to draw in place of an element. Give a method or a
  /// top-level function rather than a closure made in `build`: a new
  /// function asks about every element again.
  final HtmlSlotBuilder? slotBuilder;

  /// Loads the pictures of the page. The default loads `http`, `https` and
  /// `asset:` addresses; `data:` addresses never reach it. Give a top-level
  /// or static function, so pictures are shared between views.
  final HtmlImageLoader loadImage;

  /// The format of [html] when it is not HTML, such as fluffy_markdown's
  /// `MarkdownFormat`.
  final DocumentFormat? format;

  /// Whether the widget is as wide as its content, as a chat bubble is,
  /// rather than as wide as it may be.
  final bool shrinkWrap;

  /// Forgets the pictures kept for every view, as on low memory.
  static void clearImageCache() => HtmlImageCache.shared.clear();

  @override
  State<FluffyHtml> createState() => _FluffyHtmlState();
}

class _FluffyHtmlState extends State<FluffyHtml> {
  late HtmlImages _images = _newImages();

  HtmlImages _newImages() =>
      HtmlImages(loader: widget.loadImage, baseUrl: widget.baseUrl);

  @override
  void didUpdateWidget(FluffyHtml oldWidget) {
    super.didUpdateWidget(oldWidget);
    final same =
        oldWidget.loadImage == widget.loadImage &&
        oldWidget.baseUrl == widget.baseUrl;
    if (same) return;
    final before = _images;
    _images = _newImages();
    // The page lets go of the old pictures as it is built with the new.
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
  }

  @override
  void dispose() {
    _images.dispose();
    super.dispose();
  }

  void _linkTapped(String href) => widget.onTapLink?.call(
    HtmlImages.addressOf(href, widget.baseUrl) ?? href,
  );

  @override
  Widget build(BuildContext context) => HtmlDocumentView(
    html: widget.html,
    styleSheet: widget.css,
    textStyle: widget.textStyle,
    slotBuilder: widget.slotBuilder,
    onLinkTap: switch (widget.onTapLink) {
      null => null,
      _ => _linkTapped,
    },
    images: _images,
    format: widget.format,
    fitContent: widget.shrinkWrap,
  );
}
