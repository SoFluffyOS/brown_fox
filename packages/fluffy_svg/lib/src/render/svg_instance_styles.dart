/// The styles elements were given in the copies `<use>` shows, kept apart
/// from a style engine so a document drawn again without one finds them:
/// by element and the style the copy makes it inherit from, for documents
/// that declare no custom properties.
abstract interface class SvgInstanceStyles {
  /// The style [node] was given inheriting from [parentStyleId], or `null`.
  int? styleOf(int node, int parentStyleId);

  /// Keeps [styleId] as the style of [node] inheriting from
  /// [parentStyleId].
  void keep(int node, int parentStyleId, int styleId);
}
