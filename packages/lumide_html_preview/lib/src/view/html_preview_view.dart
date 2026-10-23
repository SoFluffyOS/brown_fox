import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:lumide_html_preview/src/session/preview_session.dart';

/// Shows a [PreviewSession]: the page, its scrollbar and the inspector
/// overlay, rebuilding when the session reloads or its inspector state moves.
class HtmlPreviewView extends StatelessWidget {
  const HtmlPreviewView({required this.session, super.key});

  final PreviewSession session;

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
    ),
  );
}
