import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Orders what a document view lets a selection run through.
abstract interface class SelectionOrder {
  /// A key that sorts [selectable] as the document reads: the pieces of the
  /// page's text and, between them, the selectables of the widgets that
  /// stand in for elements. `null` when it is not known here.
  int? orderOf(Selectable selectable);
}

/// The selection inside a document view: the page's text a piece at a time
/// and the text of the widgets between, in the order the document reads
/// rather than the order they are on screen.
class DocumentSelectionDelegate extends StaticSelectionContainerDelegate {
  /// What knows the order, once the view is laid out.
  SelectionOrder? order;

  @override
  Comparator<Selectable> get compareOrder => _compare;

  int _compare(Selectable a, Selectable b) {
    final known = order;
    final keyA = known?.orderOf(a);
    final keyB = known?.orderOf(b);
    if (keyA != null && keyB != null && keyA != keyB) {
      return keyA.compareTo(keyB);
    }
    return super.compareOrder(a, b);
  }
}
