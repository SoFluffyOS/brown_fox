import 'dart:typed_data';

/// Decides which elements a change to an element's classes, id, `style`
/// attribute or a `data-` or `aria-` attribute must restyle, from what the
/// style rules read of them. Without one, the element and its whole subtree
/// are restyled.
abstract interface class StyleInvalidation {
  /// Called after [node]'s attribute [name] changed. [oldClasses] holds the
  /// first [oldClassCount] class atoms [node] had before, and [oldId] its id
  /// atom before. Returns whether it raised the style flags the change
  /// needs; `false` leaves the element and its subtree to be restyled.
  bool attributeChanged(
    int node,
    int name,
    Int32List oldClasses,
    int oldClassCount,
    int oldId,
  );
}
