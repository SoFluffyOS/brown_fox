import 'package:flutter/widgets.dart';

/// Builds the buttons for a selection. [anchors] are in the view, so the
/// result of `AdaptiveTextSelectionToolbar.buttonItems` fits here.
typedef PdfToolbarBuilder =
    Widget Function(
      BuildContext context,
      TextSelectionToolbarAnchors anchors,
      List<ContextMenuButtonItem> buttonItems,
    );

/// A plain toolbar for apps that use neither Material nor Cupertino widgets.
final class SelectionToolbar extends StatelessWidget {
  const SelectionToolbar(this.anchors, this.buttonItems, {super.key});

  final TextSelectionToolbarAnchors anchors;
  final List<ContextMenuButtonItem> buttonItems;

  static String _label(BuildContext context, ContextMenuButtonItem item) {
    if (item.label case final label?) return label;
    final words =
        Localizations.of<WidgetsLocalizations>(context, WidgetsLocalizations) ??
        const DefaultWidgetsLocalizations();
    return switch (item.type) {
      ContextMenuButtonType.copy => words.copyButtonLabel,
      ContextMenuButtonType.selectAll => words.selectAllButtonLabel,
      _ => item.type.name,
    };
  }

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: TextSelectionToolbarLayoutDelegate(
      anchorAbove: anchors.primaryAnchor,
      anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF2303034),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          for (final item in buttonItems)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: item.onPressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Text(
                    _label(context, item),
                    textDirection:
                        Directionality.maybeOf(context) ?? TextDirection.ltr,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
