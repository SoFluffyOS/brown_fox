/// Why a document could not be opened or changed.
enum PdfError {
  /// The data is not a PDF, or too damaged to find a page in.
  invalid,

  /// The file could not be read.
  file,

  /// The document could not be downloaded.
  network,

  /// The document needs a password and none was given.
  passwordRequired,

  /// The password does not open the document.
  passwordIncorrect,

  /// The document uses an encryption that is not supported.
  unsupportedEncryption,

  /// There is no such field, or it cannot be filled in that way.
  field,
}

/// Thrown when a document cannot be opened or changed.
final class PdfException implements Exception {
  const PdfException(this.error, this.message);

  final PdfError error;
  final String message;

  @override
  String toString() => 'PdfException(${error.name}): $message';
}
