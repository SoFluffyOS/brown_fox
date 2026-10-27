import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:lumide_html_preview/src/session/preview_session.dart';

/// Shows a [PreviewSession]: the page, its scrollbar and the inspector
/// overlay, rebuilding when the session reloads or its inspector state moves.
class HtmlPreviewView extends StatelessWidget {
  const HtmlPreviewView({
    required this.session,
    this.modifierInspects = true,
    this.onContextMenu,
    this.onHoverLink,
    this.onPinch,
    this.onPinchEnd,
    this.onSwipe,
    this.clipboard = const PlainTextClipboard(),
    super.key,
  });

  final PreviewSession session;

  /// Whether Ctrl and Cmd clicks pick elements for the inspector. A browser
  /// turns it off so a modified click opens a link in a background tab.
  final bool modifierInspects;

  /// Called after a right click no page script cancelled, with what is under
  /// the pointer and where it is on screen.
  final void Function(ContextMenuTarget target, Offset globalPosition)?
  onContextMenu;

  /// Called with the `href` of the link under the pointer as it changes.
  final void Function(String? href)? onHoverLink;

  /// Called with the scale of a trackpad pinch since it began; a pinch never
  /// scrolls the page, so a host can zoom with it.
  final void Function(double scale)? onPinch;

  /// Called when the fingers of a pinch lift.
  final void Function()? onPinchEnd;

  /// Called after a two-finger swipe sideways that no scroll box in the page
  /// took, for a host to go back or forward.
  final void Function(PageSwipe swipe)? onSwipe;

  /// Where copies of the page's text go, with its HTML when the clipboard
  /// takes it.
  final PageClipboard clipboard;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => HtmlView(
      document: session.document,
      controller: session.controller,
      highlightNode: session.highlightNode,
      inspectMode: session.inspecting,
      onInspect: session.inspectNode,
      onHoverNode: (node) {
        if (node != session.highlightNode) session.highlightNode = node;
      },
      onInteraction: session.attachInteraction,
      modifierInspects: modifierInspects,
      onContextMenu: onContextMenu,
      onHoverLink: onHoverLink,
      onPinch: onPinch,
      onPinchEnd: onPinchEnd,
      onSwipe: onSwipe,
      findHighlights: session.find.highlights,
      clipboard: clipboard,
    ),
  );
}
