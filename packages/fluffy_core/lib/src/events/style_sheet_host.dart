/// What the document asks a script engine about the style sheets script
/// turned off.
abstract interface class StyleSheetHost {
  /// Whether script turned off the sheet of [node], a `<style>` or a
  /// stylesheet `<link>`, through `sheet.disabled`.
  bool styleSheetDisabled(int node);
}
