/// How far a caret move or a deletion reaches in a text field.
enum TextUnit {
  /// One character, an emoji or a letter with its accents.
  character,

  /// To the start of the word behind, or the end of the word ahead, as
  /// macOS and Linux move by words.
  word,

  /// To the start of the word behind or of the word ahead, as Windows moves
  /// by words.
  windowsWord,

  /// To the start or end of the line the caret is on.
  line,

  /// To the start or end of the whole value.
  document,
}
