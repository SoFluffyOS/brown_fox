import 'package:flutter/widgets.dart';

/// The colors of what floats over the pages.
const Color panelColor = Color(0xFF303034);
const Color panelTextColor = Color(0xFFFFFFFF);
const TextStyle panelTextStyle = TextStyle(
  color: panelTextColor,
  fontSize: 14,
  fontWeight: FontWeight.w500,
  decoration: TextDecoration.none,
);

/// A word to tap, for apps that use neither Material nor Cupertino widgets.
final class PlainButton extends StatelessWidget {
  const PlainButton(this.label, this.onTap, {super.key});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: panelTextStyle,
        ),
      ),
    ),
  );
}

/// The rounded box that such buttons are in.
final class PlainPanel extends StatelessWidget {
  const PlainPanel({required this.child, this.width, super.key});

  final Widget child;
  final double? width;

  @override
  Widget build(BuildContext context) => Listener(
    // Touches are not for the pages below.
    behavior: HitTestBehavior.opaque,
    child: Container(
      width: width,
      decoration: BoxDecoration(
        color: panelColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    ),
  );
}
