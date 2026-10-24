/// A script engine that reports the screen's pixel density to the page as
/// `window.devicePixelRatio`, so a page draws its canvases sharp on a high
/// density display.
abstract interface class DisplayHost {
  /// Physical pixels per CSS pixel, the zoom of the page included.
  void setDevicePixelRatio(double ratio);
}
