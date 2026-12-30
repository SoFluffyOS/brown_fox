# fluffy_pdf in detail

How a page gets from the file to the screen.

- The engine runs on an isolate of its own. It turns a page into flat lists of
  numbers, which the UI isolate replays into a picture.
- Text is drawn from one texture of glyphs per page.
- Pages with a great many lines are drawn to pixels in Dart, in strips, on up
  to four isolates.
- Large JPEG scans and photos are never kept whole. A small index remembers
  where in the file every sixteenth block starts, so the same isolates can
  decode only the part in view, at the size it is shown.
- The package adds no native code. The parser, Flate, LZW, fax, JBIG2,
  encryption, fonts, colors and shadings are Dart. JPEG images are decoded by
  the C++ codec that Flutter ships if they are small, progressive, in CMYK or
  have a mask.
- On dark pages, all colors are turned around but keep their hue. The places of
  photos are then drawn once more as they are.
- A document from the web goes into a temporary file from front to back. When
  the engine reads a part that is not there yet, the call stops, that part is
  fetched ahead of its turn, and the call is made again.
- A change replaces whole objects in memory and never touches the original.
  Undo puts the old ones back. Saving writes the original bytes, the changed
  objects and a new index, so nothing else in the file is different.
- Letters that the font of a field lacks, such as Japanese ones, are drawn with
  the fonts of the system and saved as a picture.
