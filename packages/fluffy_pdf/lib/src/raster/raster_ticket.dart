/// The largest image that is kept of a whole page. Beyond that only the part
/// in view is drawn.
const double maxRasterSide = 4096;
const double maxRasterArea = 5e6;

/// Whether a page of [width] by [height] pixels is kept as one image.
bool isSmallRaster(double width, double height) =>
    width <= maxRasterSide &&
    height <= maxRasterSide &&
    width * height <= maxRasterArea;

/// A part of a page or of a photo that is being drawn, in pixels at [scale].
/// Its pixels arrive on their own, in strips.
typedef RasterTicket = ({
  int id,
  double scale,
  int left,
  int top,
  int width,
  int height,
});
